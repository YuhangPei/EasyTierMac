#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output_binary="${EASYTIER_SELF_TEST_BINARY:-/tmp/easytier-core-self-test}"

swiftc \
  -D EASYTIER_SELF_TEST \
  -module-cache-path "${SWIFT_MODULECACHE_PATH:-/tmp/easytier-swift-clang-cache}" \
  "$workspace_dir/EasyTierMac/Sources/EasyTierMac/Models.swift" \
  "$workspace_dir/EasyTierMac/Sources/EasyTierMac/CoreClient.swift" \
  "$workspace_dir/EasyTierMac/Sources/EasyTierMac/PrivilegedHelperClient.swift" \
  "$workspace_dir/EasyTierMac/Sources/EasyTierMac/PrivilegedHelperInstallationService.swift" \
  "$workspace_dir/scripts/CoreSelfTest.swift" \
  -o "$output_binary"

"$output_binary"
