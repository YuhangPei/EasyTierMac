#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
upstream_dir="$workspace_dir/EasyTier"
upstream_url="https://github.com/EasyTier/Easytier.git"

if [[ ! -d "$upstream_dir/.git" ]]; then
  git clone "$upstream_url" "$upstream_dir"
else
  git -C "$upstream_dir" fetch --prune origin main
fi

echo "EasyTier upstream:"
git -C "$upstream_dir" remote get-url origin
git -C "$upstream_dir" log -1 --format='commit %H%ndate   %ad%nsubject %s' --date=iso
echo
echo "本地当前分支不会被脚本切换或重置；请根据上游变更更新 Rust bridge 和协议映射。"
