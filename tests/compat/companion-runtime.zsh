#!/bin/zsh
set -euo pipefail
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted && "$(uname -m)" == arm64 && "$(uname -s)" == Darwin ]] || exit 2
root="${0:A:h:h:h}"
version="$1"
build="$2"
[[ "$version" =~ '^[0-9]+(\.[0-9]+){1,3}$' && "$build" =~ '^[0-9]+$' ]] || exit 2
stage="$(mktemp -d "${RUNNER_TEMP:?}/dia-companion-smoke.XXXXXXXX")"
app="$stage/Dia.app"
companion="$stage/Dia中文菜单.app"
quit_app() {
  if [[ -x "$stage/inspect" && -d "$app" ]]; then "$stage/inspect" "$app" quit >/dev/null 2>&1 || true; fi
}
cleanup() { quit_app; rm -rf -- "$stage"; }
trap cleanup EXIT
curl --disable --fail --silent --show-error --retry 3 --max-time 480 \
  --output "$stage/Dia.zip" "https://releases.diabrowser.com/release/Dia-${version}-${build}.zip"
python3 "$root/scripts/dia-build.py" inspect "$stage/Dia.zip" "$version" "$build" --identity-only
ditto -x -k "$stage/Dia.zip" "$stage"
requirement='anchor apple generic and identifier "company.thebrowser.dia" and certificate leaf[subject.OU] = "S6N382Y83G"'
codesign --verify --strict --deep "-R=$requirement" "$app"
/bin/zsh "$root/scripts/build-companion.zsh" "$companion"
xcrun swiftc "$root/tests/compat/inspect-ui.swift" -o "$stage/inspect"
xcrun swiftc "$root/companion/MenuRules.swift" "$root/companion/DiaMenus.swift" \
  "$root/tests/compat/probe-companion.swift" -o "$stage/probe"
open -n -a "$app"
"$stage/probe" "$companion"
quit_app
codesign --verify --strict --deep "-R=$requirement" "$app"
