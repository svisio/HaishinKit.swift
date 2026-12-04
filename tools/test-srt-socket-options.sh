#!/bin/bash
set -euo pipefail
repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/srt-options.XXXXXX")"
vendor_dir="$repo_dir/Vendor/SRT/libsrt.xcframework/macos-arm64_x86_64"
source_file="${1:-$repo_dir/SRTHaishinKit/SRTSocketOption.swift}"
xcrun swiftc -module-cache-path "$build_dir/module-cache" \
  -I "$vendor_dir/Headers" -L "$vendor_dir" -lsrt -lc++ \
  "$source_file" \
  "$repo_dir/Tests/SRTSocketOptionRegression/main.swift" \
  -o "$build_dir/srt-options"
"$build_dir/srt-options"
