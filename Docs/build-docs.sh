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

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT="${1:-${ROOT}/.docs}"
BASE_PATH="${2:-SF2Lib}"
SYMBOLS="${ROOT}/.docs-symbols"
CATALOG="${ROOT}/Docs/SF2Lib.docc"

# The headers include DSPHeaders, so make sure the package dependencies have been checked out.
DSPHEADERS="${ROOT}/.build/checkouts/DSPHeaders/Sources/DSPHeaders/include"
if [[ ! -d "${DSPHEADERS}" ]]; then
  (cd "${ROOT}" && swift package resolve)
fi

TARGETS=(SF2Util SF2File SF2Lib Engine)
INCLUDES=(-I"${DSPHEADERS}")
HEADERS=()
for TARGET in "${TARGETS[@]}"; do
  INCLUDES+=(-I"${ROOT}/Sources/${TARGET}/include")
  while IFS= read -r HEADER; do
    HEADERS+=("${HEADER}")
  done < <(find "${ROOT}/Sources/${TARGET}/include" -name '*.hpp' -not -path '*/.~/*' | sort)
done

rm -rf "${SYMBOLS}" "${OUTPUT}"
mkdir -p "${SYMBOLS}"

echo "-- extracting symbols from ${#HEADERS[@]} headers"
xcrun clang -extract-api \
  -x objective-c++-header \
  -std=c++2b \
  -isysroot "$(xcrun --show-sdk-path --sdk macosx)" \
  --product-name=SF2Lib \
  -DUSE_ACCELERATE=1 \
  -DCHECKED_VECTOR_INDEXING=0 \
  -DPLAY_AUDIO=0 \
  "${INCLUDES[@]}" \
  "${HEADERS[@]}" \
  -o "${SYMBOLS}/SF2Lib.symbols.json"

echo "-- generating documentation in ${OUTPUT}"
xcrun docc convert "${CATALOG}" \
  --additional-symbol-graph-dir "${SYMBOLS}" \
  --fallback-display-name SF2Lib \
  --fallback-bundle-identifier com.braysoft.SF2Lib \
  --transform-for-static-hosting \
  --hosting-base-path "${BASE_PATH}" \
  --output-path "${OUTPUT}"

# GitHub Pages serves the repository root, so send visitors straight to the module page.
cat > "${OUTPUT}/index.html" <<EOF
<!DOCTYPE html>
<html>
  <head><meta http-equiv="refresh" content="0; url=/${BASE_PATH}/documentation/sf2lib/"></head>
  <body><a href="/${BASE_PATH}/documentation/sf2lib/">SF2Lib documentation</a></body>
</html>
EOF

echo "-- done"
