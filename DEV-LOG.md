# 2fold — development log

## 2026-12-09 — v1.0: built, tested, installed

**The ask.** Fed up with half-baked Markdown readers. Build our own Mac app; option "A":
app + Finder Space-bar preview; also editing; use the Markdown app that opened .md files
until now as the reference. Built under the name "Folio"; renamed **2fold** the same day
(see "The name" below).

### The reference: the Markdown app used until now

Its good parts: contents sidebar, word count + reading time + zoom in a status bar, find
with a match count, drop zone, light/dark switch, Save as PDF. Its weak spots: it loads its
drawing libraries from the internet (no internet, no page), shows an ad in the window **and
in every exported PDF**, one file at a time, never refreshes by itself, no editing, nothing
for right-to-left text, heading links break on Arabic, and its "smart typography" turns
`--install` into `–install`. 2fold keeps the good parts and fixes the rest.

### What your files needed (measured)

401 Markdown files in the hub (plus 272 chat logs), 22 with Arabic, 144 with tables,
38 with a `---` settings block, chat logs up to 1.5 MB with up to 2,353 headings each.

### Libraries

Downloaded with your OK ("A") from the npm registry at fixed versions at least two weeks
old, each checked against the registry's fingerprint (`Scripts/fetch-vendor.sh`):
markdown-it 15.0.3 (+ footnote, deflist, mark, sub, sup, emoji), KaTeX 0.19.1 (maths),
highlight.js 11.12.0 (code colours), Mermaid 12.3.0 (diagrams; 12.4 was too new).
DOMPurify and texmath were tried and dropped (own code was faster / safer for these files).
6.3 MB inside the app; licences in THIRD-PARTY-NOTICES.md and Help ▸ Open-Source Licences.

### The reading view (tested in the browser test page first)

- Draws the whole GitHub set plus maths, diagrams, notes, footnotes, Properties box.
- **Arabic:** first try ran Arabic lists, tables and note boxes left-to-right (a box can't
  "see" the Arabic inside it). Fixed: 2fold decides each box's direction from its first
  letter. Checked: Arabic list, table, task and note all right-to-left; English stays left.
- **Speed on the 1.5 MB chat log:** first try 1.6 s frozen. Measured: 0.57 s of that was
  cleaning raw HTML over the whole page, 0.66 s laying out 24,000 elements, 0.12 s the word
  counter. Fixes: check only the 94 raw-HTML bits (own allow-list filter), show the first
  part at once and the rest in slices, faster word count, emoji text-smileys off.
  Result: **on screen in ~0.32 s**, complete in ~1.7 s, window never freezes.
- Redraws keep your place (lines added above are allowed for; at the very end you stay at
  the end, so a growing log follows). Checked: 4 lines added at the top moved the view
  exactly 4 lines.
- Harmful HTML in a file can't run anything: tested `<script>`, `onerror=`, `javascript:`
  links (also disguised), frames, borrowed styles — all removed; plus a strict page policy.

### The app

Native Swift (no Xcode): windows with tabs, sidebar (Contents with filter / Files in this
folder), Read / Side by Side / Edit, editor with Markdown colours, find bar, status bar,
print and PDF, welcome window, settings, icon (two pages + coral `#` on a blue tile).
Installed as `/Applications/2fold.app` (8.5 MB).

Checked in the installed app:
- Feature Tour, your school DEV-LOG (Arabic phrases), Baro's and Remux's CLAUDE.md, the
  1.5 MB chat log: all draw correctly. Two `CLAUDE.md` tabs show "— Baro" / "— Remux".
- Side by Side: sidebar click moves both halves to the heading.
- Ticking a task box in the page wrote `- [x] Write the README` into the file.
- Live refresh: lines appended by a script and a whole-file swap (how many editors save)
  both showed up at once, sidebar and word count included.
- Find: count and next match work (fixed: it counted hidden diagram style text, 83 → 10).
- PDF: 4 A4 pages, maths, diagram, Arabic right-to-left. Fixed after looking at it: tables
  split across pages, highlights/code shading/note colours not printed, a code box's right
  edge cut, a heading left alone at a page bottom. Re-printed through the same print path:
  all four fixed.
- Fixed from the screenshots: a leftover divider line in Read view; bulky scroll bars under
  code; spelling underlines inside code; tab titles that would have read
  `Optional("CLAUDE.md")`; the welcome window staying open; which side leads when scrolling
  side by side (now: the side you last scrolled, clicked or typed in).
- Edits now reach the file ~2 s after typing stops (before: only when you switch apps or
  quit — not good when Claude reads the same file).

**Self-test** (`./build.sh --selftest`, 40 checks, no window): lists continuing on Return,
Tab/Shift-Tab, bold on/off, headings, task ticks + undo, line endings, byte-order mark,
old Windows encodings, Arabic saved as UTF-8, contents list, word count, and the renderer
(tables, maths, notes, ticks, diagram, Arabic direction, footnotes, harmful HTML, prices and
`$HOME` not turned into maths, `--install` kept, file names not turned into web links).
It found a real bug on its first run: files with Windows line endings weren't converted
(to Swift, "\r\n" is one character). Fixed; all 40 pass.

### Finder Space-bar preview — and the crash dialogs you saw

The preview runs 2fold's same drawing code inside the sandbox and hands Finder a finished
page (code coloured, maths drawn, pictures next to the file packed in; diagrams shown as
text with a note).

To test it I used Apple's Quick Look tool (`qlmanage`) in its save-to-folder mode, which
**crashed several times — those were the crash notices**. Cause, found in the system log:
that mode doesn't load Quick Look's on-screen framework, so macOS can't find the piece
(`QLPreviewExtensionHostContext`) every preview of this kind needs. It's a limit of the
test tool, not of 2fold; Finder always has that framework loaded. I switched 2fold's
preview off while investigating, then checked it the way Finder runs it: **"2fold preview
ready: 401,593 bytes, 58 ms"**, no crash, and the saved page looks like the app.
Also needed: the platform/SDK settings Xcode normally adds (now added by `build.sh`).
The preview is switched on again.

### 2fold opens Markdown files now (2026-12-09, your yes)

Made 2fold the default app for Markdown (`net.daringfireball.markdown`). Checked: macOS now
picks 2fold for Baro's CLAUDE.md, 2fold's DEV-LOG.md, the hub README.md and a chat log. To
switch back: Finder ▸ Get Info on any `.md` file ▸ Open with ▸ the other app ▸ Change All.
The previous app itself is untouched (still in Applications).

### The name: Folio → 2fold (2026-12-09)

Before the first commit you asked whether "Folio" was already used. It is, in our exact
corner: **Folio: Markdown Library** (Mac App Store, editor/preview/split views),
**Folio: Markdown+RST+Code+PDF** (iPhone/iPad, also runs on Mac) and **ToolStack Folio**
(Linux Markdown notes), plus several unrelated Folios. Checked other names the same way
(web, App Store, GitHub): Downright, Lectern, Quire, Mado, Foglio, Recto, Octavo, FolioMD,
Inkdown, Inko, Readown, Penmark, Qalam, Pilcrow, Marky, Midad, Mardo — all taken, most by
Markdown tools. Free: Infolio, Markfolio, Sahifa, Twofold. You picked **Twofold**, written
**2fold**: two views (read ⇄ edit), two directions (English ⇄ Arabic), and a folio is a sheet
folded in two. "2fold" itself: no app found; GitHub has only two empty projects.

Done: app, menus, Finder preview, folder (`Folio/` → `2fold/`), notes all say 2fold; inside
the code it's "Twofold" (names there can't start with a digit). New ids
`com.avaagentone.twofold` (+ `.quicklook`). Old Folio.app unregistered and moved to the
Trash; its settings, caches and tour copy removed (its empty 28 KB preview sandbox folder is
protected by macOS and stays — harmless). The hub's sync maps the old folder name, so this
chat was filed into `2fold/Conversations`. Checked after the rename: selftest 40/40, 2fold
installed, your `.md` files open in 2fold, Finder preview "2fold preview ready … 61 ms".

### Logo (2026-12-09)

First drew three new app icons; you preferred the original two-pages icon, so it stays (it
was never replaced; the drafts are deleted). What you asked for instead: a logo for the
*name*, shown inside the app. It's drawn by code (`Sources/Twofold/Wordmark.swift`), so it's
sharp at any size and its colours follow light and dark mode, in the icon's coral and deep
blue. Three styles, rendered by the app itself (`2fold --render-wordmarks <folder>`) as the
welcome window shows them:
- **A · Crease:** the word folded along a steep diagonal, lower part turned over (darker,
  soft shadow). First version's fold was too flat and read as crossed-out text, and a
  nudge made the strokes jog; both fixed.
- **B · Corner badge:** the "2" on a coral tile with a folded corner, then "fold".
- **C · Folded strip:** the letters printed on a paper strip folded like a leaflet. First
  version split it into "2 fo ld"; letters pulled together.

**You picked C, the folded strip.** It went into the app the next day (below).

## 2026-12-10 — the name logo goes in; a View-menu bug fixed

### The name logo in place

- **Welcome window:** the folded strip replaces the plain "2fold" text under the icon.
- **About window** (2fold ▸ About 2fold): 2fold's own now, because the standard Mac one can
  only show text. Icon, logo, version, one line on what 2fold is, and a link to the
  open-source licences.
- **README:** icon and logo at the top. The logo is two pictures, a light one and a dark one
  (`Design/wordmark-light.png`, `Design/wordmark-dark.png`, drawn by the app itself with
  `2fold --render-wordmarks <folder>`); GitHub and 2fold each show the one that matches
  light or dark mode.
- 2fold now reads such light/dark picture pairs in any Markdown file (the `<picture>` HTML
  that GitHub READMEs use): the pictures are found next to the file, like ordinary ones.
  The Finder preview shows the ordinary (light) one.
- Only the chosen style is left in the code; A and B are gone.

Checked by eye: both windows in light and in dark; the README inside 2fold swaps to the
dark picture in dark mode; the About window closes and opens again; its licences link opens
the licences. Self-test: 42 of 42.

### Bug: View ▸ Appearance broke 2fold's windows (fixed)

Found while checking the logo in dark mode. Choosing Light or Dark from **View ▸ Appearance**
changed nothing, and after that no new window could open (the About window never appeared).
The menu command had the same internal name macOS uses for its own light/dark setting, so
macOS answered it instead of 2fold, and took the menu item itself as the new look. In 2fold
since v1.0; the Appearance choice in the Settings window was never affected.

Fixed by renaming that command, and the three next to it that were named the same way. A new
self-test check goes through every menu command and fails if macOS already answers one of
2fold's command names: it caught this bug before the fix and passes after it. Also, the About
and Settings windows are now kept when closed, so opening them again is safe.

### No other app named in the repository

2fold is going on GitHub, so the README and these notes no longer name the Markdown app 2fold
replaced, or compare 2fold with it: 2fold stands on its own (your wish, 2026-12-10). Nothing
in the app itself ever named it.

### On GitHub (2026-12-10, your yes)

2fold is public now: **github.com/Ava-AgentOne/2fold**, with the MIT licence, like Baro
(anyone may use and change the code if they keep the line "Copyright (c) 2026 Ava-AgentOne").
Checked before publishing: nothing personal in any file or in the history, no passwords or
keys, and the only author shown is Ava-AgentOne. The README now also says which macOS 2fold
needs (14 or later) and which licence it has.

### Download on GitHub (2026-12-10, your yes)

People can now download 2fold: the "Download the latest version" link at the top of the README
leads to **github.com/Ava-AgentOne/2fold/releases/latest**. Version 1.0 is a 3.6 MB disk image:
open it and drag 2fold onto Applications. The README and the release page say how to get past
macOS's warning the first time (System Settings › Privacy & Security › Open Anyway, once), as
for Baro: 2fold isn't signed through Apple's paid developer program either.

Made by `./release.sh publish <version>`, like Baro's but without Baro's self-updater: it
builds, runs the self-test, checks the app's signature and that no file holds this Mac's paths,
makes the disk image and publishes it with the notes from the new `CHANGELOG.md`.

Checked: a dry run first (the disk image opened: 2fold plus a shortcut to Applications, the
signature fine, the Finder preview inside); then the file downloaded through the README's link
was identical to the one built here, and the app inside checked out. The release page's install
paragraph first broke mid-sentence (GitHub keeps every line break there); fixed.
Not checked: the first launch on another Mac (this Mac has 2fold already), including when the
Finder preview starts working there. Apple Silicon only, like Baro.

### Updates from inside the app (1.1, 2026-12-10, your ask)

2fold now updates itself, like Baro: Baro's updater carried over almost line for line, with
one change, because 2fold holds documents and Baro doesn't.
- **What you see:** a minute after 2fold opens, and every 6 hours, it looks for a new version.
  If there is one, a small window opens by itself (once per version, without taking the
  keyboard) with what's new, Later and Install Now. **2fold ▸ Check for Updates…** looks right
  away; while a version waits it reads "Update to 2fold 1.1…". **Settings ▸ Software update**:
  the switch for the automatic check, and Check Now.
- **Install Now:** the download is checked first (only from 2fold's GitHub page, its check code,
  the release key's signature, that it is 2fold in the promised version, the code signature).
  Only then are your documents saved and closed, as File ▸ Close All does (a question about an
  untitled document can be cancelled, which stops the install with nothing changed). 2fold
  quits, the new copy is swapped in, the Finder preview registered again, and 2fold opens with
  the same documents.
- **The release key** (your OK): made today, kept only in this Mac's Keychain as "2fold release
  key"; never shown or uploaded. **Your step: back it up** with `swift Scripts/release-tool.swift
  backup-key` in the 2fold folder (it puts the key on the clipboard for your password manager;
  paste it there, then copy something else). Without it, a new Mac couldn't sign updates and
  people would download the next version by hand once.
- **Wording:** 2fold now goes online to look for new versions, so "no internet" is gone: the About
  window says "No ads, no account; online only for updates", the README "works offline", and
  Settings says what the check sends (one small file is downloaded; nothing about you or your
  documents is sent). The repository's description too.
- **Releases** now go like Baro's: `./release.sh test` publishes a test release (no copy is
  offered it), it is tried on this Mac, then `./release.sh promote` makes it the newest.

Checked: self-test 45 of 45; the offline update tests 19 of 19 (`Scripts/test-update.sh`, with
throwaway copies and keys: a good update in 4 s, five bad ones refused, only newer versions
offered, the window once per version, a key change). By eye: the update window, the Settings
section, the menu item, the About window. Then for real: 1.1 published as a test release; the 2fold
in Applications, pretending to be 0.0.1, opened the update window by itself, and Install Now
replaced it with GitHub's copy in about 2 s (every file identical to the zip on GitHub), the
Finder preview registered again, 2fold still your default for Markdown. A second run with a note
open (a throwaway one in a scratch folder): it was closed, and 2fold reopened with it, the typed
edit in place.
Not checked: an edit typed less than 2 s before Install Now (2fold's own autosave saved the test
edit first); it is saved the way File ▸ Close saves.

## 2026-12-11 — 1.1 released to everyone (your word)

`./release.sh promote 1.1` made 1.1 the newest release. Checked: GitHub lists it as Latest; the
README's download link and the update file both lead to 1.1; a copy pretending to be older is
offered 1.1 with its notes; your installed 2fold says it is the newest; the disk image behind the
download link is the one built here. For a minute or two after the promotion, GitHub's address
for the newest update file still answered "not found" (its cache catching up), so the check right
after promoting said there was nothing to offer; a minute later it was fine.

From now on, copies of 1.1 update themselves when a newer version is promoted. Copies of 1.0
need 1.1 downloaded once.

## Not done / to decide

- Not checked by eye in the app (windows were behind others, where macOS stops drawing
  web pages): the Read-view divider fix. Checked in code and by the layout.
- On GitHub since 2026-12-10 (public, MIT). New changes go there only when you say so.
- Not tried on another Mac: the download's first launch, and when its Finder preview starts working.
- Copies of 1.0 can't update themselves: they need 1.1 downloaded once.
- Your step: back up the release key (`swift Scripts/release-tool.swift backup-key`).
- Ideas: Export as HTML, Quick Look thumbnails, wiki-links, an Intel build.
