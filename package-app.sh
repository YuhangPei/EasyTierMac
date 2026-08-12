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

# SwiftPM 产物通常带有 ad hoc signature。install_name_tool 修改 Mach-O
# load commands 后会使原签名失效；macOS 26 会在 dyld 启动阶段直接以
# Namespace CODESIGNING / Invalid Page 终止进程。因此必须在所有修改完成
# 后重新签名整个 app bundle，并在打包阶段立即校验。
if [[ "${EASYTIER_SKIP_CODESIGN:-0}" != "1" ]]; then
  if ! command -v codesign >/dev/null 2>&1; then
    echo "找不到 codesign，无法生成可启动的 App。" >&2
    exit 1
  fi

  signing_identity="${EASYTIER_CODESIGN_IDENTITY:--}"
  codesign_args=(--force --sign "$signing_identity")
  if [[ "$signing_identity" == "-" ]]; then
    codesign_args+=(--timestamp=none)
  fi

  if [[ -f "$app_path/Contents/Frameworks/libeasytier_ffi.dylib" ]]; then
    codesign "${codesign_args[@]}" "$app_path/Contents/Frameworks/libeasytier_ffi.dylib"
  fi
  codesign "${codesign_args[@]}" "$app_path/Contents/MacOS/EasyTierMac"
  codesign "${codesign_args[@]}" "$app_path"
  codesign --verify --deep --strict --verbose=2 "$app_path"
  echo "代码签名校验通过: $signing_identity"
fi

echo "已生成: $app_path"
