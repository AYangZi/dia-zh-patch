#!/bin/zsh
# Probe the unmodified official app on a disposable desktop. An English menu is a failed capability.
set -euo pipefail
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] || exit 2
root="${0:A:h:h:h}"
app="$1"
inspector="$2"
page="$3"
mode="${4:-check}"
[[ "$mode" == check || "$mode" == menu ]] || exit 2
pref=(/usr/bin/osascript -l JavaScript "$root/scripts/language-preference.jxa")
previous="$("${pref[@]}" read)"
cleanup() {
  "$inspector" "$app" quit >/dev/null 2>&1 || true
  "${pref[@]}" write "$previous"
}
trap cleanup EXIT
"${pref[@]}" write '["zh-Hans"]'
[[ "$("${pref[@]}" read)" == '["zh-Hans"]' ]]
open -n -a "$app" "$page"
for i in {1..50}; do
  pgrep -x "Dia" >/dev/null && break
  sleep 0.2
done
"$inspector" "$app" "$mode"
