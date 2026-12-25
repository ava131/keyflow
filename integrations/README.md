# 由本地 harness 传入项目目录

Keyflow 的链条按钮控制在哪个应用前显示。目录可由 Auto project、手动选择或本地启动事件决定。这两项互相独立。

构建完成后，在仓库根目录执行以下命令可以监听这个仓库。启动器和 `Keyflow.app` 应保持在仓库内的原相对位置。

```sh
./integrations/keyflow .
```

## DeepSeek Harness 和 Antigravity

两种方式都不需要修改宿主配置。

| 使用场景 | 在链条菜单中选择 | 监听目录 |
| --- | --- | --- |
| Codex、DeepSeek Harness、Antigravity 桌面版之间切换 | AI apps | Auto project，或手动锁定目录 |
| 只跟随其中一个桌面应用 | 对应应用名 | 同上 |
| 终端运行 dsh tui、dsh headless 或 agy | 终端应用，如 Terminal、iTerm 或 VS Code | 实际工作目录 |
| 在浏览器里使用 dsh web | 对应浏览器，或 Show in all apps | 本机服务实际修改的目录 |

例如先进入项目目录，执行 `/absolute/path/to/keyflow/integrations/keyflow .`，再运行 `dsh tui` 或 `agy`。如果此前只跟随 Codex，先通过 Dock 唤回 Keyflow，点击链条改为终端应用。启动器只传目录，不执行模型命令、不读取提示词。切换项目时重新选目录或再次运行启动器。命令行启动器只传入路径，无法分辨同一终端内的不同标签。桌面端的 Auto project 依据本地会话元数据推断工作目录。

## 可选的 SessionStart

[Codex](https://developers.openai.com/codex/hooks/) 和 [Claude Code](https://code.claude.com/docs/en/hooks) 的本地命令钩子可通过标准输入传入会话 JSON。`session-start` 只提取 `cwd`，由 macOS 打开这个目录。脚本不会记录输入或把提示词传给 Keyflow，也不会自行修改配置。应用启动和首次扫描是异步的，极早发生的改动可能被当作初始内容。只为希望在屏幕上回放代码的本地项目启用。

下面是单个事件的配置示例，替换为可信脚本的绝对路径。如已有钩子，将规则追加到原有 SessionStart 数组中，保留其他规则。在宿主中按其要求审核并启用。若宿主不发送 SessionStart，可继续使用目录选择器。

```json
{
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "\"/absolute/path/to/keyflow/integrations/session-start\""
          }
        ]
      }
    ]
  }
}
```

每次事件只传一个目录。外部传入的目录会切换监听目标，Auto project 下随后可能再次按前台应用切换。切换已打开的对话未必触发 SessionStart。它不提供逐条改动的来源归属，也不会自动监听远程机器。
