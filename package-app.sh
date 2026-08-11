#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
build_dir="${EASYTIER_SWIFT_BUILD_DIR:-/tmp/easytier-swift-build}"
output_dir="${EASYTIER_APP_OUTPUT_DIR:-$workspace_dir/dist}"
ffi_artifact="${EASYTIER_FFI_ARTIFACT:-$workspace_dir/EasyTier/target/release/libeasytier_ffi.dylib}"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/easytier-swift-clang-cache}"
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-$CLANG_MODULE_CACHE_PATH}"

mkdir -p "$build_dir" "$output_dir"
swift build --package-path "$workspace_dir/EasyTierMac" --scratch-path "$build_dir"
binary_dir="$(swift build --show-bin-path --package-path "$workspace_dir/EasyTierMac" --scratch-path "$build_dir")"
app_path="$output_dir/EasyTier.app"

rm -rf "$app_path"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
cp "$binary_dir/EasyTierMac" "$app_path/Contents/MacOS/EasyTierMac"
cp "$workspace_dir/EasyTierMac/Resources/Info.plist" "$app_path/Contents/Info.plist"

if [[ "${EASYTIER_BUILD_FFI:-0}" == "1" ]]; then
  "$workspace_dir/scripts/build-easytier-ffi.sh"
fi

if [[ -f "$ffi_artifact" ]]; then
  mkdir -p "$app_path/Contents/Frameworks"
  cp "$ffi_artifact" "$app_path/Contents/Frameworks/libeasytier_ffi.dylib"
  if command -v install_name_tool >/dev/null 2>&1; then
    install_name_tool -id "@rpath/libeasytier_ffi.dylib" "$app_path/Contents/Frameworks/libeasytier_ffi.dylib"
    install_name_tool -add_rpath "@loader_path/../Frameworks" "$app_path/Contents/MacOS/EasyTierMac" 2>/dev/null || true
  fi
  echo "已嵌入 EasyTier FFI: $app_path/Contents/Frameworks/libeasytier_ffi.dylib"
else
  echo "警告：未找到 EasyTier FFI，App 将以演示核心运行。设置 EASYTIER_BUILD_FFI=1 可自动构建。" >&2
fi

echo "已生成: $app_path"
