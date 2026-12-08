#!/bin/zsh
# End-to-end check in a fresh Apple Silicon CI desktop. Refuse a personal machine.
set -euo pipefail
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted && "$(uname -m)" == arm64 && "$(uname -s)" == Darwin ]] || exit 2
root="${0:A:h:h:h}"
stage="$(mktemp -d "${RUNNER_TEMP:?}/dia-e2e.XXXXXXXX")"
export DIA_APP_PATH="$stage/Dia.app" DIA_ZH_STATE_DIR="$stage/state" DIA_ZH_ACCEPTANCE_COPY=1
version="$1"
build="$2"
[[ "$version" =~ '^[0-9]+(\.[0-9]+){1,3}$' && "$build" =~ '^[0-9]+$' ]] || exit 2
server_pid=""
cleanup() {
  if [[ -n "$server_pid" ]]; then kill "$server_pid" 2>/dev/null || true; fi
  rm -rf -- "$stage"
}
trap cleanup EXIT
curl -fsSL --retry 3 --max-time 480 --output "$stage/Dia.zip" "https://releases.diabrowser.com/release/Dia-${version}-${build}.zip"
python3 "$root/scripts/dia-build.py" inspect "$stage/Dia.zip" "$version" "$build"
ditto -x -k "$stage/Dia.zip" "$stage"
rm "$stage/Dia.zip"
"$root/dia-zh.command" audit
"$root/scripts/build-menu.zsh" "$root/lib/DiaZhMenu.dylib"
xcrun swiftc "$root/tests/compat/inspect-ui.swift" -o "$stage/inspect-ui"
python3 "$root/tests/compat/serve-page.py" "$stage/url" &
server_pid=$!
for i in {1..100}; do [[ -s "$stage/url" ]] && break; sleep 0.1; done
url="$(<"$stage/url")"
open -n -a "$DIA_APP_PATH" "$url"
original_ok=0
if "$stage/inspect-ui" "$DIA_APP_PATH" original; then original_ok=1; fi
"$stage/inspect-ui" "$DIA_APP_PATH" quit
# Separate sign-in prerequisites from language support on the untouched release.
if ! zsh "$root/tests/compat/native-language.zsh" "$DIA_APP_PATH" "$stage/inspect-ui" "$url" menu; then
  print '::notice::Official app did not show the expected Chinese menus from its language preference alone.'
fi
python3 "$root/tests/compat/check-install.py" "$root/dia-zh.command" "$stage/inspect-ui" "$DIA_APP_PATH" "$url"
"$root/dia-zh.command" audit
"$stage/inspect-ui" "$DIA_APP_PATH" quit
"$root/dia-zh.command" restore
"$root/dia-zh.command" audit
codesign -v --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = "S6N382Y83G"' "$DIA_APP_PATH"
unset DIA_NATIVE_LANGUAGE_PASSED
if zsh "$root/tests/compat/native-language.zsh" "$DIA_APP_PATH" "$stage/inspect-ui" "$url"; then
  export DIA_NATIVE_LANGUAGE_PASSED=1
else
  print 'Official per-app language preference did not pass the UI checks; silent activation stays unavailable.'
fi
[[ "$original_ok" == 1 ]] || { print -u2 "Official control could not display the test page"; exit 1; }
python3 "$root/scripts/compatibility.py" record --app "$DIA_APP_PATH"
[[ "${DIA_NATIVE_LANGUAGE_PASSED:-0}" == 1 ]] || print '::notice::Only interactive core mode is eligible for this combination.'
if [[ "${GITHUB_REF_TYPE:-}" == tag && "${DIA_NATIVE_LANGUAGE_PASSED:-0}" != 1 ]]; then
  print -u2 'Release blocked: automatic post-update localization has not been observed on this macOS.'
  exit 1
fi
