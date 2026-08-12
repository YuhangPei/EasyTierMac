#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
manifest="$workspace_dir/EasyTier/easytier-contrib/easytier-ffi/Cargo.toml"

if [[ ! -f "$manifest" ]]; then
  echo "找不到上游 easytier-ffi: $manifest" >&2
  exit 1
fi

echo "构建当前 EasyTier 上游 FFI（系统 helper 模式）..."
if [[ -z "${PROTOC:-}" ]]; then
  if command -v protoc >/dev/null 2>&1; then
    export PROTOC="$(command -v protoc)"
  elif command -v brew >/dev/null 2>&1 && [[ -x "$(brew --prefix protobuf 2>/dev/null)/bin/protoc" ]]; then
    export PROTOC="$(brew --prefix protobuf)/bin/protoc"
  fi
fi

if [[ -z "${PROTOC:-}" || ! -x "$PROTOC" ]]; then
  cat >&2 <<'EOF'
找不到 protoc。EasyTier FFI 需要 protobuf 编译器生成 RPC 代码。
请安装 protobuf（例如：brew install protobuf），或设置 PROTOC=/path/to/protoc 后重试。
EOF
  exit 1
fi

if command -v cargo >/dev/null 2>&1; then
  cargo_command=(cargo)
elif command -v rustup >/dev/null 2>&1; then
  cargo_command=(rustup run stable cargo)
  rust_toolchain_bin="$(dirname "$(rustup which rustc)")"
  export PATH="$rust_toolchain_bin:$PATH"
else
  echo "找不到 Rust cargo，请先安装 Rust 工具链。" >&2
  exit 1
fi

ffi_features="${EASYTIER_FFI_FEATURES:-}"
if [[ ",${ffi_features}," == *,macos-ne,* ]]; then
  echo "桌面 macOS 构建不能启用 macos-ne：该 feature 需要额外的 Network Extension 承载 TUN。" >&2
  exit 1
fi
cargo_args=(build --manifest-path "$manifest" --release)
if [[ -n "$ffi_features" ]]; then
  cargo_args+=(--features "$ffi_features")
fi
"${cargo_command[@]}" "${cargo_args[@]}"

artifact_dir="$workspace_dir/EasyTier/target/release"
echo "构建产物目录: $artifact_dir"
find "$artifact_dir" -maxdepth 1 -type f \( -name 'libeasytier_ffi.*' -o -name 'easytier_ffi.*' \) -print 2>/dev/null || true
