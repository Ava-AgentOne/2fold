/*
 * 2fold: Markdown text -> HTML.
 *
 * Runs in two places: the app's reading view (a web page) and the Finder Space-bar
 * preview (JavaScriptCore, where there is no web page). So nothing in this file may
 * touch `document` or `window`; the page-only work (cleaning raw HTML, code colours,
 * diagrams, find, scrolling) lives in twofold.js.
 *
 * Libraries it expects as globals: markdownit, markdownitFootnote, markdownitDeflist,
 * markdownitEmoji, markdownitMark, markdownitSub, markdownitSup, and optionally katex
 * (maths) and hljs (only when options.highlightNow is set, for the Finder preview).
 */
(function (root) {
  'use strict';

  const ALERTS = {
    note: ['Note', '<circle cx="8" cy="8" r="6.25" fill="none" stroke="currentColor" stroke-width="1.5"/><path d="M8 7.1v4.2" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/><circle cx="8" cy="4.8" r="1" fill="currentColor"/>'],
    tip: ['Tip', '<path d="M8 1.75a4.25 4.25 0 0 0-2.5 7.69V11h5V9.44A4.25 4.25 0 0 0 8 1.75Z" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"/><path d="M6 13.1h4M6.8 14.9h2.4" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/>'],
    important: ['Important', '<path d="M2.75 2.25h10.5a1 1 0 0 1 1 1v7.25a1 1 0 0 1-1 1H8.2L5 14v-2.5H2.75a1 1 0 0 1-1-1V3.25a1 1 0 0 1 1-1Z" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"/><path d="M8 4.6v3.1" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/><circle cx="8" cy="9.55" r=".95" fill="currentColor"/>'],
    warning: ['Warning', '<path d="M8 1.9 14.6 13.6H1.4Z" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"/><path d="M8 6.1v3.5" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/><circle cx="8" cy="11.55" r=".95" fill="currentColor"/>'],
    caution: ['Caution', '<path d="M5.4 1.75h5.2l3.65 3.65v5.2l-3.65 3.65H5.4L1.75 10.6V5.4Z" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"/><path d="M8 4.7v3.6" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/><circle cx="8" cy="10.75" r=".95" fill="currentColor"/>']
  };

  // Text direction. Blocks that hold text directly let the page decide (dir="auto": the
  // first real letter wins). Blocks that hold other blocks (lists, tables, quotes, notes)
  // can't see inside those, so 2fold decides for them from the first letter of their text.
  const AUTO_DIRECTION = new Set(['paragraph_open', 'heading_open', 'th_open', 'td_open', 'dt_open']);
  const CONTAINER_DIRECTION = new Set(['bullet_list_open', 'ordered_list_open', 'list_item_open',
    'table_open', 'blockquote_open', 'dd_open']);
  const RTL_LETTER = /[֐-ࣿיִ-﷿ﹰ-﻿]/;

  function directionOf(text) {
    // Skip the markers that never show as text: task boxes "[ ]" and note labels "[!TIP]".
    const m = /\p{L}/u.exec(text.replace(/^\[[ xX]\][ \t]/, '').replace(/^\[![A-Za-z]+\]/, ''));
    return m ? (RTL_LETTER.test(m[0]) ? 'rtl' : 'ltr') : null;
  }

  function containerDirection(tokens, i) {
    const close = tokens[i].type.replace(/_open$/, '_close');
    const level = tokens[i].level;
    for (let j = i + 1; j < tokens.length; j++) {
      const t = tokens[j];
      if (t.type === close && t.level === level) break;
      if (t.type === 'inline' && t.children) {
        for (const c of t.children) {
          if (c.type === 'text') { const d = directionOf(c.content); if (d) return d; }
        }
      }
    }
    return null;
  }

  function escapeHtml(s) {
    return String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  }

  // GitHub-style heading anchors, but keeping every script's letters (Arabic included).
  function slugify(text) {
    return String(text).trim().toLowerCase()
      .replace(/<[^>]*>/g, '')
      .replace(/[^\p{L}\p{M}\p{N}\p{Pc} -]/gu, '')
      .replace(/ /g, '-');
  }

  function lineAttr(token, env) {
    return token.map ? ` data-line="${token.map[0] + env.lineOffset}"` : '';
  }

  // ---- Front matter: the "---" block of settings some files start with --------------

  function extractFrontMatter(text) {
    const m = /^---[ \t]*\r?\n([\s\S]*?)\r?\n(?:---|\.\.\.)[ \t]*(?:\r?\n|$)/.exec(text);
    if (!m) return null;
    const firstReal = m[1].split(/\r?\n/).find(l => l.trim() !== '' && !l.trim().startsWith('#'));
    if (!firstReal || !/^["']?[A-Za-z0-9_][^:\n]*["']?:(\s|$)/.test(firstReal)) return null;
    const newlines = (m[0].match(/\n/g) || []).length;
    return { raw: m[1], body: text.slice(m[0].length), lines: m[0].endsWith('\n') ? newlines : newlines + 1 };
  }

  function unquote(v) {
    v = v.trim();
    if (v.length >= 2 && ((v[0] === '"' && v.endsWith('"')) || (v[0] === "'" && v.endsWith("'")))) return v.slice(1, -1);
    return v;
  }

  function renderFrontMatter(raw) {
    const rows = [];
    let cur = null;
    for (const line of raw.split(/\r?\n/)) {
      const m = /^(["']?[A-Za-z0-9_][^:]*?["']?):(?:[ \t]+(.*))?$/.exec(line);
      if (m && !/^\s/.test(line)) { cur = { key: unquote(m[1]), value: (m[2] || '').trim(), nested: [] }; rows.push(cur); }
      else if (cur) cur.nested.push(line);
    }
    if (!rows.length) return '';
    const cells = rows.map(r => {
      const nested = r.nested.join('\n').replace(/\s+$/, '');
      let value;
      if (/^[|>][+-]?$/.test(r.value)) {
        const text = dedent(nested);
        value = `<div class="twofold-fm-text">${escapeHtml(r.value[0] === '>' ? text.replace(/\n(?!\n)/g, ' ') : text)}</div>`;
      } else if (!r.value && nested.trim()) {
        const lines = dedent(nested).split('\n').filter(l => l.trim());
        if (lines.every(l => /^- /.test(l))) {
          value = lines.map(l => `<span class="twofold-chip">${escapeHtml(unquote(l.slice(2)))}</span>`).join(' ');
        } else {
          value = `<pre class="twofold-fm-nested">${escapeHtml(dedent(nested))}</pre>`;
        }
      } else if (/^\[.*\]$/.test(r.value)) {
        value = r.value.slice(1, -1).split(',').map(s => s.trim()).filter(Boolean)
          .map(s => `<span class="twofold-chip">${escapeHtml(unquote(s))}</span>`).join(' ');
      } else {
        value = escapeHtml(unquote(r.value));
      }
      return `<tr><th dir="auto">${escapeHtml(r.key)}</th><td dir="auto">${value}</td></tr>`;
    }).join('');
    return `<details class="twofold-frontmatter" open data-line="0"><summary>Properties <span class="twofold-count">${rows.length}</span></summary><table>${cells}</table></details>\n`;
  }

  function dedent(s) {
    const lines = s.split('\n');
    const indents = lines.filter(l => l.trim()).map(l => l.match(/^\s*/)[0].length);
    const n = indents.length ? Math.min(...indents) : 0;
    return lines.map(l => l.slice(n)).join('\n').trim();
  }

  // ---- Maths: $$ blocks always, ```math fences, and $inline$ when the file uses maths --

  function renderTex(tex, display, env) {
    env.hasMath = true;
    if (!root.katex) return `<code class="twofold-tex">${escapeHtml(tex)}</code>`;
    try {
      return root.katex.renderToString(tex, { displayMode: display, throwOnError: false, strict: 'ignore', trust: false });
    } catch (e) {
      return `<code class="twofold-tex twofold-tex-error" title="${escapeHtml(e.message || e)}">${escapeHtml(tex)}</code>`;
    }
  }

  function mathPlugin(md) {
    md.block.ruler.before('fence', 'twofold_math_block', function (state, startLine, endLine, silent) {
      if (state.sCount[startLine] - state.blkIndent >= 4) return false;
      const start = state.bMarks[startLine] + state.tShift[startLine];
      const first = state.src.slice(start, state.eMarks[startLine]).trim();
      if (!first.startsWith('$$')) return false;
      let content, last = startLine;
      if (first === '$$') {
        let found = false;
        for (last = startLine + 1; last < endLine; last++) {
          const s = state.bMarks[last] + state.tShift[last];
          const line = state.src.slice(s, state.eMarks[last]).trim();
          if (line.endsWith('$$')) { found = true; break; }
          if (s < state.eMarks[last] && state.sCount[last] < state.blkIndent) return false;
        }
        if (!found) return false;
        const closing = state.src.slice(state.bMarks[last] + state.tShift[last], state.eMarks[last]).trim().slice(0, -2);
        content = state.getLines(startLine + 1, last, state.tShift[startLine], false) + closing;
      } else if (first.length > 4 && first.endsWith('$$')) {
        content = first.slice(2, -2);
      } else {
        return false;
      }
      if (silent) return true;
      const token = state.push('twofold_math_block', 'div', 0);
      token.block = true;
      token.content = content;
      token.markup = '$$';
      token.map = [startLine, last + 1];
      state.line = last + 1;
      return true;
    }, { alt: ['paragraph', 'reference', 'blockquote', 'list'] });

    md.inline.ruler.after('escape', 'twofold_math_inline', function (state, silent) {
      if (!state.env.inlineMath) return false;
      const src = state.src, start = state.pos;
      if (src.charCodeAt(start) !== 0x24) return false;
      const display = src.charCodeAt(start + 1) === 0x24;
      const open = display ? 2 : 1;
      const firstChar = src.charCodeAt(start + open);
      if (isNaN(firstChar) || firstChar === 0x20 || firstChar === 0x09 || firstChar === 0x0A || firstChar === 0x24) return false;
      let pos = start + open;
      for (;;) {
        pos = src.indexOf(display ? '$$' : '$', pos);
        if (pos === -1) return false;
        const before = src.charCodeAt(pos - 1);
        const after = src.charCodeAt(pos + open);
        if (before === 0x5C || before === 0x20 || before === 0x09 || before === 0x0A) { pos += 1; continue; }
        if (!display && after >= 0x30 && after <= 0x39) { pos += 1; continue; }
        break;
      }
      if (!silent) {
        let tex = src.slice(start + open, pos);
        if (tex.length > 1 && tex[0] === '`' && tex.endsWith('`')) tex = tex.slice(1, -1);
        const token = state.push('twofold_math_inline', 'span', 0);
        token.content = tex;
        token.meta = { display };
      }
      state.pos = pos + open;
      return true;
    });

    md.renderer.rules.twofold_math_inline = (tokens, idx, o, env) => renderTex(tokens[idx].content, tokens[idx].meta.display, env);
    md.renderer.rules.twofold_math_block = (tokens, idx, o, env) =>
      `<div class="twofold-math"${lineAttr(tokens[idx], env)}>${renderTex(tokens[idx].content, true, env)}</div>\n`;
  }

  // ---- Code blocks, diagrams, tables ------------------------------------------------

  function highlightNow(code, lang) {
    if (!root.hljs || !lang) return null;
    const language = root.hljs.getLanguage(lang);
    if (!language || code.length > 200000) return null;
    try { return root.hljs.highlight(code, { language: lang, ignoreIllegals: true }).value; } catch (e) { return null; }
  }

  function blocksPlugin(md, options) {
    md.renderer.rules.fence = function (tokens, idx, o, env) {
      const t = tokens[idx];
      const info = (t.info || '').trim();
      const lang = info.split(/\s+/)[0].toLowerCase();
      const line = lineAttr(t, env);
      if (lang === 'mermaid') {
        env.hasMermaid = true;
        return `<div class="twofold-mermaid"${line}><pre class="twofold-mermaid-source">${escapeHtml(t.content)}</pre></div>\n`;
      }
      if (lang === 'math') {
        return `<div class="twofold-math"${line}>${renderTex(t.content, true, env)}</div>\n`;
      }
      const coloured = options.highlightNow ? highlightNow(t.content, lang) : null;
      const cls = lang ? ` class="language-${escapeHtml(lang)}"` : '';
      return `<div class="twofold-code"${line}${lang ? ` data-lang="${escapeHtml(lang)}"` : ''}><pre><code${cls}${coloured ? ' data-done="1"' : ''}>${coloured || escapeHtml(t.content)}</code></pre></div>\n`;
    };
    md.renderer.rules.code_block = function (tokens, idx, o, env) {
      return `<div class="twofold-code"${lineAttr(tokens[idx], env)}><pre><code>${escapeHtml(tokens[idx].content)}</code></pre></div>\n`;
    };
    const tableOpen = md.renderer.rules.table_open || ((tokens, idx, o, env, self) => self.renderToken(tokens, idx, o));
    const tableClose = md.renderer.rules.table_close || ((tokens, idx, o, env, self) => self.renderToken(tokens, idx, o));
    md.renderer.rules.table_open = (tokens, idx, o, env, self) => '<div class="twofold-table-wrap">' + tableOpen(tokens, idx, o, env, self);
    md.renderer.rules.table_close = (tokens, idx, o, env, self) => tableClose(tokens, idx, o, env, self) + '</div>\n';
    const image = md.renderer.rules.image;
    md.renderer.rules.image = function (tokens, idx, o, env, self) {
      tokens[idx].attrSet('loading', 'lazy');
      return image(tokens, idx, o, env, self);
    };
  }

  // ---- Structure: source lines, directions, anchors, task boxes, GitHub alerts -------

  function inlineText(token) {
    if (!token || !token.children) return token ? token.content : '';
    let out = '';
    for (const c of token.children) {
      if (c.type === 'text' || c.type === 'code_inline' || c.type === 'emoji' || c.type === 'twofold_math_inline') out += c.content;
      else if (c.type === 'softbreak' || c.type === 'hardbreak') out += ' ';
      else if (c.type === 'image') out += c.content || '';
    }
    return out;
  }

  function structurePlugin(md) {
    md.core.ruler.push('twofold_structure', function (state) {
      const env = state.env;
      const tokens = state.tokens;
      for (let i = 0; i < tokens.length; i++) {
        const t = tokens[i];
        if (t.map && t.nesting === 1) t.attrSet('data-line', String(t.map[0] + env.lineOffset));
        if (t.type === 'hr' && t.map) t.attrSet('data-line', String(t.map[0] + env.lineOffset));
        if (AUTO_DIRECTION.has(t.type)) t.attrSet('dir', 'auto');
        else if (CONTAINER_DIRECTION.has(t.type)) { const d = containerDirection(tokens, i); if (d) t.attrSet('dir', d); }

        if (t.type === 'html_block') env.hasRawHtml = true;
        if (t.type === 'inline' && t.children && !env.hasRawHtml) {
          for (const c of t.children) if (c.type === 'html_inline') { env.hasRawHtml = true; break; }
        }

        if (t.type === 'heading_open') {
          const text = inlineText(tokens[i + 1]).trim();
          let slug = slugify(text) || 'section';
          if (env.slugs[slug] !== undefined) { env.slugs[slug] += 1; slug = `${slug}-${env.slugs[slug]}`; }
          else env.slugs[slug] = 0;
          t.attrSet('id', slug);
          env.headings.push({ level: Number(t.tag.slice(1)), text, id: slug, line: t.map ? t.map[0] + env.lineOffset : 0 });
        }

        // "- [ ] task" and "- [x] done": a real box that can be ticked from the reading view.
        if (t.type === 'inline' && tokens[i - 1] && tokens[i - 1].type === 'paragraph_open' &&
            tokens[i - 2] && tokens[i - 2].type === 'list_item_open') {
          const m = /^\[([ xX])\](?=[ \t]|$)/.exec(t.content);
          const first = t.children && t.children[0];
          if (m && first && first.type === 'text' && first.content.startsWith(m[0])) {
            const li = tokens[i - 2];
            li.attrJoin('class', 'task-list-item');
            for (let j = i - 3; j >= 0; j--) {
              if ((tokens[j].type === 'bullet_list_open' || tokens[j].type === 'ordered_list_open') && tokens[j].level === li.level - 1) {
                tokens[j].attrJoin('class', 'contains-task-list');
                break;
              }
            }
            first.content = first.content.slice(m[0].length).replace(/^[ \t]/, '');
            const box = new state.Token('twofold_task', 'input', 0);
            box.meta = { checked: m[1] !== ' ', line: li.map ? li.map[0] + env.lineOffset : -1 };
            t.children.unshift(box);
          }
        }

        // GitHub alerts: "> [!NOTE]" and friends.
        if (t.type === 'blockquote_open' && tokens[i + 1] && tokens[i + 1].type === 'paragraph_open' &&
            tokens[i + 2] && tokens[i + 2].type === 'inline') {
          const m = /^\[!(note|tip|important|warning|caution)\][ \t]*(?:\n|$)/i.exec(tokens[i + 2].content);
          const kids = tokens[i + 2].children || [];
          if (m && kids[0] && kids[0].type === 'text') {
            const kind = m[1].toLowerCase();
            kids[0].content = kids[0].content.replace(/^\[![a-z]+\][ \t]*/i, '');
            if (kids[0].content === '') { kids.shift(); if (kids[0] && kids[0].type === 'softbreak') kids.shift(); }
            if (!kids.length) { tokens[i + 1].hidden = true; tokens[i + 3].hidden = true; }
            t.tag = 'div';
            t.attrJoin('class', `twofold-alert twofold-alert-${kind}`);
            for (let j = i + 1, depth = 1; j < tokens.length; j++) {
              if (tokens[j].type === 'blockquote_open') depth++;
              if (tokens[j].type === 'blockquote_close' && --depth === 0) { tokens[j].tag = 'div'; break; }
            }
            const title = new state.Token('twofold_alert_title', 'p', 0);
            title.meta = { kind };
            title.block = true;
            tokens.splice(i + 1, 0, title);
          }
        }
      }
    });

    md.renderer.rules.twofold_task = (tokens, idx) => {
      const m = tokens[idx].meta;
      return `<input type="checkbox" class="twofold-task" data-line="${m.line}"${m.checked ? ' checked' : ''}> `;
    };
    md.renderer.rules.twofold_alert_title = (tokens, idx) => {
      const [label, icon] = ALERTS[tokens[idx].meta.kind];
      // The label is drawn by CSS, so it doesn't count when the box works out whether its
      // text runs left-to-right or right-to-left: an Arabic note gets an Arabic layout.
      return `<p class="twofold-alert-title" data-label="${label}"><svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true">${icon}</svg></p>\n`;
    };
  }

  // ---- Raw HTML inside Markdown: keep the harmless parts, drop the rest ----------------
  //
  // Only the small raw-HTML pieces are checked (not the whole page), tag by tag against an
  // allow-list, so structure survives (a <div> opened in one block and closed in another)
  // and huge files stay fast. Unknown tags vanish but their text stays, like on GitHub.
  // The page's content-security rules are a second wall: nothing from a file can run.

  const HTML_TAGS = new Set(('a abbr b bdi bdo big blockquote br caption center cite code col colgroup dd del details dfn ' +
    'div dl dt em figcaption figure font h1 h2 h3 h4 h5 h6 hr i img input ins kbd li mark ol p picture pre q rp rt ruby ' +
    's samp small source span strike strong sub summary sup table tbody td tfoot th thead time tr tt u ul var video audio ' +
    'track wbr').split(' '));
  const HTML_ATTRS = new Set(('align alt border cellpadding cellspacing color colspan rowspan dir height width href ' +
    'hreflang id name lang loading media open src srcset sizes start reversed summary title type valign value checked ' +
    'controls loop muted poster abbr scope headers datetime cite face size span kind label default').split(' '));
  const URL_ATTRS = new Set(['href', 'src', 'srcset', 'poster', 'cite']);
  const SAFE_URL = /^(?:https?:|mailto:|tel:|#|\/|\.{1,2}\/|[^:&]*$|data:image\/(?:png|gif|jpe?g|webp|avif|svg\+xml)[;,])/i;
  const HTML_DROP = /<(script|style|template|noscript|iframe|object|embed|textarea|select|title|xmp|noembed|noframes|plaintext|svg|math)\b[\s\S]*?(?:<\/\1\s*>|$)/gi;
  const HTML_TAG = /<!--[\s\S]*?-->|<(\/?)([A-Za-z][\w:-]*)((?:\s+[^\s"'>\/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))?)*)\s*(\/?)>|<(?=[A-Za-z\/!?])/g;
  const HTML_ATTR = /([^\s"'>\/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g;

  function filterHtml(fragment) {
    return fragment.replace(HTML_DROP, '').replace(HTML_TAG, (all, close, name, attrs, selfClose) => {
      if (all.startsWith('<!--')) return all;
      if (name === undefined) return '&lt;';
      name = name.toLowerCase();
      if (!HTML_TAGS.has(name)) return '';
      if (close) return `</${name}>`;
      const kept = [];
      let checkbox = false;
      (attrs || '').replace(HTML_ATTR, (m, attr, v1, v2, v3) => {
        attr = attr.toLowerCase();
        if (!HTML_ATTRS.has(attr)) return '';
        const value = v1 !== undefined ? v1 : v2 !== undefined ? v2 : v3;
        if (URL_ATTRS.has(attr) && value !== undefined && !SAFE_URL.test(value.trim())) return '';
        if (name === 'input' && attr === 'type') checkbox = String(value).toLowerCase() === 'checkbox';
        kept.push(value === undefined ? attr : `${attr}="${value.replace(/"/g, '&quot;')}"`);
        return '';
      });
      if (name === 'input') { if (!checkbox) return ''; kept.push('disabled'); }
      return `<${name}${kept.length ? ' ' + kept.join(' ') : ''}${selfClose ? ' /' : ''}>`;
    });
  }

  function htmlPlugin(md) {
    md.renderer.rules.html_block = (tokens, idx) => filterHtml(tokens[idx].content);
    md.renderer.rules.html_inline = (tokens, idx) => filterHtml(tokens[idx].content);
  }

  // ---- The parser, built once per set of options --------------------------------------

  const cache = {};
  function parserFor(options) {
    const key = JSON.stringify([!!options.breaks, !!options.highlightNow]);
    if (cache[key]) return cache[key];
    const md = root.markdownit({ html: true, linkify: true, typographer: false, breaks: !!options.breaks });
    md.linkify.set({ fuzzyLink: false, fuzzyEmail: false, fuzzyIP: false });
    const use = (plugin, opts) => { if (plugin) md.use(plugin.full || plugin, opts); };
    use(root.markdownitFootnote);
    use(root.markdownitDeflist);
    use(root.markdownitMark);
    use(root.markdownitSub);
    use(root.markdownitSup);
    // :tada: style names only. Text smileys like ":)" stay as typed, as on GitHub.
    use(root.markdownitEmoji, { shortcuts: {} });
    mathPlugin(md);
    blocksPlugin(md, options);
    structurePlugin(md);
    htmlPlugin(md);
    cache[key] = md;
    return md;
  }

  // Runs of anything that isn't a space or punctuation count as words, in any script.
  // Apostrophes and hyphens inside a word keep it whole ("don't", "well-known").
  const SEPARATORS = '\\s!"#$%&()*+,.\\/:;<=>?@\\[\\\\\\]^_`{|}~\\u2000-\\u2018\\u201A-\\u206F\\u3000-\\u303F';
  const WORD = new RegExp(`[^${SEPARATORS}'\\-][^${SEPARATORS}]*`, 'g');
  function countWords(text) {
    const m = text.match(WORD);
    return m ? m.length : 0;
  }

  /**
   * render(text, options) -> { html, headings, words, minutes, hasRawHtml, hasMermaid, hasMath }
   * options: breaks (bool), inlineMath ('auto' | 'on' | 'off'), highlightNow (bool)
   */
  function render(text, options) {
    options = options || {};
    text = String(text || '').replace(/\r\n?/g, '\n');
    const env = { lineOffset: 0, headings: [], slugs: Object.create(null), hasRawHtml: false, hasMermaid: false, hasMath: false };
    let body = text, top = '';
    const fm = extractFrontMatter(text);
    if (fm) { body = fm.body; env.lineOffset = fm.lines; top = renderFrontMatter(fm.raw); }
    const mode = options.inlineMath || 'auto';
    env.inlineMath = mode === 'on' || (mode === 'auto' && /(^|\n)[ \t]*\$\$|```[ \t]*math|\\begin\{|\\\(/.test(body));
    const html = top + parserFor(options).render(body, env);
    const words = countWords(body);
    return {
      html,
      headings: env.headings,
      words,
      minutes: Math.max(1, Math.round(words / 220)),
      hasRawHtml: env.hasRawHtml,
      hasMermaid: env.hasMermaid,
      hasMath: env.hasMath
    };
  }

  root.TwofoldRender = { render, slugify, escapeHtml, version: '1.0' };
})(typeof globalThis !== 'undefined' ? globalThis : this);
