# Dia 中文工具的跨版本路线

目标：在 Apple Silicon Mac 上让用户装一次中文工具，让 Dia 继续走官方更新；大多数改名通过词表处理，只有可操作的功能才出现在中文入口。设置页、侧边栏和聊天的原生汉化单独验证。

| 参考 | 公开方案 | 采用的思路 |
| --- | --- | --- |
| [Dia 汉化助手](https://github.com/yyxwz/dia-zh-helper) | 基于本仓库的补丁，检测更新，区分资源校验和启动验证，保留同 Build 恢复。遇到不兼容会停装。 | 报告应区分「发现版本」「覆盖检查通过」和「实际操作通过」。原生验收失败时保留官方版。 |
| [DiaTweaks](https://github.com/JaceThings/DiaTweaks) | 版本更新后重新应用改动。它的说明同时指出原版更新器会停用，且签名变化会影响部分系统集成。 | 学习分版本验证和独立更新，不接管官方浏览器更新。 |
| [Dia 1.49.1 汉化](https://github.com/zwjtano/dia-zh-patch/releases/tag/v0.7.0-beta.1)、[Raycast 汉化](https://github.com/zwjtano/raycast-macos-zh-CN/releases/tag/v2.11.1.0) | 指定版本，校验资源，分别声明实验范围或实测项目，并提供恢复。 | 原生界面按实际测试过的 Build 标记，不把资源匹配或启动成功当作全界面汉化。 |
| [Paletro](https://appmakes.io/paletro) | 通过 macOS 辅助功能读取当前 App 菜单，用搜索和原生快捷键快速执行。 | 把现有中文菜单做成可以键盘打开、按中英文查找的中文命令面板。 |
| [VS Code](https://code.visualstudio.com/docs/configure/locales)、[Firefox](https://addons.mozilla.org/firefox/addon/chinese-simplified-zh-cn-la/versions/)、[Minecraft 社区汉化更新器](https://github.com/ChouChiu/I18nAutoUpdateMod) | 语言包独立于程序；可声明兼容范围、后台下载，失败时保留旧资源。前提是有宿主的语言包或模组入口。 | 已知命令的词表独立分发、校验和缓存；界面结构变化用独立的新版工具处理。 |

1. **第一阶段：中文菜单稳定。** 对正在运行的官方 Dia 精确匹配固定命令，保留原始英文名称和相应快捷键作为后续搜索的依据。词表静默更新，匹配不唯一或命令不再可用时隐藏或置灰。验收上一和当前稳定版，以及离线、无权限、拒绝降级。
2. **第二阶段：用得顺手。** 优先做中英双语搜索、常用命令和快捷键。GitHub 在上游发布新版后自动汇总固定菜单的覆盖变化；仅上报受控测试环境中的稳定命令及结果，不收集个人浏览器菜单内容。Codex 可以为新增或改名的命令出建议，需确认行为和测试通过后才发布。
3. **第三阶段：设置与 Chat 分开做。** 优先补中文功能指引。若未来 Dia 提供官方本地化入口，优先对接。涉及原生界面改动的覆盖必须经已登录的隔离副本验证；验收范围包括设置、标签页、聊天、正常退出与恢复。测试没有完成时保留对应范围的英文或官方原版。

发布记录应按实际观察分别列出「工具版本、词表版本、Dia 版本和 Build、验证过的操作」。不承诺未见过的版本或尚未验证的原生界面。
