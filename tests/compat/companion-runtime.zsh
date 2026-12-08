#!/bin/zsh
set -euo pipefail
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted && "$(uname -m)" == arm64 && "$(uname -s)" == Darwin ]] || exit 2
root="${0:A:h:h:h}"
version="$1"
build="$2"
previous_version="${3:-}"
previous_build="${4:-}"
stage="$(mktemp -d "${RUNNER_TEMP:?}/dia-companion-smoke.XXXXXXXX")"
app="$stage/Dia.app"
companion="$stage/Dia中文菜单.app"
quit_app() {
  if [[ -x "$stage/inspect" && -d "$app" ]]; then "$stage/inspect" "$app" quit >/dev/null 2>&1 || true; fi
}
cleanup() { quit_app; rm -rf -- "$stage"; }
trap cleanup EXIT
requirement='anchor apple generic and identifier "company.thebrowser.dia" and certificate leaf[subject.OU] = "S6N382Y83G"'
test_version() {
  local v="$1" b="$2" role="$3"
  [[ "$v" =~ '^[0-9]+(\.[0-9]+){1,3}$' && "$b" =~ '^[0-9]+$' ]] || return 2
  [[ ! -e "$app" ]] || return 2
  print -r -- "Testing original Dia $v ($b) with the same companion"
  curl --disable --fail --silent --show-error --retry 3 --max-time 480 \
    --output "$stage/Dia.zip" "https://releases.diabrowser.com/release/Dia-${v}-${b}.zip"
  python3 "$root/scripts/dia-build.py" inspect "$stage/Dia.zip" "$v" "$b" --identity-only
  ditto -x -k "$stage/Dia.zip" "$stage"
  rm -- "$stage/Dia.zip"
  codesign --verify --strict --deep "-R=$requirement" "$app"
  open -n -a "$app"
  "$stage/probe" "$companion" "$app" "$v" "$b" "$stage/$role.json"
  "$stage/inspect" "$app" quit
  codesign --verify --strict --deep "-R=$requirement" "$app"
  rm -rf -- "$app"
}
/bin/zsh "$root/scripts/build-companion.zsh" "$companion"
xcrun swiftc "$root/companion/MenuRules.swift" "$root/tests/compat/companion-rules.swift" -o "$stage/companion-rules"
xcrun swiftc "$root/companion/MenuRules.swift" "$root/companion/CatalogUpdate.swift" \
  "$root/tests/compat/companion-catalog.swift" -o "$stage/companion-catalog-test"
"$stage/companion-rules" "$companion/Contents/Resources"
"$stage/companion-catalog-test" "$companion/Contents/Resources"
xcrun swiftc "$root/companion/MenuRules.swift" "$root/companion/CommandPalette.swift" \
  "$root/tests/compat/companion-palette.swift" -o "$stage/companion-palette-test"
"$stage/companion-palette-test"
xcrun swiftc "$root/tests/compat/inspect-ui.swift" -o "$stage/inspect"
xcrun swiftc "$root/companion/MenuRules.swift" "$root/companion/DiaMenus.swift" \
  "$root/companion/CommandPalette.swift" "$root/tests/compat/probe-companion.swift" -o "$stage/probe"
before="$(shasum -a 256 "$companion/Contents/MacOS/DiaZhCompanion")"
if [[ -n "$previous_version" && -n "$previous_build" ]]; then
  test_version "$previous_version" "$previous_build" previous
fi
test_version "$version" "$build" current
[[ "$(shasum -a 256 "$companion/Contents/MacOS/DiaZhCompanion")" == "$before" ]]
codesign --verify --strict "$companion"
if [[ -n "$previous_version" && -n "$previous_build" ]]; then
  print 'PASS: unchanged companion worked before and after a browser version replacement'
fi

args=("$stage/current.json")
if [[ -f "$stage/previous.json" ]]; then args+=(--previous "$stage/previous.json"); fi
python3 "$root/tests/compat/companion-report.py" "${args[@]}" > "$RUNNER_TEMP/dia-menu-changes.md"
cat "$RUNNER_TEMP/dia-menu-changes.md" >> "${GITHUB_STEP_SUMMARY:?}"
cat "$RUNNER_TEMP/dia-menu-changes.md"
