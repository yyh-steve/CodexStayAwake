<h1 align="center"><img src="Docs/showcase-zh.png" alt="CodexStayAwake · Codex 防休眠。屏幕熄了，Codex 继续跑。菜单栏面板正在守护两个示例任务。"></h1>

<p align="center">
  <a href="https://github.com/yyh-steve/CodexStayAwake/releases/download/v2.2.1/LongTaskGuard-2.2.1-universal.dmg"><img src="Docs/download-zh.png" width="268" align="middle" alt="下载 CodexStayAwake macOS 通用 DMG"></a> &nbsp;
  <a href="#dmg-下载趋势"><img src="https://img.shields.io/github/downloads/yyh-steve/CodexStayAwake/LongTaskGuard-2.2.1-universal.dmg?displayAssetName=false&amp;label=DMG%20%E7%B4%AF%E8%AE%A1%E4%B8%8B%E8%BD%BD&amp;labelColor=153E3A&amp;color=00846B&amp;style=flat&amp;logo=github&amp;logoColor=white" width="248" align="middle" alt="当前版本 DMG 累计下载次数，点击查看下载趋势"></a><br>
  <sub><a href="https://github.com/yyh-steve/CodexStayAwake/releases/tag/v2.2.1">v2.2.1</a> · 3.6 MB · Apple 芯片和 Intel · <a href="https://github.com/yyh-steve/CodexStayAwake/releases/download/v2.2.1/LongTaskGuard-2.2.1-universal.dmg.sha256">SHA-256</a></sub>
</p>

<p align="center">
  <a href="README.en.md">English</a> ·
  <a href="#下载与安装">安装</a> ·
  <a href="Docs/Guide.md">指南</a> ·
  <a href="SECURITY.md">隐私</a> ·
  <a href="LICENSE">MIT</a>
</p>

**CodexStayAwake（Codex 防休眠）** 是一款 macOS 菜单栏工具。让本机 Codex 跑测试时，你可以锁屏离开。屏幕照常熄灭，Mac 保持唤醒。确认任务结束后，它会自动解除防休眠，即使聊天窗口还开着。

## 下载与安装

1. [下载通用 DMG](https://github.com/yyh-steve/CodexStayAwake/releases/download/v2.2.1/LongTaskGuard-2.2.1-universal.dmg)，适用于 **macOS 14 及以上版本**。界面为简体中文，无需编译。
2. 双击 DMG，把「长任务守护」拖到「应用程序」。复制完成后推出磁盘映像。安装包文件名沿用原项目名 `LongTaskGuard`。
3. 从「应用程序」打开「长任务守护」，点击菜单栏的波形图标。

> **首次打开**　应用采用临时签名，尚未通过 Apple 公证。macOS 可能拦截首次启动。请先核对来源，查看[首次打开说明](SECURITY.md#安装包与首次打开)。

<details>
<summary><strong>从源码安装</strong></summary>

如果当前版本还没有 Release 附件，或你想自己编译，请在仓库顶部选择 **Code → Download ZIP**。解压后，在包含 `build.sh` 的文件夹里打开终端。

需要 Apple 命令行开发工具和系统 Python 3.9+。缺少开发工具时运行 `xcode-select --install`。安装完成并审阅源码后运行以下命令。

```sh
bash ./build.sh --install &&
  open ~/Applications/长任务守护.app
```

应用安装在 `~/Applications`，只针对当前 Mac 的处理器架构构建，使用本机临时签名。遇到同名应用会停止安装。

</details>

[更新与卸载](Docs/Guide.md#更新与卸载) · [安装排错](Docs/Guide.md#故障排查)

## 第一次使用

默认开启「智能跟随」。让本机 Codex 跑一轮测试，然后点开菜单栏面板。

1. **正在守护**　确认任务数后就可以锁屏。显示器可以正常熄灭。
2. **倒计时**　确认工作结束后，默认等 **5 分钟**。这时再让 Codex 重跑失败的用例，检测到新任务就会取消倒计时。
3. **等待任务**　守护已解除，macOS 决定何时休眠。下次开始任务时会自动跟随。

长任务建议插电、开盖并保持通风。**合盖仍可能让 Mac 休眠。** 守护中使用电池且电量低于 30% 时，应用会请求整台 Mac 睡眠。[了解电量和温度保护](Docs/Guide.md#供电和出行)

## 只想跟随几个对话？

**已完成的对话也能提前选。** 比如「月度报表分析」刚跑完，晚上还想接着问。现在打开 **任务 → 指定任务**，勾选该对话，点「开启指定任务」。时钟图标表示正在等下一轮。等待期间 Mac 可以休眠。

<details>
<summary><strong>看图操作</strong> · 从选中已完成的对话，到等待下一轮</summary>

<p align="center">
  <img src="Docs/指定任务.png" width="310" alt="在指定任务中勾选已完成的月度报表分析">
  <img src="Docs/等待新任务.png" width="310" alt="应用选择后，时钟图标表示正在等待下一轮">
</p>

勾选框表示准备应用的选择，时钟表示等待，盾牌表示本轮正在守护。默认解除后继续等待所选对话。退出应用后需要重选。[查看详细步骤](Docs/Guide.md#提前选择已完成的对话)

</details>

### 选哪种模式？

| 你的工作 | 推荐模式 |
| --- | --- |
| 让所有本机 Codex 任务自动加入 | **智能跟随**，任务结束后继续等下一批 |
| 只为选中的对话启动守护 | **指定任务**，可持续跟随或只跟一轮 |
| 独立的渲染、下载、长脚本 | **持续运行**，工作结束后手动关闭，安全保护仍然生效 |

[查看全部五种模式](Docs/Guide.md#选择模式) · [设置完成后的动作](Docs/Guide.md#任务结束后做什么)

## 常见问题

<details>
<summary><strong>已经有 caffeinate，还需要它吗？</strong></summary>

单条终端命令可以直接用 macOS 自带的 `caffeinate`。CodexStayAwake 也用它来防休眠，还会判断每轮 Codex 任务何时结束。即使同一个窗口连着跑了三轮，结束时也无需手动关闭守护。

</details>

<details>
<summary><strong>Codex 已经回复，为什么 Mac 还醒着？</strong></summary>

查看「任务」里的「当前生效」和「概览」里的「阻止休眠」。等待输入、网络断开、其他后台任务或状态不明都会推迟收尾。即使本应用已经解除守护，其他应用仍可能让 Mac 保持唤醒。[排查步骤](Docs/Guide.md#故障排查)

</details>

<details>
<summary><strong>它能看到我的对话吗？</strong></summary>

应用只读查询本机 Codex 索引，必要时读取会话文件尾部来核对状态。片段可能含正文，面板也会显示对话标题。应用不上传对话，不把标题或正文写入守护日志，无需 API 密钥。自动跟随依赖本机数据格式，可能漏掉云端任务或很短的轮次。[查看数据范围](SECURITY.md#本地信息)

</details>

## 反馈与贡献

遇到漏跟随或过早解除，欢迎在 **Issues** 告诉我们当时的模式、供电情况和面板状态。请先隐去标题、路径和账号信息。[贡献指南](CONTRIBUTING.md) · [私下报告安全问题](SECURITY.md#报告问题)

如果它帮你守完了一次长任务，欢迎点 **Star**。想收到新版通知，选择 **Watch → Custom → Releases**。

## Star 历史

<a href="https://www.star-history.com/?repos=yyh-steve%2FCodexStayAwake&amp;type=date&amp;legend=top-left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=yyh-steve/CodexStayAwake&amp;type=date&amp;theme=dark&amp;legend=top-left" />
    <img src="https://api.star-history.com/chart?repos=yyh-steve/CodexStayAwake&amp;type=date&amp;legend=top-left" width="100%" alt="CodexStayAwake 的 GitHub Star 数随时间变化，点击查看交互图表" />
  </picture>
</a>

## DMG 下载趋势

<a href="BuildTools/dmg-downloads.txt"><img src="Docs/dmg-history-zh.png" width="100%" alt="各版本 DMG 安装包累计下载趋势，点击查看 UTC 采样记录"></a>

仅统计各公开版本的 DMG 安装包，含重复下载。每个点代表一次[实际采样](BuildTools/dmg-downloads.txt)，不含源码包、校验文件和 Git 克隆。

[MIT 许可证](LICENSE) · CodexStayAwake 是独立开发的工具，与 OpenAI 无隶属关系。
