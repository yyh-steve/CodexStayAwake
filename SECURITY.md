# 安全和隐私说明

[中文首页](README.md) · [English](#security-and-privacy)

本工具在当前 macOS 用户权限下运行。编译和运行源码无需提供 OpenAI API 密钥、GitHub 令牌、管理员密码或其他账号凭据。代码没有安装特权助手、登录项或监听外部请求的服务。

## 安装包与首次打开

DMG 适用于 macOS 14 及更高版本，包含 Apple 芯片和 Intel 两种架构。应用采用临时签名，未使用 Developer ID 签名，也未通过 Apple 公证。DMG 本身未签名。从互联网下载时，macOS 可能会拦截首次启动。

- 请核对仓库、发行版本和附件名称。需要校验时，将 DMG 和同名的 `.dmg.sha256` 附件放在同一文件夹。在此文件夹打开终端，输入 `shasum -a 256 -c` 和一个空格，把校验文件拖入终端后按回车。结果应为 `OK`。同一来源的校验值只能核对文件是否一致。
- 完成复制后从「应用程序」打开。若系统仅提示无法验证开发者，且你已核对并信任来源，可在「系统设置 → 隐私与安全性」中查看 macOS 针对此应用提供的「仍要打开」选项，按系统提示确认。受管理的 Mac 可能没有这一选项。
- 来源不明、校验失败，或系统提示文件损坏、包含恶意软件时，请停止安装。不要关闭系统安全保护。有疑虑时可先审阅源码，再自行编译。

## README 中的下载次数和 Star 曲线

Shields.io 根据 GitHub 公开的下载次数生成当前版本的 DMG 徽章。重复下载也会计入，源码包和校验文件不计入。Star History 根据公开的 Star 数据生成曲线。GitHub 可能缓存这些图片，其他 Markdown 阅读器可能直接请求图片。图片地址只包含公开仓库名、附件名和显示选项。应用、构建和测试均不访问这两项服务。

下载趋势图随仓库保存。维护者手动运行 `./preview.sh --downloads` 时，预览工具只读取公开的 GitHub Release 数据，保存 UTC 采样时间和累计下载次数。它不读取仓库流量或用户身份。

## 本地信息

- 默认启动智能跟随。打开任意面板时也会采样本地任务状态，包括日常模式和出行模式。关闭防休眠开关会结束跟随，完全退出应用才会停止所有采样。
- 工具只读查询本机 Codex 索引，读取对话标题、任务标识、状态、时间和会话文件路径。检索本地对话时会显示较早完成的记录。标题与任务编号末几位可能出现在面板或悬浮提示中。
- 为核实轮次状态，工具按需将会话文件尾部读入内存，先读取最多 64 KiB，必要时再读取最多 1 MiB 的尾部。原始数据可能含有聊天正文和工具输出。程序提取生命周期事件字段，不将这些片段写入守护日志或作为网络请求内容。
- 采样还包括供电、合盖状态、温度、CPU、GPU、内存、用户空闲时长、进程名称与 CPU 时间、防休眠请求等。空闲时长来自系统计数器，工具不需要录制按键或屏幕。
- 偏好存放在当前用户的应用设置中。跟随名单只保留在内存中。守护日志含时间、运行模式、任务数量、供电状态、网络状态、进程号等，按大小轮转，最多保留三份。记录页显示最近 24 小时，磁盘文件可能保留更早的事件。位置见[本机文件说明](Docs/Guide.md#更新与卸载)。

## 联网和系统操作

- 默认在守护期间监听 macOS 的网络路径变化，不发起网站请求，不获取账号凭据，不把本机数据发送到外部服务。网络状态未知或不可用时，先暂停任务收尾。可以在设置里关闭此项。系统网络可用无法保证在线任务服务正常。
- 守护使用系统 caffeinate，显示器可以自动关闭。守护中电池供电且电量低于 30% 时可能请求系统睡眠。手动确认睡眠、开启合盖断电自动出行或明确选择任务完成后请求睡眠也会影响整台 Mac。未识别的后台任务可能暂停。请勿将仍在运行和发热的电脑放入包内。
- 启动参数也可能改变行为。--enable 启用持续运行，--follow 启用智能跟随，--daily 以日常模式启动，--background 启动时不展开面板。--sleep-after 用于智能跟随的任务收尾，允许在核对条件后请求睡眠。请在运行带有参数的启动脚本前检查实际用途。

## 报告问题

请先移除对话内容、标题、账号、机器名、用户名和凭据。请勿公开原始会话文件、数据库或完整日志。一般问题可提供版本、macOS 版本、模式和简短的脱敏现象。涉及敏感信息的安全问题请优先使用仓库已启用的私密报告渠道。如未提供私密渠道，请先询问维护者联系方式，避免在公开讨论中提供敏感细节。

## Security and privacy

CodexStayAwake runs as the current macOS user. It requires no API key or administrator password. It installs no privileged helper or login item. It makes no external web requests and uses the system's network path status only while guarding, if enabled.

Shields.io displays GitHub’s public download count for the current DMG, including repeat downloads and excluding source archives and checksums. Star History charts public stars. GitHub may cache these images. Other Markdown viewers may request them directly. The URLs contain only the public repository name, asset name and display options. The app, build and tests do not contact either service.

The download chart is stored in the repository. When a maintainer runs `./preview.sh --downloads`, the preview tool reads public GitHub releases and records only UTC timestamps and aggregate download counts. It does not access repository traffic or user identities.

- **Installation.** The universal DMG is unsigned. The app inside is ad hoc signed without Developer ID or Apple notarization. macOS may block it. Verify the repository, release and file. Download the matching `.dmg.sha256` file alongside the DMG and run `shasum -a 256 -c` followed by the checksum filename in that directory. A checksum confirms file integrity. It cannot prove the publisher's identity.
- **First launch.** If macOS cannot verify the developer and you have independently confirmed that you trust the app, check System Settings → Privacy & Security for **Open Anyway**. Managed Macs may restrict this option. Stop if the file is damaged, the checksum fails or macOS warns of malware. Keep system security protections enabled.
- **Local access.** The app reads the local Codex index and, when needed, the last 64 KiB to 1 MiB of a session file to confirm task status. This data can contain private messages. The panel may display chat titles and partial identifiers. Check what is visible before sharing a screenshot or your screen.
- **Sampling and logs.** Opening the panel samples local activity even when protection is off. Monitoring also uses power, lid, thermal and idle status, resource use, process names and sleep assertions. Logs contain operational events, times and process IDs. They omit message text and chat titles. Logs may persist after uninstalling. See [local file locations](Docs/Guide.md#更新与卸载).
- **Power controls.** While guarding on battery, charge below 30% triggers a system sleep request after a power recheck. Optional sleep after completion, closed-lid battery protection and manual sleep can pause work across the Mac. Keep an active Mac ventilated. The app cannot guarantee continued work with the lid closed.
- **Reporting.** If the repository offers private vulnerability reporting, use it. Otherwise ask for a private contact method without revealing sensitive details. Never put session files, real conversation titles, local paths, credentials, databases or full logs in public reports.
