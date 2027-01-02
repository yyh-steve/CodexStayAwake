# 参与 CodexStayAwake 开发

[中文首页](README.md) · [English](#contributing) · [安全与隐私](SECURITY.md)

欢迎报告在什么情况下守护开始得太晚、结束得太早，或本应解除却仍在持续。也欢迎改进界面文案、翻译和测试。

## 反馈问题

请先搜索已有 Issues。报告时注明 macOS 与应用版本、处理器类型、所用模式、是否接电，以及能重现问题的最短步骤。说明你期望看到的结果和实际面板状态。请用「示例任务 A」替代真实标题，移除用户名、路径和凭据。[涉及安全或隐私的问题请私下报告](SECURITY.md#报告问题)。

## 提交改动

提交的贡献与项目一样采用 [MIT 许可证](LICENSE)。每次改动聚焦一个可观察的行为。涉及任务判断、休眠或电量边界时，请同时补充模拟测试。界面改动请用示例数据提供截图。不要用真实会话、用户配置或完整日志制作测试样本。

| 命令 | 用途 |
| --- | --- |
| `./test.sh` | 验证电源策略、任务跟随、模拟数据库、日志及公开包检查 |
| `./test.sh --lease` | 额外短暂申请并释放本进程的防休眠请求，测试真实控制器与模拟网络变化。不会让电脑进入睡眠 |
| `./preview.sh` | 用示例数据在 `.build/` 生成明暗主题界面图及中英文展示图 |
| `./build.sh` | 使用同一份源码快照生成 `.build/长任务守护.zip` 和 `.build/public/LongTaskGuard-source.zip` |
| `./build.sh --dmg` | 从同一份公开源码生成两种架构的通用应用、只读 DMG、源码包和两个 SHA-256 校验文件 |
| `./build.sh --verify-dmg` | 复核磁盘映像、当前源码摘要、架构、许可声明、应用签名和安装目录链接，完成后卸载测试卷 |
| `./build.sh --source-only` | 只同步源码 ZIP 和 SHA-256 文件 |
| `./build.sh --verify-source` | 检查当前文件与源码包是否一致 |
| `./build.sh --local-only` | 只编译应用，跳过公开包更新 |

发布候选文件位于 `.build/public/`。运行 `./build.sh --dmg` 后再执行 `./build.sh --verify-dmg`。普通构建不会更新 DMG。镜像由 macOS 系统工具生成，包含临时签名的应用，没有 Developer ID 签名或 Apple 公证。公开提供下载时请如实说明。修改文件后重新构建并校验，发布时请核对版本号与同名校验文件。

构建时会将许可证放进应用的 `Contents/Resources/LICENSE`。发布清单为 [BuildTools/public-files.txt](BuildTools/public-files.txt)。新文件需要显式登记。请先核对图片来源、内容与元数据，再更新清单中的 SHA-256。展示图使用已审阅的 `Docs/守护面板.png`，更换这张图后需重新渲染展示图。中英文下载按钮也由 `./preview.sh` 在本地生成。构建工具会检查路径、部分常见凭据、Swift 依赖和外部地址。提交前仍要检查差异、作者信息及提交说明。构建不会自动提交或推送。

### 更新下载入口

新版本发布前，请同步更新 `BuildTools/Info.plist` 和两份 README 中显示的版本号、安装包大小及下载地址。链接使用 GitHub Release 标签 `v<版本号>`，并指向构建生成的原始附件名。下载徽章使用同一份 DMG 的完整文件名，点击徽章可跳到下载趋势。版本号链接到对应的发布页。将通用 DMG 和对应的 `.dmg.sha256` 作为 Release 附件上传，保留文件名。仓库中只存文档、源码和审阅过的图片。

`./test.sh` 会在离线环境核对按钮、文字链接、校验文件、版本和架构。发布后还需分别点击两种语言的下载按钮，核对实际收到的文件和校验值。

### 刷新下载趋势

在 macOS 上运行 `./preview.sh --downloads`。该命令只读 GitHub 公开的 Release 数据，合计所有已发布的 `.dmg` 附件。每个 UTC 日期只保留最后一次采样，不推算缺失日期。若总数回退，先检查附件是否被删除或替换。

检查 `.build/dmg-downloads.txt` 和 `.build/dmg-history-{zh,en}.png`，将核对后的采样记录复制到 `BuildTools/`，图片复制到 `Docs/`。在 `BuildTools/public-files.txt` 中更新两张图的 SHA-256，运行 `./test.sh` 后一并提交。仅重绘已有数据可运行 `xcrun swift BuildTools/DownloadHistory.swift`。

Star History 使用公开仓库名，发新版时不需要改动。若迁移或重命名仓库，请同步更新两份 README 中的下载链接、图表链接、浅色和深色图片地址、采样脚本中的仓库名，以及 `Tests/PublicSourceTests.py` 中的仓库名。不要在图表地址中加入令牌。

## Contributing

Reports of missed tasks, premature release or unexpected sleep are especially useful. Search existing Issues first. Include the app and macOS versions, processor, mode, power source, shortest reproduction and the status you saw. Replace conversation titles with sample names. [Report sensitive issues privately](SECURITY.md#security-and-privacy).

Contributions are licensed under the same [MIT License](LICENSE) as the project. Keep changes focused and use synthetic fixtures. Run `./test.sh`, `./build.sh` and `./build.sh --verify-source`. For power or task changes, add coverage and run `./test.sh --lease` on a Mac. It briefly holds its own sleep assertions with system sleep disabled in the test code. For UI work, use `./preview.sh` and check both appearances.

For a universal installer, run `./build.sh --dmg`, then `./build.sh --verify-dmg`. The DMG and its SHA-256 sidecar are in `.build/public/`. The build uses macOS tools, signs the app ad hoc and does not submit anything to Apple. A regular build leaves the DMG unchanged. Rebuild the image before each release. In both READMEs, update the release tag, version, file size and download links. Keep the badge linked to the history section and use the exact DMG filename. The version links to its release page. Upload the DMG and its checksum under their original names. Test the public links after publishing.

To refresh the download chart, run `./preview.sh --downloads` on macOS. It totals public DMG assets across releases, retaining one observation per UTC date without filling gaps. Review `.build/dmg-downloads.txt` and both `.build/dmg-history-*.png` files. Copy the reviewed data to `BuildTools/`, the charts to `Docs/`, and update the image hashes in the manifest. Run `./test.sh` and commit them together.

The Star History chart follows the repository across releases. If the repository moves, update the download URLs, chart link and both image URLs in each README, along with the repository name in the sampling script and `Tests/PublicSourceTests.py`. Keep tokens out of the URLs.

The build includes the license in `Contents/Resources/LICENSE`. Register new files in [the public manifest](BuildTools/public-files.txt). Review image contents and metadata before updating their SHA-256 digests. The showcase renderer uses the reviewed overview in `Docs/守护面板.png`. Review the actual diff, author identity and commit message before submitting.
