<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/keyflow-dark.svg">
    <img src="docs/keyflow-light.svg" width="900" alt="Keyflow — Show your work.">
  </picture>
</h1>

<p align="center">
  Watch your coding agent’s edits appear one character at a time in a floating macOS window.
</p>

以前手搓代码，打完 `import numpy as np`，光标在行尾闪两下，正好够想想下一行怎么写。

现在把任务交给 AI，再看一眼，十几个文件已经改完了。我想知道它刚才在干什么，也有点想念代码一个字母一个字母长出来的样子。于是有了 Keyflow。

<p align="center">
  <img src="docs/keyflow.gif" width="478" alt="Keyflow 逐字回放一段 NumPy softmax，另一个项目有改动时标题栏出现未读角标">
</p>

Keyflow 在文件保存后计算差异，把新增内容逐字打出来，删掉的行用删除线标出。动画可以慢慢看，AI 照常工作。你看到的是根据保存结果重建的回放，生成时的每个 token 和真实按键顺序无法从文件里还原。

## 先试一下

需要 macOS 13 或更新版本，以及带 Swift 的 Xcode Command Line Tools。已在 Apple Silicon 上测试。

```sh
git clone https://github.com/ava131/keyflow.git
cd keyflow
./build.sh
open Keyflow.app
```

点 **Play demo** 就能看上面的例子，无需安装 Python 或 NumPy。构建脚本在本地生成临时签名的 `Keyflow.app` 和 `Keyflow-macOS.zip`。

要看真实改动，点左上角的项目名，选 **Choose folder…**，然后保存一个代码文件。也可以点链条选 **AI apps**，打开 **Auto project**，让浮窗跟随 Codex、DeepSeek Harness 或 Antigravity。切到其他应用时浮窗会隐藏，监听仍然继续。

## 当两个项目同时在跑

假设你正在看 A，后台的 B 连续保存了三次。

- **留在 A**。浮窗继续显示 A 的代码，项目名旁边多一个 `3`。点数字，选 B，按时间顺序看回放。看到第二条时点 **Back to live**，剩下的一条仍是未读。
- **回看某个文件**。点底部列表打开 **Activity → Files**，按项目选文件，看合并差异，或选某一次保存重新播放。回放支持暂停、跳过和 0.5× 到 4× 调速。
- **看看测试跑得怎么样**。在 **Activity → AI** 查看客户端记录的命令、输出和退出状态。部分客户端在命令结束后才写入输出。要自己再跑一遍，用 **Run**，这里会实时显示输出。

浮窗可以拖动边框缩放，支持全屏应用，颜色跟随 macOS 外观。自动模式最多同时监听 6 个本地目录。手动选目录可以固定到一个项目。

## 和几个相近项目的区别

| 你想看什么 | 相关项目的做法 | Keyflow 的做法 |
| --- | --- | --- |
| AI 正在改哪几行 | [Owlr AI](https://github.com/JJordan0C/owlr-ai) 在 VS Code 里回放 Claude Code 和 Codex 的编辑，按提示词分组。Claude Code 还支持保存前展示生成中的代码。 | 独立的 macOS 小窗，保存后按项目、文件和版本回放。可以留在全屏的 AI 客户端里看。 |
| 哪个会话在忙，哪个在等我 | [Agent Monitor](https://github.com/seschulz/agent-monitor) 用菜单栏和浮窗展示会话状态，能跳回终端，侧重会话元数据。 | 用未读数提示后台文件改动，可以直接回放，也能查看本地会话记录里的命令和输出。 |
| 想再看一遍敲代码的过程 | [Hacker Typer](https://github.com/jevakallio/vscode-hacker-typer) 录制 VS Code 中的操作，演示时按键推进回放。 | 监听文件变化，自动生成逐字动画。无须事先录制，也不用在编辑器里按键。 |

如果你关心“一条提示词对应哪些改动”，Owlr AI 的分组更贴合这个问题。Keyflow 适合把代码放在屏幕一角，边看边做别的事。

## 数据和边界

- **文件来源**。Keyflow 监听磁盘。手动保存、格式化、切分支也可能触发回放。同一目录的多个会话共用文件历史，无法仅凭保存事件判断作者。
- **会话识别**。Codex 优先使用桌面端记录的最近打开的本地会话。dsh 和 Antigravity 依赖最近提示或工作区信息。多窗口、远程任务或客户端更新可能导致识别偏差。dsh 的压缩命令日志需要支持 Zstd 的 Node.js，推荐 Node 24。
- **本地数据**。文件快照、回放和命令历史保存在内存里，退出后清空。偏好设置会保存上次目录。AI 命令监看默认开启，输出可能包含敏感文本，共享屏幕前可在 **Activity → AI** 关闭 **Watch AI commands**。
- **控制范围**。默认配置不改写客户端 hooks。自动回放不会执行捕获到的命令。`Run` 会在当前目录用本机 zsh 执行你提交的命令。

[使用指南与测试](docs/guide.md) · [终端启动器与可选 SessionStart 集成](integrations/README.md) · [文件监听](Sources/Watcher.swift) · [差异计算](Sources/Patch.swift) · [回放逻辑](Sources/Player.swift)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/dedication-dark.png">
    <img src="docs/dedication-light.png" width="556" alt="缅怀那个手写代码的时代。">
  </picture>
</p>
