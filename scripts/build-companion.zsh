#!/bin/zsh
# Build only the separate menu-bar app; never read or change Dia.app.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || {
  print -u2 'Dia 中文菜单需要 Apple Silicon Mac。'; exit 2
}
root="${0:A:h:h}"
out="${1:-$root/dist/Dia中文菜单.app}"
[[ "${out:t}" == Dia中文菜单.app && ! -e "$out" && ! -L "$out" ]] || {
  print -u2 '请提供尚不存在的 Dia中文菜单.app 输出位置。'; exit 2
}
stage="$(mktemp -d "${TMPDIR:-/tmp}/dia-companion.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
app="$stage/Dia中文菜单.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$root/companion/Info.plist" "$app/Contents/Info.plist"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/plutil -convert binary1 -o "$app/Contents/Resources/zh-Hans.strings" "$root/translations/zh-Hans.strings"
cp "$root/translations/menu-keys.txt" "$app/Contents/Resources/menu-keys.txt"
cp "$root/companion/menu-catalog-v1.json" "$app/Contents/Resources/menu-catalog-v1.json"
/usr/bin/xcrun swiftc -O -target arm64-apple-macos14.0 \
  "$root/companion/MenuRules.swift" "$root/companion/DiaMenus.swift" \
  "$root/companion/CatalogUpdate.swift" "$root/companion/CommandPalette.swift" "$root/companion/App.swift" \
  -o "$app/Contents/MacOS/DiaZhCompanion"
/usr/bin/codesign --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"
mkdir -p "${out:h}"
# mktemp keeps generated output separate until compilation and signature checks pass.
/bin/mv -n "$app" "$out"
[[ ! -e "$app" ]] || { print -u2 '输出位置已被其他进程占用。'; exit 2; }
print -r -- "已构建：$out"
