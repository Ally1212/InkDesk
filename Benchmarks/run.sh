#!/bin/bash
set -euo pipefail
if [[ $# != 3 ]]; then
  echo "Usage: bash Benchmarks/run.sh SOURCE_CHECKOUT RELEASE_APP OUTPUT_PREFIX" >&2
  exit 2
fi

checkout=$1
app=$2
output=$3
benchmark="$(cd "$(dirname "$0")" && pwd)/Performance.swift"
sources=(Agents ChatReply InspirationTimeline Library MarkdownArchive MarkdownCleanup MarkdownFile MarkdownLibraryIndex WysiwygEditor)
swift_files=()
for source in "${sources[@]}"; do
  swift_files+=("$checkout/Sources/$source.swift")
done

mkdir -p "$(dirname "$output")"
palette="$output.palette.swift"
awk 'BEGIN { print "import SwiftUI" } /^extension Color \{/ { found=1 } found' \
  "$checkout/Sources/InkDeskApp.swift" > "$palette"
xcrun swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos14.0" \
  "${swift_files[@]}" "$palette" "$benchmark" -o "$output.bin"
"$output.bin" > "$output.library.tsv"
"$output.bin" "$app/Contents/Resources/EditorAssets/editor.html" > "$output.editor.tsv"
