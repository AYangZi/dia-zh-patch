#!/bin/zsh
set -euo pipefail
root="${0:A:h:h:h}"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
stage="$tmp/dia-local-verification.test"
mkdir -p "$stage/Dia.app" "$tmp/official/Dia.app"
check() (
  export DIA_ZH_LIBRARY_ONLY=1 DIA_APP_PATH="$1" DIA_ZH_STATE_DIR="$2" DIA_ZH_ACCEPTANCE_COPY="$3"
  source "$root/dia-zh.command"
  # No network or fake Mac signature; this asserts whether the evidence check
  # would be invoked, independent of the application bundle.
  python3() { return 1; }
  require_runtime_evidence
)
# The installer's library uses TMPDIR to identify the isolated test staging root.
export TMPDIR="$tmp"
unset RUNNER_ENVIRONMENT RUNNER_TEMP
check "$stage/Dia.app" "$stage/state" 1
if check "$stage/Dia.app" "$stage/state" 0 >/dev/null 2>&1; then
  print -u2 'Must not silently approve an untested build'; exit 1
fi
if check "$tmp/official/Dia.app" "$tmp/official/state" 1 >/dev/null 2>&1; then
  print -u2 'A flag must not opt the real install into acceptance mode'; exit 1
fi
if check "$stage/Dia.app" "$tmp/official/state" 1 >/dev/null 2>&1; then
  print -u2 'Test state must be isolated too'; exit 1
fi
ln -s "$tmp/official/state" "$stage/state"
if check "$stage/Dia.app" "$stage/state" 1 >/dev/null 2>&1; then
  print -u2 'Test state must not be symlinked'; exit 1
fi
print 'PASS: unverified installations are stopped outside a disposable acceptance copy'
