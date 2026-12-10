#!/bin/bash
# Publishes a version of 2fold on its GitHub page: a disk image with 2fold next to a shortcut to
# Applications, and a page saying what's new and how to install it.
#
#   ./release.sh publish 1.0   build, self-test, check and pack 1.0, then publish it as the newest release
#   ./release.sh notes 1.0     rewrite the release page from CHANGELOG.md
#
# Before "publish": Resources/Info.plist has the version, CHANGELOG.md has a "## 1.0" section
# whose "- " lines are what's new, and everything is committed and pushed.
set -euo pipefail
cd "$(dirname "$0")"

REPO="Ava-AgentOne/2fold"
COMMAND="${1:-}"
VERSION="${2:-}"
if [[ -z "$COMMAND" || -z "$VERSION" ]]; then
  awk 'NR == 1 { next } /^#/ { print; next } { exit }' "$0"
  exit 1
fi
TAG="v$VERSION"
OUT="release/$VERSION"
DMG="2fold-$VERSION.dmg"
APP="build/2fold.app"

fail() {
  echo "release.sh: $*" >&2
  exit 1
}

# What's new: the "- " lines under "## <version>" in CHANGELOG.md.
notes() {
  awk -v heading="## $VERSION" '
    index($0, "## ") == 1 { on = ($0 == heading || index($0, heading " ") == 1); next }
    on && /^- /' CHANGELOG.md
}

# The release page. One line per paragraph: GitHub keeps every line break on a release page.
page() {
  printf "What's new in 2fold %s:\n\n" "$VERSION"
  notes
  cat <<EOF

## Get it

Download \`$DMG\` below, open it and drag 2fold into Applications. The first time you open 2fold, macOS says it can't check it, because 2fold isn't signed through Apple's paid developer program: click Done, then open System Settings › Privacy & Security, scroll down and click **Open Anyway** (once). The Finder preview (select a Markdown file and press Space) works once 2fold has been opened.

2fold needs a Mac with Apple Silicon (M1 or newer) and macOS 14 or newer.
EOF
}

case "$COMMAND" in
  publish)
    have=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
    [[ "$have" == "$VERSION" ]] || fail "Resources/Info.plist says $have, not $VERSION"
    [[ -n "$(notes)" ]] || fail "CHANGELOG.md has no \"## $VERSION\" section with \"- \" lines"
    [[ -z "$(git status --porcelain)" ]] || fail "commit everything first"
    git fetch -q --tags origin
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "push main first"
    if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then fail "$TAG is on GitHub already"; fi

    rm -rf "$OUT"
    mkdir -p "$OUT"
    ./build.sh --selftest > "$OUT/build.log" 2>&1 || { tail -20 "$OUT/build.log"; fail "the build or the self-test failed"; }
    built=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
    [[ "$built" == "$VERSION" ]] || fail "the build says $built"
    codesign --verify --deep --strict "$APP" || fail "the build's signature doesn't check out"
    # Nothing from this Mac in what people download: build-folder paths hold the account name.
    if grep -r -a -l -F "/Users/$(id -un)" "$APP"; then fail "the files above hold this Mac's paths"; fi

    # The disk image: 2fold next to a shortcut to Applications, to drag it onto.
    stage=$(mktemp -d)
    ditto "$APP" "$stage/2fold.app"
    ln -s /Applications "$stage/Applications"
    hdiutil create -quiet -volname "2fold $VERSION" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$OUT/$DMG"
    rm -rf "$stage"
    hdiutil verify -quiet "$OUT/$DMG" || fail "the disk image doesn't verify"

    page > "$OUT/page.md"
    gh release create "$TAG" --repo "$REPO" --target "$(git rev-parse HEAD)" --title "2fold $VERSION" \
      --notes-file "$OUT/page.md" --latest "$OUT/$DMG"
    git fetch -q --tags origin
    echo "Published $TAG: https://github.com/$REPO/releases/tag/$TAG"
    ;;

  notes)
    mkdir -p "$OUT"
    page > "$OUT/page.md"
    gh release edit "$TAG" --repo "$REPO" --notes-file "$OUT/page.md"
    echo "Rewrote the page of $TAG"
    ;;

  *)
    fail "commands: publish, notes (see the top of this file)"
    ;;
esac
