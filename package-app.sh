#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
build_dir="${EASYTIER_SWIFT_BUILD_DIR:-/tmp/easytier-swift-build}"
output_dir="${EASYTIER_APP_OUTPUT_DIR:-$workspace_dir/dist}"
ffi_artifact="${EASYTIER_FFI_ARTIFACT:-$workspace_dir/EasyTier/target/release/libeasytier_ffi.dylib}"
swift_target="${EASYTIER_SWIFT_TARGET:-arm64-apple-macosx14.0}"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/easytier-swift-clang-cache}"
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-$CLANG_MODULE_CACHE_PATH}"

mkdir -p "$build_dir" "$output_dir"
if swift build --package-path "$workspace_dir/EasyTierMac" --scratch-path "$build_dir"; then
  binary_dir="$(swift build --show-bin-path --package-path "$workspace_dir/EasyTierMac" --scratch-path "$build_dir")"
  app_binary="$binary_dir/EasyTierMac"
  helper_binary="$binary_dir/EasyTierPrivilegedHelper"
else
  echo "SwiftPM 构建不可用，回退到直接 swiftc 编译。" >&2
  swiftc -parse-as-library -target "$swift_target" -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
    -framework Charts "$workspace_dir/EasyTierMac/Sources/EasyTierMac"/*.swift -o "$build_dir/EasyTierMac-direct"
  swiftc -parse-as-library -target "$swift_target" -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
    -framework Foundation "$workspace_dir/EasyTierMac/Sources/EasyTierPrivilegedHelper"/*.swift \
    -o "$build_dir/EasyTierPrivilegedHelper-direct"
  app_binary="$build_dir/EasyTierMac-direct"
  helper_binary="$build_dir/EasyTierPrivilegedHelper-direct"
fi

if [[ "${EASYTIER_BUILD_FFI:-0}" == "1" ]]; then
  "$workspace_dir/scripts/build-easytier-ffi.sh"
fi

app_path="$output_dir/EasyTier.app"
rm -rf "$app_path"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources" "$app_path/Contents/Frameworks" \
  "$app_path/Contents/Library/PrivilegedHelperTools" "$app_path/Contents/Resources/Legal"
cp "$app_binary" "$app_path/Contents/MacOS/EasyTierMac"
cp "$helper_binary" "$app_path/Contents/Library/PrivilegedHelperTools/EasyTierPrivilegedHelper"
cp "$workspace_dir/EasyTierMac/Resources/Info.plist" "$app_path/Contents/Info.plist"
cp "$workspace_dir/EasyTierMac/Resources/Branding/easytier-icon.png" "$app_path/Contents/Resources/easytier-icon.png"
cp "$workspace_dir/LICENSE" "$app_path/Contents/Resources/Legal/LICENSE"
cp "$workspace_dir/NOTICE" "$app_path/Contents/Resources/Legal/NOTICE"
cp "$workspace_dir/THIRD_PARTY_NOTICES.md" "$app_path/Contents/Resources/Legal/THIRD_PARTY_NOTICES.md"
cp "$workspace_dir/licenses/EasyTier-LGPL-3.0.txt" "$app_path/Contents/Resources/Legal/EasyTier-LGPL-3.0.txt"
cp "$workspace_dir/UPSTREAM_COMMIT" "$app_path/Contents/Resources/Legal/UPSTREAM_COMMIT"

if [[ -f "$ffi_artifact" ]]; then
  cp "$ffi_artifact" "$app_path/Contents/Library/PrivilegedHelperTools/libeasytier_ffi.dylib"
  cp "$ffi_artifact" "$app_path/Contents/Frameworks/libeasytier_ffi.dylib"
  if command -v install_name_tool >/dev/null 2>&1; then
    install_name_tool -id "@rpath/libeasytier_ffi.dylib" \
      "$app_path/Contents/Library/PrivilegedHelperTools/libeasytier_ffi.dylib"
    install_name_tool -add_rpath "@loader_path" \
      "$app_path/Contents/Library/PrivilegedHelperTools/EasyTierPrivilegedHelper" 2>/dev/null || true
  fi
  echo "已嵌入 EasyTier FFI: $app_path/Contents/Library/PrivilegedHelperTools/libeasytier_ffi.dylib"
else
  echo "警告：未找到 EasyTier FFI，安装 helper 前请设置 EASYTIER_BUILD_FFI=1 自动构建。" >&2
fi

if [[ "${EASYTIER_SKIP_CODESIGN:-0}" != "1" ]]; then
  command -v codesign >/dev/null 2>&1 || { echo "找不到 codesign，无法生成可启动的 App。" >&2; exit 1; }
  signing_identity="${EASYTIER_CODESIGN_IDENTITY:--}"
  codesign_args=(--force --sign "$signing_identity")
  [[ "$signing_identity" == "-" ]] && codesign_args+=(--timestamp=none)

  helper_ffi="$app_path/Contents/Library/PrivilegedHelperTools/libeasytier_ffi.dylib"
  [[ -f "$helper_ffi" ]] && codesign "${codesign_args[@]}" "$helper_ffi"
  app_ffi="$app_path/Contents/Frameworks/libeasytier_ffi.dylib"
  [[ -f "$app_ffi" ]] && codesign "${codesign_args[@]}" "$app_ffi"
  codesign "${codesign_args[@]}" "$app_path/Contents/Library/PrivilegedHelperTools/EasyTierPrivilegedHelper"
  codesign "${codesign_args[@]}" "$app_path/Contents/MacOS/EasyTierMac"
  codesign "${codesign_args[@]}" "$app_path"
  codesign --verify --deep --strict --verbose=2 "$app_path"
  echo "代码签名校验通过: $signing_identity"
fi

echo "已生成: $app_path"
