#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app_path="${EASYTIER_APP_PATH:-$workspace_dir/dist/EasyTier.app}"
label="cn.easytier.EasyTierMac.Helper"
plist_path="/Library/LaunchDaemons/$label.plist"
helper_path="/Library/PrivilegedHelperTools/EasyTierPrivilegedHelper"
ffi_path="/Library/PrivilegedHelperTools/libeasytier_ffi.dylib"

if ! /usr/bin/plutil -extract inetdCompatibility.Wait raw "$plist_path" >/dev/null 2>&1; then
  temporary_plist="$(/usr/bin/mktemp /tmp/easytiermac-helper-plist.XXXXXX)"
  /bin/cp "$plist_path" "$temporary_plist"
  /usr/bin/plutil -insert inetdCompatibility -xml '<dict><key>Wait</key><true/></dict>' "$temporary_plist"
  /usr/bin/install -m 644 "$temporary_plist" "$plist_path"
  /bin/rm -f "$temporary_plist"
fi

/bin/launchctl bootout "system/$label" 2>/dev/null || true
/usr/bin/install -m 755 "$app_path/Contents/Library/PrivilegedHelperTools/EasyTierPrivilegedHelper" "$helper_path"
/usr/bin/install -m 755 "$app_path/Contents/Library/PrivilegedHelperTools/libeasytier_ffi.dylib" "$ffi_path"
/usr/sbin/chown root:wheel "$helper_path" "$ffi_path" "$plist_path"
/bin/launchctl bootstrap system "$plist_path"
