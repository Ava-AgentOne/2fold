#!/bin/bash
# Publishes a version of 2fold on its GitHub page, the way Baro's releases work: a test release
# first, tried on this Mac, then promoted so every copy of 2fold (1.1 and later) offers it.
#
#   ./release.sh test 1.1      build, self-test, check, pack and sign 1.1, then publish it as a
#                              TEST release: no copy of 2fold is offered it. Prints how to try it here.
#   ./release.sh promote 1.1   make that same release the newest: every 2fold offers it
#   ./release.sh notes 1.1     rewrite the release page from CHANGELOG.md
#
# Before "test": Resources/Info.plist has the version and TwofoldUpdatePublicKey, CHANGELOG.md has
# a "## 1.1" section whose "- " lines are what's new, Scripts/test-update.sh passed, everything is
# committed and pushed, and the release key is in this Mac's Keychain (swift
# Scripts/release-tool.swift create-key, once).
#
# A new release key (swift Scripts/release-tool.swift rotate-key, its public half put into
# Info.plist): "test" sees that the newest release trusts the previous key and signs this one
# version with it. Copies install it as usual and take only the new key from then on.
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
ZIP="2fold-$VERSION.zip"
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

# The release page; "test" puts a line on top saying nobody is offered it yet. One line per
# paragraph: GitHub keeps every line break on a release page.
page() {
  if [[ "$1" == test ]]; then
    printf '**Test release:** no copy of 2fold is offered this version yet.\n\n'
  fi
  printf "What's new in 2fold %s:\n\n" "$VERSION"
  notes
  cat <<EOF

## Get it

- **New to 2fold:** download \`$DMG\` below, open it and drag 2fold into Applications. The first time you open 2fold, macOS says it can't check it, because 2fold isn't signed through Apple's paid developer program: click Done, then open System Settings › Privacy & Security, scroll down and click **Open Anyway** (once). 2fold needs a Mac with Apple Silicon (M1 or newer) and macOS 14 or newer.
- **Already have 2fold 1.1 or later:** it offers this version by itself (or choose 2fold › Check for Updates…).
- **Have 2fold 1.0:** download this version once as above; from then on 2fold updates itself.

\`$ZIP\` and \`latest.json\` are what 2fold's own updater reads. Every update is checked against a signature that only 2fold's release key can make.
EOF
}

case "$COMMAND" in
  test)
    have=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
    [[ "$have" == "$VERSION" ]] || fail "Resources/Info.plist says $have, not $VERSION"
    key=$(/usr/libexec/PlistBuddy -c "Print :TwofoldUpdatePublicKey" Resources/Info.plist 2>/dev/null) \
      || fail "Resources/Info.plist has no TwofoldUpdatePublicKey (swift Scripts/release-tool.swift create-key)"
    [[ "$key" == "$(swift Scripts/release-tool.swift public-key)" ]] \
      || fail "Resources/Info.plist's TwofoldUpdatePublicKey isn't the release key in this Mac's Keychain"
    [[ -n "$(notes)" ]] || fail "CHANGELOG.md has no \"## $VERSION\" section with \"- \" lines"
    [[ -z "$(git status --porcelain)" ]] || fail "commit everything first"
    git fetch -q --tags origin
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "push main first"
    if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then fail "$TAG is on GitHub already"; fi

    # The key the copies out there trust: the one inside the newest release. After rotate-key
    # it is the previous key, and this version is signed with that one. A newest release without
    # a key (1.0, before the updater) trusts nothing: its copies are updated by hand.
    sign=()
    newest=$(gh release list --repo "$REPO" --exclude-drafts --exclude-pre-releases --json tagName,isLatest \
      --jq '.[] | select(.isLatest) | .tagName')
    if [[ -n "$newest" ]]; then
      trusted=$(git show "$newest:Resources/Info.plist" | plutil -extract TwofoldUpdatePublicKey raw - 2>/dev/null) || trusted=""
      if [[ -n "$trusted" && "$trusted" != "$key" ]]; then
        [[ "$(swift Scripts/release-tool.swift public-key --previous 2>/dev/null)" == "$trusted" ]] \
          || fail "$newest trusts another release key, and it isn't this Mac's previous key"
        echo "A new release key: $VERSION is signed with the previous one, which $newest trusts."
        sign=(--previous-key --public-key "$trusted")
      fi
    fi

    rm -rf "$OUT"
    mkdir -p "$OUT"
    ./build.sh --selftest > "$OUT/build.log" 2>&1 || { tail -20 "$OUT/build.log"; fail "the build or the self-test failed"; }
    built=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
    [[ "$built" == "$VERSION" ]] || fail "the build says $built"
    [[ "$(/usr/libexec/PlistBuddy -c "Print :TwofoldUpdatePublicKey" "$APP/Contents/Info.plist")" == "$key" ]] \
      || fail "the build doesn't carry the release key"
    codesign --verify --deep --strict "$APP" || fail "the build's signature doesn't check out"
    # Nothing from this Mac in what people download: build-folder paths hold the account name.
    if grep -r -a -l -F "/Users/$(id -un)" "$APP"; then fail "the files above hold this Mac's paths"; fi

    # The zip the updater downloads, and a disk image for a first install: 2fold next to a
    # shortcut to Applications, to drag it onto.
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/$ZIP"
    stage=$(mktemp -d)
    ditto "$APP" "$stage/2fold.app"
    ln -s /Applications "$stage/Applications"
    hdiutil create -quiet -volname "2fold $VERSION" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$OUT/$DMG"
    rm -rf "$stage"
    hdiutil verify -quiet "$OUT/$DMG" || fail "the disk image doesn't verify"

    notes > "$OUT/notes.txt"
    swift Scripts/release-tool.swift feed --version "$VERSION" --zip "$OUT/$ZIP" \
      --url "https://github.com/$REPO/releases/download/$TAG/$ZIP" --notes "$OUT/notes.txt" \
      --minimum-macos "$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)" \
      --out "$OUT/latest.json" ${sign[@]+"${sign[@]}"}
    page test > "$OUT/page.md"

    gh release create "$TAG" --repo "$REPO" --target "$(git rev-parse HEAD)" --title "2fold $VERSION" \
      --notes-file "$OUT/page.md" --prerelease --latest=false "$OUT/$DMG" "$OUT/$ZIP" "$OUT/latest.json"
    git fetch -q --tags origin
    echo
    echo "Published $TAG as a test release: https://github.com/$REPO/releases/tag/$TAG"
    echo "To try it, the installed 2fold offers it as if it were older (quit it first: its documents are saved):"
    echo "  osascript -e 'quit app \"2fold\"'; open /Applications/2fold.app --args --test-update-feed https://github.com/$REPO/releases/download/$TAG/latest.json --test-pretend-version 0.0.1"
    echo "Then: ./release.sh promote $VERSION"
    ;;

  promote)
    mkdir -p "$OUT"
    page final > "$OUT/page.md"
    gh release edit "$TAG" --repo "$REPO" --prerelease=false --latest --notes-file "$OUT/page.md"
    echo "Promoted $TAG. What every 2fold now reads:"
    "$APP/Contents/MacOS/2fold" --check-update --test-pretend-version 0.0.1
    if swift Scripts/release-tool.swift public-key --previous >/dev/null 2>&1; then
      echo
      echo "This Mac's Keychain still holds the previous release key. Once the copies out there"
      echo "have moved to $VERSION: swift Scripts/release-tool.swift forget-previous-key"
    fi
    ;;

  notes)
    mkdir -p "$OUT"
    if [[ "$(gh release view "$TAG" --repo "$REPO" --json isPrerelease --jq .isPrerelease)" == true ]]; then
      page test > "$OUT/page.md"
    else
      page final > "$OUT/page.md"
    fi
    gh release edit "$TAG" --repo "$REPO" --notes-file "$OUT/page.md"
    echo "Rewrote the page of $TAG"
    ;;

  *)
    fail "commands: test, promote, notes (see the top of this file)"
    ;;
esac
