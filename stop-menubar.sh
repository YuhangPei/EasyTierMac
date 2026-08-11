#!/usr/bin/env bash
set -euo pipefail

if pgrep -x EasyTierMac >/dev/null 2>&1; then
  pkill -x EasyTierMac
  echo "EasyTier macOS 已停止"
else
  echo "EasyTier macOS 当前未运行"
fi
