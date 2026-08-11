#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
build_dir="${EASYTIER_SWIFT_BUILD_DIR:-/tmp/easytier-swift-build}"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/easytier-swift-clang-cache}"
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-$CLANG_MODULE_CACHE_PATH}"

mkdir -p "$build_dir"
"$workspace_dir/stop-menubar.sh" >/dev/null 2>&1 || true
swift build --package-path "$workspace_dir/EasyTierMac" --scratch-path "$build_dir"
binary="$build_dir/arm64-apple-macosx/debug/EasyTierMac"

if [[ ! -x "$binary" ]]; then
  echo "找不到构建产物: $binary" >&2
  exit 1
fi

"$binary" &
echo "EasyTier macOS 已启动，PID $!"
