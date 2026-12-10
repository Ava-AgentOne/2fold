#!/bin/bash
# 2fold: fetch the open-source libraries that draw Markdown, at fixed versions.
#
#   Scripts/fetch-vendor.sh
#
# Downloads each package from the npm registry with `npm pack` (npm checks every
# package against the registry's sha512 fingerprint), unpacks each one into its own
# empty folder outside the project, and copies only the browser-ready files into
# Web/vendor/. Nothing is installed and no package code runs here.
# To update a library: change its version below (pick one at least two weeks old),
# run this, rebuild, and test on real files.
set -euo pipefail
cd "$(dirname "$0")/.."

PACKAGES=(
  markdown-it@15.0.3
  markdown-it-footnote@4.0.0
  markdown-it-deflist@4.0.0
  markdown-it-emoji@3.1.0
  markdown-it-mark@4.0.0
  markdown-it-sub@2.0.0
  markdown-it-sup@2.0.0
  katex@0.19.1
  @highlightjs/cdn-assets@11.12.0
  mermaid@12.3.0
)
# Code languages added on top of highlight.js's built-in common set.
HLJS_EXTRA=(arduino dockerfile powershell nginx latex cmake protobuf scala dart elixir
            haskell x86asm armasm verilog matlab groovy julia clojure erlang fsharp
            ocaml nix vim apache awk tcl)

DL="$(mktemp -d -t twofold-vendor)"
trap 'rm -rf "$DL"' EXIT
mkdir -p "$DL/tgz" "$DL/x"
( cd "$DL/tgz" && npm pack --ignore-scripts --json "${PACKAGES[@]}" > "$DL/pack.json" 2>/dev/null )
for t in "$DL"/tgz/*.tgz; do
  n="$(basename "$t" .tgz)"; mkdir -p "$DL/x/$n"; tar -xzf "$t" -C "$DL/x/$n"
done
X="$DL/x"

OUT=Web/vendor
rm -rf "$OUT"
mkdir -p "$OUT/katex/fonts" "$OUT/hljs/styles"
cp "$X/markdown-it-15.0.3/package/dist/browser/markdown-it.umd.min.js" "$OUT/markdown-it.min.js"
for p in footnote-4.0.0 deflist-4.0.0 mark-4.0.0 sub-2.0.0 sup-2.0.0; do
  name="${p%-*}"; cp "$X/markdown-it-$p/package/dist/markdown-it-$name.min.js" "$OUT/"
done
cp "$X/markdown-it-emoji-3.1.0/package/dist/markdown-it-emoji.min.js" "$OUT/"
cp "$X/katex-0.19.1/package/dist/katex.min.js" "$X/katex-0.19.1/package/dist/katex.min.css" "$OUT/katex/"
cp "$X/katex-0.19.1/package/dist/fonts/"*.woff2 "$OUT/katex/fonts/"
H="$X/highlightjs-cdn-assets-11.12.0/package"
cp "$H/highlight.min.js" "$OUT/hljs/"
# One file for all extra languages: fewer files for each window to load.
for l in "${HLJS_EXTRA[@]}"; do cat "$H/languages/$l.min.js"; echo; done > "$OUT/hljs/languages.min.js"
cp "$H/styles/github.min.css" "$H/styles/github-dark.min.css" "$OUT/hljs/styles/"
cp "$X/mermaid-12.3.0/package/dist/mermaid.min.js" "$OUT/"

# Record exactly what was fetched, and collect every licence for the notices file.
python3 -I - "$DL/pack.json" "$X" "$OUT/VERSIONS.txt" THIRD-PARTY-NOTICES.md <<'PY'
import json, os, sys, glob
pack, xdir, versions, notices = sys.argv[1:5]
entries = json.load(open(pack))
with open(versions, 'w') as v:
    v.write("Fetched by Scripts/fetch-vendor.sh from the npm registry (npm verified each sha512).\n\n")
    for e in entries:
        v.write(f"{e['id']}\n    {e['integrity']}\n")
with open(notices, 'w') as n:
    n.write("# Third-party notices\n\n2fold includes these open-source libraries, unchanged, in its "
            "`Web/vendor` folder. Their licences require the notices below to travel with them.\n\n")
    for e in entries:
        d = os.path.join(xdir, os.path.basename(e['filename'])[:-4], 'package')
        meta = json.load(open(os.path.join(d, 'package.json')))
        lic = [f for f in os.listdir(d) if f.lower().startswith('licen')]
        text = open(os.path.join(d, lic[0]), encoding='utf-8', errors='replace').read().strip() if lic else '(no licence file in package)'
        n.write(f"## {e['name']} {e['version']} ({meta.get('license', '?')})\n\n```\n{text}\n```\n\n")
print("wrote", versions, "and", notices)
PY
du -sh "$OUT" | awk '{print "Web/vendor is now " $1}'
