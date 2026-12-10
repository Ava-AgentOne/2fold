<p align="center">
  <img src="Design/icon-1024.png" alt="" width="128"><br><br>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Design/wordmark-dark.png">
    <img src="Design/wordmark-light.png" alt="2fold" width="300">
  </picture>
</p>

<p align="center"><b>A Markdown reader and editor for the Mac.</b><br>
Small (8.5 MB), fast, works offline. No ads, no account, no subscription.</p>

<p align="center">
  <a href="https://github.com/Ava-AgentOne/2fold/releases/latest"><strong>Download the latest version</strong></a>
  · <a href="CHANGELOG.md">What's new</a><br>
  For Macs with Apple Silicon (M1 or newer) and macOS 14 or newer.
</p>

## What it does

**Reading**
- Draws everything GitHub does: tables, task lists, code with colours (over 200 languages),
  footnotes, the five note boxes (`> [!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`,
  `[!CAUTION]`), emoji names like `:tada:`, maths (`$$ … $$`), and Mermaid diagrams.
- Arabic and English in the same file: every paragraph, list, table and note box runs in
  the direction of its own text.
- The `---` settings block at the top of a file shows as a tidy Properties box.
- Pictures next to the file show up; links to other Markdown files open in 2fold, at the
  right heading.
- Big files stay quick: a 1.5 MB chat log appears in about a third of a second.
- Updates by itself when another app (or Claude) changes the file, and keeps your place.
  If you're reading at the very end of a growing log, it follows the new lines.
- Remembers where you were in each file.

**Editing**
- **Read**, **Side by Side** and **Edit** views (⌘1, ⌘2, ⌘3; ⌘E switches between reading
  and editing). Side by side, both halves scroll together.
- Markdown is coloured as you type. Lists, numbered lists, tasks and quotes continue on
  Return; Return on an empty item ends the list. Tab and Shift-Tab move list items in and out.
- Format menu: ⌘B bold, ⌘I italic, ⌘K link, headings (⌥⌘1–6), lists, tables, code blocks.
- Tick a task box in the reading view and the file changes too.
- Drop a picture or file onto the editor to insert a link to it.
- Saves on its own about two seconds after you stop typing; File ▸ Revert to Saved and
  the version browser work as in any Mac app.

**Everywhere**
- Tabs: open files join one window. Two files with the same name (say `CLAUDE.md` from two
  projects) show their folder in the tab.
- Sidebar: the file's headings (with a filter box), or the other Markdown files in the
  same folder.
- Find with a match count (⌘F, ⌘G), zoom (⌘+ / ⌘−), light and dark, sans or serif text,
  three page widths.
- Print and Export as PDF, laid out for paper.
- **Finder preview:** select a Markdown file in Finder and press Space to see it drawn.
- **Updates:** 2fold looks for a new version now and then and offers it in a small window, with
  what's new; it installs it when you say so. To look, it downloads one small file from this
  page: nothing about you or your files is sent. Settings › Software update switches it off.

## Install

2fold needs a Mac with Apple Silicon (M1 or newer) and macOS 14 or newer.

1. Download `2fold-<version>.dmg` from the
   [latest release](https://github.com/Ava-AgentOne/2fold/releases/latest).
2. Open it and drag **2fold** onto **Applications**.
3. Open 2fold from Applications. The first time, macOS says it can't check 2fold, because 2fold
   isn't signed through Apple's paid developer program. Click **Done**, open **System Settings ›
   Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

The Finder preview (select a Markdown file and press Space) works once 2fold has been opened.
From version 1.1 on, 2fold updates itself (it asks first).

## Make it the Markdown app

2fold ▸ **Make 2fold the Default for Markdown Files…**, or in Finder: Get Info on any `.md`
file ▸ Open with ▸ 2fold ▸ Change All.

## Building

Needs macOS 14 (Sonoma) or later. No Xcode needed, only the Command Line Tools:

```bash
./build.sh             # builds build/2fold.app
./build.sh --selftest  # builds, then runs 2fold's 45 checks (no window opens)
./build.sh --install   # builds, puts 2fold in Applications and starts it
```

The open-source libraries 2fold draws with are in `Web/vendor`, fetched at fixed versions
by `Scripts/fetch-vendor.sh`. Their licences are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)
and inside the app (Help ▸ Open-Source Licences).

## Licence

MIT, see [LICENSE](LICENSE). The bundled libraries keep their own licences (above).
