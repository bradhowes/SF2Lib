#!/bin/bash
#
# Generate DocC documentation for the C++ API of SF2Lib.
#
# Xcode's `docbuild` (and the swift-docc-plugin) skip C++ package targets, so this script drives the two steps by hand:
#
#   1. `clang -extract-api` reads the public headers of every library target and writes a single symbol graph.
#   2. `docc convert` combines that symbol graph with the `Docs/SF2Lib.docc` catalog to produce a static website.
#
# Usage: Docs/build-docs.sh [output-dir] [hosting-base-path]
#
#   output-dir         where to write the static site (default: .docs)
#   hosting-base-path  URL path the site is served under (default: SF2Lib, for https://bradhowes.github.io/SF2Lib/)
#
# Preview locally with `xcrun docc preview Docs/SF2Lib.docc --additional-symbol-graph-dir .docs-symbols` after a run,
# or serve the output directory with any static web server.

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:-${root}/.docs}"
base_path="${2:-SF2Lib}"
symbols="${root}/.docs-symbols"
catalog="${root}/Docs/SF2Lib.docc"

# The headers include DSPHeaders, so make sure the package dependencies have been checked out.
dspheaders="${root}/.build/checkouts/DSPHeaders/Sources/DSPHeaders/include"
if [[ ! -d "${dspheaders}" ]]; then
  (cd "${root}" && swift package resolve)
fi

targets=(SF2Util SF2File SF2Lib Engine)
includes=(-I"${dspheaders}")
headers=()
for target in "${targets[@]}"; do
  includes+=(-I"${root}/Sources/${target}/include")
  while IFS= read -r header; do
    headers+=("${header}")
  done < <(find "${root}/Sources/${target}/include" -name '*.hpp' -not -path '*/.~/*' | sort)
done

rm -rf "${symbols}" "${output}"
mkdir -p "${symbols}"

echo "-- extracting symbols from ${#headers[@]} headers"
xcrun clang -extract-api \
  -x objective-c++-header \
  -std=c++2b \
  -isysroot "$(xcrun --show-sdk-path --sdk macosx)" \
  --product-name=SF2Lib \
  -DUSE_ACCELERATE=1 \
  -DCHECKED_VECTOR_INDEXING=0 \
  -DPLAY_AUDIO=0 \
  "${includes[@]}" \
  "${headers[@]}" \
  -o "${symbols}/SF2Lib.symbols.json"

echo "-- generating documentation in ${output}"
xcrun docc convert "${catalog}" \
  --additional-symbol-graph-dir "${symbols}" \
  --fallback-display-name SF2Lib \
  --fallback-bundle-identifier com.braysoft.SF2Lib \
  --transform-for-static-hosting \
  --hosting-base-path "${base_path}" \
  --output-path "${output}"

# GitHub Pages serves the repository root, so send visitors straight to the module page.
cat >"${output}/index.html" <<EOF
<!DOCTYPE html>
<html>
  <head><meta http-equiv="refresh" content="0; url=/${base_path}/documentation/sf2lib/"></head>
  <body><a href="/${base_path}/documentation/sf2lib/">SF2Lib documentation</a></body>
</html>
EOF

echo "-- done"
