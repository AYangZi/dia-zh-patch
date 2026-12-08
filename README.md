# Dia 简体中文补丁

[English](README.en.md) · [更新记录](CHANGELOG.md) · [安全说明](SECURITY.md)

面向 macOS Apple Silicon 的非官方 Dia 浏览器简体中文补丁。它会先验证官方
应用和资源、创建完整备份，再汉化 Chromium 界面、原生界面和菜单；对已验证的
Build 额外执行严格限定的 WebUI 替换。

GitHub 当前公开下载版为 `v0.1.0-rc.2`。完整模式仅验证过 Dia `1.41.1`
（Build `84131`）；核心模式另已实测 Dia `1.44.1`（Build `85212`）。系统要求
macOS 14 或更高版本。

当前源码另包含 Dia `1.58.2 (91529)` 的核心模式启动修复与原生界面词条补充；
这些变更尚不在已发布的 `v0.1.0-rc.2` 安装包中。请从源码构建菜单动态库后安装。

> 本项目与 The Browser Company、Dia 或 Atlassian 没有隶属或授权关系。
> 补丁会把应用改为本机 ad-hoc 签名；请理解风险并保留补丁创建的官方备份。

## 1.60.1 与自动跟随（开发分支）

本分支的基准版本是 Dia **1.60.1（92169）**。在 macOS 15 和 26 的干净环境，官方版停在登录页，仅设置应用语言时菜单仍为英文；核心补丁也未通过可操作窗口与中文菜单验收，同 Build 官方备份已恢复。完成相应验收前，请继续使用官方 Dia。

### 不随浏览器版本重装的中文菜单（候选）

「Dia 中文菜单」是一款独立的 Mac 菜单栏工具。打开官方 Dia 后，在菜单栏点「Dia 中文」，
会重新匹配正在运行的浏览器所提供的固定命令，并显示已匹配的条目数和词表版本。
浏览器通过官方渠道升级，已匹配的中文操作无需重新安装。新版把常见改名（如
`Reload` 与 `Refresh`）作为候选别名；只有菜单分组、名称和快捷键全部匹配才采用。
同一命令匹配到多项时会隐藏，已禁用的操作会置灰。中文显示在工具自己的菜单栏入口。

在「Dia 中文」中选择「搜索命令…」（菜单打开时按 ⌘F），可按中文、英文或当前菜单显示的已知别名搜索。例如输入「关于」或 `about dia` 可以找到同一项。用 ↑ / ↓ 选择、回车执行、Esc 关闭；禁用项不能执行。无需上传输入内容。

启用「自动更新菜单词表」后（默认开启，可随时关闭），工具启动时和运行期间每六小时到
GitHub 检查词表（请求失败后一小时重试）。通过 GitHub 签名记录、格式及版本检查的较新
词表会静默生效，下次打开菜单即可使用。断网、词表损坏或版本回退时继续使用已有词表。
收到的只是固定命令的别名，不能增加命令、运行代码或改写 Dia。

工具需要一次 macOS 辅助功能授权；只在你打开中文菜单时读取固定操作，只有点击时才执行
对应的 Dia 命令。可在工具中选择随 Mac 登录启动。Dia 的设置页、侧边栏和 Chat 不在
这个菜单工具的覆盖范围内。Dia 如果删除命令或改了结构，对应项目会跳过。

供测试：在 Apple Silicon Mac 用 Xcode Command Line Tools 运行
`./scripts/build-companion.zsh`，输出为 `dist/Dia中文菜单.app`。首次使用前将它移到固定位置。
GitHub 的 Mac 验收会用同一份工具分别匹配上一稳定版和最新版，测试用中文命令打开
「关于 Dia」，再核对浏览器签名及工具哈希。验收同时覆盖词表改名、离线和旧版本拒绝。
每个 macOS 任务会在 GitHub Actions 摘要及 `menu-changes-macos-*` 附件列出两个版本中已知命令的匹配变化。没有成功读取的分组会注明，新增的陌生命令不会被猜测或记录。对比来自未登录的测试桌面；不代表实际运行了 Dia 自带更新器或验证了登录后的界面。

维护时只将已确认是同一操作的英文别名加入 `companion/menu-catalog-v1.json` 并提升
`revision`。译文仍以 `translations/zh-Hans.strings` 为准。合并到主分支后，macOS 15
和 26 上的菜单测试通过才会发布词表，独立于原生补丁的验收。需要新增命令或调整菜单
层级的情况仍需要改代码和测试。

参见[跨版本路线与参考项目](docs/COMPANION_ROADMAP.md)。

已登录 Dia 的 Apple Silicon Mac 可在仓库根目录执行 `./tests/compat/local-acceptance.command`。它校验已安装的官方 1.60.1，在临时副本中完成网页、中文菜单及回滚对照。终端会说明使用哪份登录资料，检查结果留在本机。

| 命令 | 作用 |
|---|---|
| `./dia-zh.command match` | 只读核对当前官方应用、Build、签名、macOS 主版本与本地汉化引擎 |
| `./dia-zh.command follow-on` | 为当前用户开启后台匹配，需要 Python 3 和保留在固定位置的补丁目录 |
| `./dia-zh.command follow-off` | 关闭后台任务，恢复由工具设置的单应用语言偏好；保留用户后来手动选择的语言 |

合并到主分支后，GitHub 每六小时检查官方稳定版。通过的运行记录存入独立数据分支，
客户端核对记录、官方签名、版本、macOS 和补丁引擎。原生汉化的静默模式只用于实测
单应用语言偏好确实有效的版本，且等 Dia 自然退出。1.60.1 未通过这一验证，不能静默
汉化原生界面。完整 WebUI 继续沿用逐 Build 清单。

## 下载与安装

1. 从 GitHub Releases 下载
   `dia-zh-patch-0.1.0-rc.2-macos-arm64.zip`，并核对同名 `.sha256`。
2. 解压后退出 Dia。
3. 双击 `dia-zh.command`，选择“安装补丁”。

也可以在终端执行：

```zsh
./dia-zh.command audit
./dia-zh.command apply
```

脚本提供四个稳定命令：

| 命令 | 作用 |
|---|---|
| `apply` | 备份、安装、签名并验证补丁 |
| `audit` | 只读检查签名、结构、覆盖模式和资源 |
| `status` | 显示版本、签名、状态 schema、备份与覆盖模式 |
| `restore` | 恢复本次安装前的官方版本 |

默认应用路径为 `/Applications/Dia.app`。测试副本可设置 `DIA_APP_PATH`，备份和
状态默认位于 `~/Library/Application Support/DiaZhPatch/`。

## 自动兼容模式

补丁自动选择以下覆盖级别，并在 `audit` 与 `status` 中明确显示：

- `full`：已验证的 `1.41.1 (84131)`，启用 Chromium、统一词表、菜单动态库和
  WebUI 精确替换。
- `core`：只启用 Chromium、统一词表和菜单汉化，不套用旧 WebUI 规则。结构符合
  只说明可以继续验收；本分支会在正式安装前查对应运行记录，记录缺失时拒绝改写。
- `incompatible`：Bundle ID、官方签名身份、关键资源或架构不兼容，写入前拒绝。

已知 Build 也可以主动使用核心模式：

```zsh
DIA_ZH_MODE=core ./dia-zh.command apply
```

项目刻意不提供“强制对未知 Build 执行完整替换”的选项。

## 覆盖与边界

补丁包含四层：

1. 使用 Dia 自带的 `zh_CN.lproj/locale.pak` 汉化 Chromium 界面。
2. 向主程序及 Dia 资源 Bundle 注入统一的 `zh-Hans.strings`。
3. 通过源码构建的 arm64 动态库汉化 macOS 静态和动态菜单。
4. 仅对清单已验证的 Build 执行文件级 WebUI 精确替换。

当前统一词表有 515 个键，其中菜单白名单 195 个。菜单翻译器会保护书签、历史、
窗口名和网页标题等用户内容；普通网页、AI 实时回答、第三方扩展、prompt、agent
spec 和服务端临时文案不在范围内。

新增词条包括输入栏的 `Go`、`Add tabs or files`、附件选择器、标签组、语音输入
及部分设置文案，以及标签组的添加图标、解散、复制链接、移至书签栏和动态聊天菜单。
Dia 1.58.2 中已保存的默认分组名 `Imported Tabs` 也会在分组标题和对应聊天菜单中
显示为“已导入的标签页”。此处理只针对原生分组标题控件中完全匹配的默认名称，
不改写持久化名称、重命名输入框、其他自定义名称或网页标题。若用户自行将分组
命名为完全相同的 `Imported Tabs`，也会应用此显示翻译；不识别的控件结构不处理。

仓库只保存补丁源码、翻译和哈希清单。它不包含 Dia.app、官方 JS/HTML、用户数据、
备份、审计报告或官方二进制。预编译 `DiaZhMenu.dylib` 只由 GitHub Actions 放入
Release ZIP。

## 签名、Code 6 与恢复

安装后应用使用统一的 ad-hoc 签名。签名器会读取原组件权限，移除 ad-hoc 无法
保留的 Team ID、application identifier、APNs 推送和 keychain 字段，保留 Renderer/GPU
的 JIT 权限，并为相关组件加入 Library Validation 兼容设置。签名顺序为内部
Mach-O、嵌套 Bundle、Framework，最后 Dia.app，并执行严格深度验证。

Dia `1.58.2` 的 APNs 权限不能由 ad-hoc 签名授权。保留它可能导致 POSIX `162`
及 `Taskgated Invalid Signature`，即使静态签名校验通过。修复版会移除此权限，
因此无法保留依赖官方授权的 APNs 推送能力；恢复官方备份可恢复对应权限。
菜单动态库加载后还会清除补丁专用的 `DYLD_INSERT_LIBRARIES` 环境值，避免新版
Aperitif 辅助进程继承主程序的相对路径而因找不到动态库退出。

重新签名后，macOS 可能再次询问是否允许 Dia 访问它原有的钥匙串项目。若启动
一直等待，请先查看系统授权弹窗，并由使用者本人完成密码验证；不要删除钥匙串
项目或浏览器数据来绕过此提示。

若出现 “Something’s not right · Code 6”，请依次运行：

```zsh
./dia-zh.command status
./dia-zh.command audit
./dia-zh.command restore
```

不要手工混签 ArcCore 与 Helper。若 `audit` 报签名身份不一致，先恢复官方版本再
重新安装，并在 Issue 中附上已脱敏的命令输出，切勿上传用户数据或完整应用包。

安装中任一步失败都会尝试恢复官方备份。`restore` 会验证官方 Team ID 和严格
签名；如果 Dia 已升级到不同 Build，它会拒绝用旧备份覆盖。

## 官方自动更新

补丁不会关闭 Dia 的自动更新。官方更新通常会替换已修改的应用包；再次运行
`apply` 时，若当前 Build 已获安装授权，且检测到有效官方签名和新 Build，旧状态会被
标记为 `superseded`。旧备份不会覆盖其他 Build。原版 Dia 可以独立使用中文菜单工具。

## 开发与验证

本机需要 Xcode Command Line Tools 和 Node.js 18+：

```zsh
./tests/run-tests.zsh
./scripts/build-menu.zsh
```

测试覆盖词表、占位符、菜单冲突、manifest 索引、87 条 WebUI 规则、180 个文件
哈希、Zsh/JXA/plist、arm64 编译，以及嵌套签名/JIT Fixture。发布验收与已知基线
见 [QA_CHECKLIST.md](docs/QA_CHECKLIST.md) 和
[BUILD_PROVENANCE.md](docs/BUILD_PROVENANCE.md)。

## 许可证

[MIT](LICENSE)，版权署名为 `dia-zh-patch contributors`。
