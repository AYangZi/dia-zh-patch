#!/bin/zsh
# End-to-end check in a fresh Apple Silicon CI desktop. Refuse a personal machine.
set -euo pipefail
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted && "$(uname -m)" == arm64 && "$(uname -s)" == Darwin ]] || exit 2
root="${0:A:h:h:h}"
stage="$(mktemp -d "${RUNNER_TEMP:?}/dia-e2e.XXXXXXXX")"
export DIA_APP_PATH="$stage/Dia.app" DIA_ZH_STATE_DIR="$stage/state"
version="$1"
build="$2"
[[ "$version" =~ '^[0-9]+(\.[0-9]+){1,3}$' && "$build" =~ '^[0-9]+$' ]] || exit 2
cleanup() { rm -rf -- "$stage"; }
trap cleanup EXIT
curl -fsSL --retry 3 --max-time 480 --output "$stage/Dia.zip" "https://releases.diabrowser.com/release/Dia-${version}-${build}.zip"
python3 "$root/scripts/dia-build.py" inspect "$stage/Dia.zip" "$version" "$build"
ditto -x -k "$stage/Dia.zip" "$stage"
rm "$stage/Dia.zip"
"$root/dia-zh.command" audit
"$root/scripts/build-menu.zsh" "$root/lib/DiaZhMenu.dylib"
xcrun swiftc "$root/tests/compat/inspect-ui.swift" -o "$stage/inspect-ui"
python3 "$root/tests/compat/check-install.py" "$root/dia-zh.command" "$stage/inspect-ui" "$DIA_APP_PATH"
"$root/dia-zh.command" audit
"$stage/inspect-ui" "$DIA_APP_PATH" quit
"$root/dia-zh.command" restore
"$root/dia-zh.command" audit
codesign -v --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = "S6N382Y83G"' "$DIA_APP_PATH"
python3 "$root/scripts/compatibility.py" record --app "$DIA_APP_PATH"
