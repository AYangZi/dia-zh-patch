#!/bin/zsh
# Interactive validation in an already signed-in macOS account. Nothing is uploaded.
set -euo pipefail
[[ -t 0 && "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || {
  print -u2 '请在 Apple Silicon Mac 的终端中运行。'; exit 2
}
root="${0:A:h:h:h}"
official=/Applications/Dia.app
pb=/usr/libexec/PlistBuddy
requirement='anchor apple generic and identifier "company.thebrowser.dia" and certificate leaf[subject.OU] = "S6N382Y83G"'
verify_original() { codesign --verify --deep --strict "-R=$requirement" "$1"; }
for command in python3 node xcrun; do command -v "$command" >/dev/null || { print -u2 "缺少 $command"; exit 2; }; done
if pgrep -x Dia >/dev/null; then print -u2 '请先正常退出正在使用的 Dia，再运行本测试。'; exit 2; fi
verify_original "$official"
version="$("$pb" -c 'Print :CFBundleShortVersionString' "$official/Contents/Info.plist")"
build="$("$pb" -c 'Print :CFBundleVersion' "$official/Contents/Info.plist")"
[[ "$version" =~ '^[0-9]+(\.[0-9]+){1,3}$' && "$build" =~ '^[0-9]+$' ]] ||
  { print -u2 '未读到有效的官方版本和构建号。'; exit 2; }
print '仅在临时副本中安装并恢复汉化，使用当前 macOS 账号的 Dia 登录状态。'
print '测试会打开本机测试网页；Dia 可能在当前资料留下测试标签或历史记录。需要隔离日常资料时，请使用已登录 Dia 的测试账号。'
print "本次验收当前安装的 Dia $version ($build)，不会开启后台跟随。报告只在当前终端显示。"
stage="$(mktemp -d "${TMPDIR:-/tmp}/dia-local-verification.XXXXXXXX")"
server_pid=""
keep=1
cleanup() {
  if [[ -n "$server_pid" ]]; then kill "$server_pid" 2>/dev/null || true; fi
  if (( keep )); then print -u2 "已保留临时副本和备份以便核查：$stage"
  else rm -rf -- "$stage"; fi
}
trap cleanup EXIT
export DIA_APP_PATH="$stage/Dia.app" DIA_ZH_STATE_DIR="$stage/state" DIA_ZH_ACCEPTANCE_COPY=1
unset DIA_ZH_ASSUME_SMOKE_OK DIA_ZH_SKIP_SMOKE DIA_ZH_LIBRARY_ONLY
export DIA_ZH_MODE=core
ditto "$official" "$DIA_APP_PATH"
verify_original "$DIA_APP_PATH"
# Build from the currently checked-out commit in a disposable source tree.
mkdir "$stage/patch"
git -C "$root" archive HEAD | tar -x -C "$stage/patch"
patch="$stage/patch"
"$patch/tests/run-tests.zsh"
"$patch/scripts/build-menu.zsh"
xcrun swiftc "$patch/tests/compat/inspect-ui.swift" -o "$stage/inspect-ui"
python3 "$patch/tests/compat/serve-page.py" "$stage/url" >"$stage/page.log" 2>&1 &
server_pid=$!
for i in {1..100}; do [[ -s "$stage/url" ]] && break; sleep 0.1; done
url="$(<"$stage/url")"
open -n -a "$DIA_APP_PATH" "$url"
print "先确认原版副本能打开这个地址，网页会显示 DiaLocaleSmoke921：$url"
print -n '看到测试网页后输入 yes，其他输入结束对照：'
read -r answer
"$stage/inspect-ui" "$DIA_APP_PATH" quit
[[ "$answer" == yes ]] || { keep=0; exit 1; }
print "汉化副本启动后，再打开 $url。检查「文件」「编辑」、设置、网页右键、Esc、切换标签。"
print '只有上述项目均正常才在安装器里回答 yes。若弹出系统授权或 Dia 登录，请本人按实际情况处理。'
if ! "$patch/dia-zh.command" apply; then
  "$stage/inspect-ui" "$DIA_APP_PATH" quit 2>/dev/null || true
  if ! pgrep -x Dia >/dev/null && verify_original "$DIA_APP_PATH" && verify_original "$official"; then keep=0; fi
  print -u2 'RESULT: core acceptance failed'; exit 1
fi
"$patch/dia-zh.command" audit
"$stage/inspect-ui" "$DIA_APP_PATH" quit
"$patch/dia-zh.command" restore
verify_original "$DIA_APP_PATH"
verify_original "$official"
keep=0
print "RESULT: Dia $version ($build), macOS $(sw_vers -productVersion), core UI confirmed, official restore passed."
print '此结果仅覆盖这台 Mac 的核心模式，静默升级仍需单独验收。'
