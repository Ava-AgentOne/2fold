/*
 * 2fold: the reading view's page logic.
 *
 * Takes what twofold-render.js produces and adds everything that needs a live page:
 * code colours, diagrams, copy buttons, find, scrolling in step with the editor, and
 * talking to the app through window.webkit.messageHandlers.twofold.
 *
 * The app calls window.Twofold.*; the page answers with messages:
 *   ready · rendered {words, minutes, headings, ms} · active {index} · scroll {line}
 *   link {href, newTab} · hover {href} · toggleTask {line} · copy {text} · contextLine {line}
 */
(function () {
  'use strict';

  const content = document.getElementById('content');
  const root = document.documentElement;
  const S = {
    text: null,
    base: '',
    options: { inlineMath: 'auto', breaks: false, font: 'sans', width: 'readable', editable: true },
    drawId: 0,
    pending: null,      // a big file still being moved onto the page, a slice at a time
    lineMap: null,
    headings: null,
    headingTops: null,
    active: -2,
    muteUntil: 0,
    lastLine: -1,
    hover: null
  };

  function send(msg) {
    try { window.webkit.messageHandlers.twofold.postMessage(msg); }
    catch (e) { if (window.twofoldDevSink) window.twofoldDevSink(msg); }
  }

  function invalidate() { S.lineMap = null; S.headings = null; S.headingTops = null; }

  // ---- Drawing -------------------------------------------------------------------------
  //
  // The HTML is built off-page first. Normal files go onto the page in one step. Very big
  // files (long chat logs) show their first part at once and the rest follows a slice at a
  // time, so the window never freezes while a 1.5 MB file is laid out.

  function draw(text, how) {
    how = how || {};
    const started = performance.now();
    const keep = how.keep ? anchor() : null;
    const id = ++S.drawId;
    S.pending = null;
    S.text = text;

    const out = TwofoldRender.render(text, S.options);
    const holder = document.createElement('div');
    holder.innerHTML = out.html.trim() ? out.html
      : '<p class="twofold-empty">This file is empty.' + (S.options.editable ? ' Press ⌘E to write in it.' : '') + '</p>';
    fixImages(holder);
    decorateCode(holder);
    observeCode(holder);
    if (out.hasMermaid) prepareMermaid(holder);

    content.replaceChildren();
    const progressive = !keep && !how.fragment && !(how.line > 0) && out.html.length > 300000;
    if (progressive) {
      move(holder, 300);
      S.pending = holder;
      // A short pause between slices lets the screen paint, without depending on frame
      // timing (which stalls in hidden windows).
      const next = () => setTimeout(step, 16);
      const step = () => {
        if (id !== S.drawId || S.pending !== holder) return;
        move(holder, 1200);
        invalidate();
        if (holder.firstChild) next();
        else { S.pending = null; finished(); }
      };
      next();
    } else {
      move(holder, Infinity);
    }
    invalidate();
    if (find.query) runFind(find.query, find.caseSensitive, true);

    if (keep) restore(keep);
    else if (how.fragment) { if (!scrollToFragment(how.fragment, false)) window.scrollTo(0, 0); }
    else if (how.line > 0) scrollToLine(how.line, false);
    else window.scrollTo(0, 0);

    S.active = -2;
    updateActive();
    send({
      type: 'rendered',
      words: out.words,
      minutes: out.minutes,
      headings: out.headings.map(h => ({ level: h.level, text: h.text, line: h.line })),
      ms: Math.round(performance.now() - started)
    });
  }

  function move(holder, count) {
    const frag = document.createDocumentFragment();
    for (let i = 0; i < count && holder.firstChild; i++) frag.appendChild(holder.firstChild);
    content.appendChild(frag);
  }

  // Anything that needs the whole page (find, jumping far, printing) finishes the job first.
  function flush() {
    if (!S.pending) return;
    move(S.pending, Infinity);
    S.pending = null;
    finished();
  }

  function finished() {
    invalidate();
    if (find.query) runFind(find.query, find.caseSensitive, true);
    updateActive();
  }

  // Where the reader is, so a redraw (file changed, typing in the editor) keeps them on the
  // same words. Someone reading at the very end stays at the end, so a growing log follows.
  function anchor() {
    flush();
    const doc = document.documentElement;
    const atEnd = window.scrollY > 0 && window.innerHeight + window.scrollY >= doc.scrollHeight - 4;
    return atEnd ? { end: true } : { line: topLine(), text: S.text };
  }
  function restore(a) {
    if (a.end) window.scrollTo(0, document.documentElement.scrollHeight);
    else scrollToLine(shiftLine(a.line, a.text, S.text), false);
  }

  function newlines(s, from, to) {
    let n = 0;
    for (let i = s.indexOf('\n', from); i !== -1 && i < to; i = s.indexOf('\n', i + 1)) n++;
    return n;
  }
  // If lines were added or removed above the reader, move the remembered line with them.
  function shiftLine(line, before, after) {
    if (before == null || before === after) return line;
    const max = Math.min(before.length, after.length);
    let p = 0;
    while (p < max && before.charCodeAt(p) === after.charCodeAt(p)) p++;
    if (line <= newlines(before, 0, p)) return line;
    let s = 0;
    while (s < max - p && before.charCodeAt(before.length - 1 - s) === after.charCodeAt(after.length - 1 - s)) s++;
    if (line < newlines(before, 0, before.length - s)) return line;
    return line + newlines(after, 0, after.length) - newlines(before, 0, before.length);
  }

  // ---- Pictures ------------------------------------------------------------------------

  function resolve(src) {
    if (/^(https?:|data:|blob:|twofold-file:|twofold-app:)/i.test(src)) return src;
    try {
      if (/^file:\/\//i.test(src)) return 'twofold-file://local' + new URL(src).pathname;
      return new URL(src, S.base).href;
    } catch (e) { return src; }
  }

  function fixImages(scope) {
    for (const img of scope.querySelectorAll('img')) {
      const src = img.getAttribute('src');
      if (src) img.setAttribute('src', resolve(src));
      img.decoding = 'async';
      img.addEventListener('error', () => img.classList.add('twofold-img-missing'), { once: true });
    }
    for (const media of scope.querySelectorAll('video[src], audio[src], source[src]')) {
      media.setAttribute('src', resolve(media.getAttribute('src')));
    }
    // <picture><source srcset="logo-dark.png" media="(prefers-color-scheme: dark)">…: the
    // light/dark logos GitHub READMEs use. Each address in a srcset is resolved too.
    for (const el of scope.querySelectorAll('img[srcset], source[srcset]')) {
      const parts = el.getAttribute('srcset').split(',').map(s => s.trim()).filter(Boolean)
        .map(s => { const [url, ...rest] = s.split(/\s+/); return [resolve(url), ...rest].join(' '); });
      el.setAttribute('srcset', parts.join(', '));
    }
  }

  // ---- Code: copy buttons and colours (coloured just before they scroll into view) -----

  function decorateCode(scope) {
    for (const block of scope.querySelectorAll('.twofold-code')) {
      const bar = document.createElement('div');
      bar.className = 'twofold-code-bar';
      if (block.dataset.lang) {
        const label = document.createElement('span');
        label.className = 'twofold-code-lang';
        label.textContent = block.dataset.lang;
        bar.appendChild(label);
      }
      const copy = document.createElement('button');
      copy.type = 'button';
      copy.className = 'twofold-copy';
      copy.textContent = 'Copy';
      bar.appendChild(copy);
      block.insertBefore(bar, block.firstChild);
    }
  }

  const colourCache = new Map();
  let codeWatcher = null;
  function observeCode(scope) {
    if (codeWatcher) codeWatcher.disconnect();
    if (!window.hljs) return;
    codeWatcher = new IntersectionObserver(entries => {
      for (const e of entries) if (e.isIntersecting) { colour(e.target); codeWatcher.unobserve(e.target); }
    }, { rootMargin: '1500px 0px' });
    for (const code of scope.querySelectorAll('.twofold-code[data-lang] code:not([data-done])')) codeWatcher.observe(code);
  }

  function colour(code) {
    if (code.dataset.done) return;
    code.dataset.done = '1';
    const block = code.closest('.twofold-code');
    const lang = block && block.dataset.lang;
    if (!lang || !hljs.getLanguage(lang)) return;
    const src = code.textContent;
    if (src.length > 300000) return;
    const key = lang + '\u0000' + src;
    let html = colourCache.get(key);
    if (html === undefined) {
      try { html = hljs.highlight(src, { language: lang, ignoreIllegals: true }).value; } catch (e) { html = null; }
      colourCache.set(key, html);
      if (colourCache.size > 4000) colourCache.delete(colourCache.keys().next().value);
    }
    if (html) { code.innerHTML = html; code.classList.add('hljs'); }
  }

  // ---- Diagrams (Mermaid is only loaded when a file has one) ----------------------------

  let mermaidState = 'none';
  const mermaidWaiters = [];
  const mermaidCache = new Map();
  let mermaidSeq = 0;
  let mermaidWatcher = null;

  function isDark() { return window.matchMedia('(prefers-color-scheme: dark)').matches; }

  function loadMermaid() {
    return new Promise(resolve => {
      if (mermaidState === 'ready' || mermaidState === 'failed') return resolve(mermaidState === 'ready');
      mermaidWaiters.push(resolve);
      if (mermaidState === 'loading') return;
      mermaidState = 'loading';
      const s = document.createElement('script');
      s.src = 'vendor/mermaid.min.js';
      s.onload = () => { mermaidState = 'ready'; setupMermaid(); mermaidWaiters.splice(0).forEach(r => r(true)); };
      s.onerror = () => { mermaidState = 'failed'; mermaidWaiters.splice(0).forEach(r => r(false)); };
      document.head.appendChild(s);
    });
  }

  function setupMermaid() {
    window.mermaid.initialize({
      startOnLoad: false,
      securityLevel: 'strict',
      theme: isDark() ? 'dark' : 'default',
      fontFamily: getComputedStyle(content).fontFamily
    });
  }

  function prepareMermaid(scope) {
    const boxes = Array.from(scope.querySelectorAll('.twofold-mermaid:not([data-done])'));
    loadMermaid().then(ok => {
      if (!ok) return;
      if (!mermaidWatcher) {
        mermaidWatcher = new IntersectionObserver(entries => {
          for (const e of entries) if (e.isIntersecting) { drawDiagram(e.target); mermaidWatcher.unobserve(e.target); }
        }, { rootMargin: '1000px 0px' });
      }
      for (const box of boxes) mermaidWatcher.observe(box);
    });
  }

  async function drawDiagram(box) {
    if (box.dataset.done) return;
    box.dataset.done = '1';
    const source = box.querySelector('.twofold-mermaid-source');
    const src = source ? source.textContent : '';
    const key = (isDark() ? 'dark\u0000' : 'light\u0000') + src;
    let svg = mermaidCache.get(key);
    if (!svg) {
      try {
        svg = (await window.mermaid.render('twofold-diagram-' + (++mermaidSeq), src)).svg;
        mermaidCache.set(key, svg);
      } catch (e) {
        const note = document.createElement('p');
        note.className = 'twofold-mermaid-message';
        note.textContent = 'This diagram could not be drawn: ' + String((e && e.message) || e).split('\n')[0];
        box.insertBefore(note, box.firstChild);
        return;
      }
    }
    const holder = document.createElement('div');
    holder.className = 'twofold-mermaid-svg';
    holder.innerHTML = svg;
    if (source) source.hidden = true;
    box.appendChild(holder);
    invalidate();
  }

  window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
    if (mermaidState !== 'ready') return;
    setupMermaid();
    for (const box of content.querySelectorAll('.twofold-mermaid[data-done]')) {
      box.removeAttribute('data-done');
      const svg = box.querySelector('.twofold-mermaid-svg');
      if (svg) svg.remove();
      const source = box.querySelector('.twofold-mermaid-source');
      if (source) source.hidden = false;
    }
    prepareMermaid(content);
  });

  // ---- Source lines <-> page positions (keeps editor and preview in step) -------------

  function ensureLineMap() {
    if (S.lineMap) return S.lineMap;
    const list = [];
    const y0 = window.scrollY;
    let last = -1;
    for (const el of content.querySelectorAll('[data-line]')) {
      if (el.tagName === 'INPUT') continue;
      const line = Number(el.dataset.line);
      if (!(line > last)) continue;
      const rect = el.getBoundingClientRect();
      if (!rect.height && !rect.width) continue;
      const top = rect.top + y0;
      if (list.length && top < list[list.length - 1].top) continue;
      list.push({ line, top });
      last = line;
    }
    const total = S.text ? S.text.split('\n').length : 0;
    if (!S.pending && total > last) list.push({ line: total, top: document.documentElement.scrollHeight });
    S.lineMap = list;
    return list;
  }

  function topLine() {
    const map = ensureLineMap();
    if (!map.length) return 0;
    const y = window.scrollY + 1;
    let lo = 0, hi = map.length - 1, i = -1;
    while (lo <= hi) { const mid = (lo + hi) >> 1; if (map[mid].top <= y) { i = mid; lo = mid + 1; } else hi = mid - 1; }
    if (i < 0) return 0;
    const a = map[i], b = map[i + 1];
    if (!b) return a.line;
    return a.line + (b.line - a.line) * Math.min(1, (y - a.top) / Math.max(1, b.top - a.top));
  }

  function scrollToLine(line, smooth) {
    let map = ensureLineMap();
    if (S.pending && (!map.length || line > map[map.length - 1].line)) { flush(); map = ensureLineMap(); }
    if (!map.length) return;
    let lo = 0, hi = map.length - 1, i = 0;
    while (lo <= hi) { const mid = (lo + hi) >> 1; if (map[mid].line <= line) { i = mid; lo = mid + 1; } else hi = mid - 1; }
    const a = map[i], b = map[i + 1];
    let y = a.top;
    if (b && line > a.line) y = a.top + (b.top - a.top) * Math.min(1, (line - a.line) / Math.max(1, b.line - a.line));
    S.muteUntil = performance.now() + 250;
    window.scrollTo({ top: Math.max(0, y - 1), behavior: smooth ? 'smooth' : 'auto' });
  }

  // ---- Which heading the reader is in (drives the sidebar highlight) -----------------

  function headingEls() {
    if (!S.headings) S.headings = Array.from(content.querySelectorAll('h1, h2, h3, h4, h5, h6'));
    return S.headings;
  }

  function updateActive() {
    if (!S.headingTops) {
      const y0 = window.scrollY;
      S.headingTops = headingEls().map(h => h.getBoundingClientRect().top + y0);
    }
    const tops = S.headingTops;
    const y = window.scrollY + 24;
    let lo = 0, hi = tops.length - 1, i = -1;
    while (lo <= hi) { const mid = (lo + hi) >> 1; if (tops[mid] <= y) { i = mid; lo = mid + 1; } else hi = mid - 1; }
    if (i !== S.active) { S.active = i; send({ type: 'active', index: i }); }
  }

  let ticking = false;
  window.addEventListener('scroll', () => {
    if (ticking) return;
    ticking = true;
    requestAnimationFrame(() => {
      ticking = false;
      updateActive();
      if (performance.now() < S.muteUntil) return;
      const line = topLine();
      if (Math.abs(line - S.lastLine) >= 0.05) { S.lastLine = line; send({ type: 'scroll', line }); }
    });
  }, { passive: true });

  new ResizeObserver(() => { S.lineMap = null; S.headingTops = null; }).observe(content);
  content.addEventListener('load', () => { S.lineMap = null; S.headingTops = null; }, true);
  content.addEventListener('toggle', () => { S.lineMap = null; S.headingTops = null; }, true);

  // ---- Clicks: links, task boxes, copy buttons -----------------------------------------

  function flash(el) {
    el.classList.remove('twofold-flash');
    void el.offsetWidth;
    el.classList.add('twofold-flash');
  }

  function scrollToFragment(fragment, smooth) {
    flush();
    let id = fragment;
    try { id = decodeURIComponent(fragment); } catch (e) { /* keep as written */ }
    const el = document.getElementById(id) || document.getElementById(id.toLowerCase()) ||
      document.getElementById(TwofoldRender.slugify(id)) || document.getElementsByName(id)[0];
    if (!el || !content.contains(el)) return false;
    S.muteUntil = performance.now() + 250;
    el.scrollIntoView({ block: 'start', behavior: smooth ? 'smooth' : 'auto' });
    flash(el);
    return true;
  }

  document.addEventListener('click', (e) => {
    const copy = e.target.closest('.twofold-copy');
    if (copy) {
      e.preventDefault();
      const code = copy.closest('.twofold-code').querySelector('code');
      send({ type: 'copy', text: code ? code.textContent : '' });
      copy.textContent = 'Copied';
      copy.classList.add('done');
      setTimeout(() => { copy.textContent = 'Copy'; copy.classList.remove('done'); }, 1400);
      return;
    }
    const box = e.target.closest('input.twofold-task');
    if (box) {
      e.preventDefault();
      if (S.options.editable) send({ type: 'toggleTask', line: Number(box.dataset.line) });
      return;
    }
    const a = e.target.closest('a[href]');
    if (a) {
      e.preventDefault();
      const href = a.getAttribute('href');
      if (href.startsWith('#')) { if (href.length > 1) scrollToFragment(href.slice(1), true); return; }
      send({ type: 'link', href, newTab: e.metaKey });
    }
  }, true);

  content.addEventListener('mouseover', (e) => {
    const a = e.target.closest('a[href]');
    if (a !== S.hover) { S.hover = a; send({ type: 'hover', href: a ? a.getAttribute('href') : '' }); }
  });
  content.addEventListener('mouseleave', () => { if (S.hover) { S.hover = null; send({ type: 'hover', href: '' }); } });

  // Remember which source line was right-clicked, for the app's "Edit Here" menu item.
  document.addEventListener('contextmenu', (e) => {
    const el = e.target.closest('[data-line]');
    send({ type: 'contextLine', line: el ? Number(el.dataset.line) : -1 });
  }, true);

  // ---- Find (all matches tinted, the current one stronger) -----------------------------

  const find = { query: '', caseSensitive: false, ranges: [], index: -1 };

  function runFind(query, caseSensitive, keepIndex) {
    find.query = query || '';
    find.caseSensitive = !!caseSensitive;
    find.ranges = [];
    const supported = window.CSS && CSS.highlights && window.Highlight;
    if (supported) { CSS.highlights.delete('twofold-find'); CSS.highlights.delete('twofold-find-current'); }
    if (!find.query || !supported) { find.index = -1; return { count: 0, index: -1 }; }
    if (!keepIndex) flush();
    const pattern = new RegExp(find.query.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), find.caseSensitive ? 'gu' : 'giu');
    const walker = document.createTreeWalker(content, NodeFilter.SHOW_TEXT, {
      acceptNode(n) {
        const p = n.parentElement;
        if (!p || p.closest('style, script, .twofold-code-bar, [hidden], .katex-mathml')) return NodeFilter.FILTER_REJECT;
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    const limit = 20000;
    for (let n = walker.nextNode(); n && find.ranges.length < limit; n = walker.nextNode()) {
      pattern.lastIndex = 0;
      let m;
      while ((m = pattern.exec(n.data)) && find.ranges.length < limit) {
        if (!m[0].length) { pattern.lastIndex++; continue; }
        const r = new Range();
        r.setStart(n, m.index);
        r.setEnd(n, m.index + m[0].length);
        find.ranges.push(r);
      }
    }
    if (find.ranges.length) CSS.highlights.set('twofold-find', new Highlight(...find.ranges));
    if (!keepIndex || find.index < 0 || find.index >= find.ranges.length) {
      find.index = find.ranges.findIndex(r => r.getBoundingClientRect().bottom >= 0);
      if (find.index < 0) find.index = 0;
      showMatch(true);
    } else {
      showMatch(false);
    }
    return { count: find.ranges.length, index: find.ranges.length ? find.index : -1 };
  }

  function showMatch(scroll) {
    const r = find.ranges[find.index];
    if (!r) return;
    const closed = r.startContainer.parentElement && r.startContainer.parentElement.closest('details:not([open])');
    if (closed) closed.open = true;
    CSS.highlights.set('twofold-find-current', new Highlight(r));
    if (!scroll) return;
    const rect = r.getBoundingClientRect();
    if (rect.top < 48 || rect.bottom > window.innerHeight - 48) {
      S.muteUntil = performance.now() + 250;
      window.scrollTo({ top: window.scrollY + rect.top - window.innerHeight / 3 });
    }
  }

  function stepFind(direction) {
    const n = find.ranges.length;
    if (!n) return { count: 0, index: -1 };
    find.index = (find.index + direction + n) % n;
    showMatch(true);
    return { count: n, index: find.index };
  }

  function clearFind() {
    find.query = '';
    find.ranges = [];
    find.index = -1;
    if (window.CSS && CSS.highlights) { CSS.highlights.delete('twofold-find'); CSS.highlights.delete('twofold-find-current'); }
  }

  // ---- Printing: finish everything that is normally done lazily ------------------------

  async function prepareForPrint() {
    flush();
    // Keep each heading on the same page as what follows it (paper ignores "keep with next").
    for (const h of content.querySelectorAll(':scope > :is(h1, h2, h3, h4, h5, h6)')) {
      const next = h.nextElementSibling;
      if (!next || /^H[1-6]$/.test(next.tagName)) continue;
      const keep = document.createElement('div');
      keep.className = 'twofold-keep';
      h.before(keep);
      keep.append(h, next);
    }
    invalidate();
    if (window.hljs) for (const code of content.querySelectorAll('.twofold-code[data-lang] code:not([data-done])')) colour(code);
    const boxes = Array.from(content.querySelectorAll('.twofold-mermaid:not([data-done])'));
    if (boxes.length && await loadMermaid()) await Promise.all(boxes.map(drawDiagram));
    const imgs = Array.from(content.querySelectorAll('img'));
    imgs.forEach(img => { img.loading = 'eager'; });
    await Promise.all(imgs.map(img => img.complete ? null
      : new Promise(done => { img.addEventListener('load', done, { once: true }); img.addEventListener('error', done, { once: true }); setTimeout(done, 4000); })));
    return true;
  }

  // ---- What the app can call -------------------------------------------------------------

  window.Twofold = {
    load(text, base, line, fragment) {
      S.base = base || '';
      clearFind();
      draw(String(text), { line: line || 0, fragment: fragment || '' });
    },
    update(text) {
      if (text === S.text) return false;
      draw(String(text), { keep: true });
      return true;
    },
    setOptions(options) {
      const before = JSON.stringify([S.options.inlineMath, !!S.options.breaks]);
      Object.assign(S.options, options || {});
      root.dataset.font = S.options.font || 'sans';
      root.dataset.width = S.options.width || 'readable';
      if (S.text !== null && before !== JSON.stringify([S.options.inlineMath, !!S.options.breaks])) draw(S.text, { keep: true });
      else { S.lineMap = null; S.headingTops = null; }
    },
    scrollToLine(line, smooth) { scrollToLine(line, smooth); },
    scrollToHeading(index) {
      flush();
      const el = headingEls()[index];
      if (!el) return;
      S.muteUntil = performance.now() + 250;
      const far = Math.abs(el.getBoundingClientRect().top) > window.innerHeight * 3;
      el.scrollIntoView({ block: 'start', behavior: far ? 'auto' : 'smooth' });
      flash(el);
    },
    scrollToFragment(fragment) { return scrollToFragment(fragment, true); },
    topLine() { return topLine(); },
    find(query, caseSensitive) { return runFind(query, caseSensitive, false); },
    findStep(direction) { return stepFind(direction); },
    findClear() { clearFind(); },
    prepareForPrint,
    selectionText() { return String(window.getSelection() || ''); },
    isDrawing() { return !!S.pending; }
  };

  root.dataset.font = S.options.font;
  root.dataset.width = S.options.width;
  send({ type: 'ready' });
})();
