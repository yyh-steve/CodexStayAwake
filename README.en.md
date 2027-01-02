<h1 align="center"><img src="Docs/showcase-en.png" alt="CodexStayAwake keeps your Mac awake for Codex tasks while the display sleeps. The menu bar panel shows two sample tasks."></h1>

<p align="center">
  <a href="https://github.com/yyh-steve/CodexStayAwake/releases/download/v2.2.1/LongTaskGuard-2.2.1-universal.dmg"><img src="Docs/download-en.png" width="268" align="middle" alt="Download CodexStayAwake for macOS, universal DMG"></a> &nbsp;
  <a href="#dmg-download-history"><img src="https://img.shields.io/github/downloads/yyh-steve/CodexStayAwake/LongTaskGuard-2.2.1-universal.dmg?displayAssetName=false&amp;label=DMG%20downloads&amp;labelColor=153E3A&amp;color=00846B&amp;style=flat&amp;logo=github&amp;logoColor=white" width="248" align="middle" alt="Current DMG download count. View download history."></a><br>
  <sub><a href="https://github.com/yyh-steve/CodexStayAwake/releases/tag/v2.2.1">v2.2.1</a> · 3.6 MB · Apple silicon &amp; Intel · <a href="https://github.com/yyh-steve/CodexStayAwake/releases/download/v2.2.1/LongTaskGuard-2.2.1-universal.dmg.sha256">SHA-256</a></sub>
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="#install">Install</a> ·
  <a href="#first-run">Guide</a> ·
  <a href="SECURITY.md#security-and-privacy">Privacy</a> ·
  <a href="LICENSE">MIT</a>
</p>

**CodexStayAwake** is a macOS menu bar app for local Codex tasks. Start a test run and lock your screen. Once the work is done, the app lets your Mac sleep again, even if the chat stays open.

## Install

1. [Download the universal DMG](https://github.com/yyh-steve/CodexStayAwake/releases/download/v2.2.1/LongTaskGuard-2.2.1-universal.dmg) for **macOS 14 or later**. The interface is in Simplified Chinese. No build tools are needed.
2. Open the DMG and drag **长任务守护** to **Applications**. Eject the image when the copy finishes. The DMG filename still uses the original project name, `LongTaskGuard`.
3. Open **长任务守护** from Applications and click the waveform icon in the menu bar.

> The app is ad hoc signed and has not been notarized by Apple. macOS may block the downloaded app. Check the source and read the [checksum and first launch instructions](SECURITY.md#security-and-privacy).

<details>
<summary><strong>Build from source</strong></summary>

If a release has no DMG yet or you prefer to build it yourself, choose **Code → Download ZIP**. Extract the archive and open Terminal in the folder containing `build.sh`.

You need Apple's Command Line Tools and system Python 3.9 or later. If you need the tools, run `xcode-select --install`. Once the installer finishes, review the source and run the following command.

```sh
bash ./build.sh --install &&
  open ~/Applications/长任务守护.app
```

This builds for the current Mac, signs the app locally and installs it under `~/Applications`. Installation stops if an app with that name already exists.

</details>

<details>
<summary><strong>Update or uninstall</strong></summary>

Let your tasks finish and quit the app. Move the old copy aside before installing the new one. To uninstall, quit the app and move it to the Trash. Local logs and preferences remain. See the [privacy notes](SECURITY.md#security-and-privacy).

</details>

## First run

**智能跟随** (Smart Follow) is on by default. Ask Codex to run a test suite on this Mac and check the menu bar panel.

1. **正在守护 · Active**　Check the task count. You can lock the screen and let the display turn off.
2. **倒计时 · Countdown**　The default delay is **five minutes** after confirmed completion. Start another run and the countdown is canceled.
3. **等待任务 · Waiting**　Your Mac can sleep according to its settings. CodexStayAwake picks up new work while your Mac is awake.

For long runs, plug in your Mac, leave the lid open and keep the vents clear. **Closing the lid may still put your Mac to sleep.** While guarding on battery, the app requests system sleep below 30% charge.

## Follow a finished chat

Say a report is ready but you plan to ask a follow-up question tonight. Open **任务 → 指定任务** (Tasks → Selected Chats), select the conversation and click **开启指定任务** (Start). A clock means the Mac can sleep while the app waits for your next turn.

<details>
<summary><strong>See the two steps in the panel</strong></summary>

<p align="center">
  <img src="Docs/指定任务.png" width="310" alt="Select the completed monthly report conversation">
  <img src="Docs/等待新任务.png" width="310" alt="The clock marks the chat as waiting for a new task">
</p>

A checkmark shows a pending selection. Click **应用更改** to apply changes to an active selection. A shield marks a protected turn. The app keeps following selected chats after release by default. Quitting clears the selection.

</details>

### Choose a mode

| Mode | Use it for |
| --- | --- |
| 智能跟随 · Smart Follow | All local Codex tasks, including new chats |
| 指定任务 · Selected Chats | Specific chats, for one turn or across multiple turns |
| 持续运行 · Keep Awake | Independent renders, downloads or scripts. Turn it off manually when finished. Safety limits still apply. |
| 出行模式 · Travel | Stop guarding and check for work that could keep your Mac awake before packing it |
| 日常模式 · Normal | Stop following tasks and use your usual power settings |

## Common questions

<details>
<summary><strong>How does it work with caffeinate?</strong></summary>

For a single terminal command, the built-in `caffeinate` utility may be all you need. CodexStayAwake uses it and tracks individual Codex turns. The app can release its sleep assertion between turns while a chat stays open.

</details>

<details>
<summary><strong>Why is my Mac still awake after a reply?</strong></summary>

Check **任务** for other work, then **概览 → 阻止休眠** for other apps keeping the system awake. An unavailable network path or uncertain task state can delay completion. The default action **解除守护** releases this app's assertion. **请求睡眠** requests sleep after additional checks. **仅提醒** shows a reminder and switches to Keep Awake.

</details>

<details>
<summary><strong>Can it read my conversations?</strong></summary>

The app reads the local Codex index and sometimes the end of a session file to check task status. Those fragments can contain message text. Titles appear in the panel. The app does not upload conversations, log their contents or require an API key. Detection relies on the local data format and may miss cloud work or very short turns. [Read the privacy notes](SECURITY.md#security-and-privacy).

</details>

## Feedback and contributions

To report a missed task or early release, open an **Issue** with the mode, power source and panel status. Remove chat titles, account details and local paths first. [Contribute](CONTRIBUTING.md#contributing) · [Report sensitive issues privately](SECURITY.md#security-and-privacy)

If the app helped you through a long run, a **Star** helps other Mac users find it. Choose **Watch → Custom → Releases** for new versions.

## Star History

<a href="https://www.star-history.com/?repos=yyh-steve%2FCodexStayAwake&amp;type=date&amp;legend=top-left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=yyh-steve/CodexStayAwake&amp;type=date&amp;theme=dark&amp;legend=top-left" />
    <img src="https://api.star-history.com/chart?repos=yyh-steve/CodexStayAwake&amp;type=date&amp;legend=top-left" width="100%" alt="GitHub stars over time for CodexStayAwake. Open the interactive chart." />
  </picture>
</a>

## DMG download history

<a href="BuildTools/dmg-downloads.txt"><img src="Docs/dmg-history-en.png" width="100%" alt="Cumulative DMG downloads across releases. Open the UTC samples."></a>

Each point is a [recorded total](BuildTools/dmg-downloads.txt) across public DMG releases, including repeat downloads. Source archives, checksums and Git clones are excluded.

[MIT License](LICENSE) · CodexStayAwake is an independent project with no affiliation with OpenAI.
