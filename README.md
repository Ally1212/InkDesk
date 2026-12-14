# 墨笺

墨笺是原生 macOS Markdown 写作应用。你可以按分组管理笔记，用模板写日记和会议纪要，也可以选择本机 Agent，只围绕指定的笔记内容提问。

- **写作** · 新建分组、自定义默认模板、搜索标题和正文，一键打开今日日记。
- **Markdown** · 导入 `.md` 和 `.markdown`，原文编辑，预览表格、任务列表、代码块，再另存为 `.md`。
- **笔记对话** · 选择本机 Agent，将整篇文档、选中文字或当前分组作为对话范围，也可以把回复追加到文档。

## 运行

运行要求 macOS 14 或更高版本。从源码构建需要 Xcode、XcodeGen，以及首次解析 `swift-cmark` 依赖时的网络连接。在仓库根目录运行以下命令。

```sh
xcodegen generate
xcodebuild -project InkDesk.xcodeproj -scheme InkDesk -configuration Release \
  -destination 'platform=macOS' -derivedDataPath DerivedData build
open DerivedData/Build/Products/Release/InkDesk.app
```

## 使用

1. 在左栏点「分组」旁的加号，并选择该分组默认的模板。
2. 按 `⌘N` 用默认模板新建，或从文档列表的加号菜单任选模板。
3. 在「管理模板」新增自定义模板。标题和正文中的 `{{date}}` 会换成创建日期。
4. 点「今日日记」直接打开当天日记。第二次打开会回到同一篇文档。

## Markdown 文件

- 点左栏「导入 Markdown」或按 `⌘O`，把 UTF-8 `.md` 或 `.markdown` 文件作为副本导入当前分组。也可以在 Finder 右键文件，选择「打开方式」里的「墨笺」。
- 文档顶部的「预览」支持标题、列表、代码块、引用、任务列表、表格、删除线和脚注。
- 点文档顶部的导出按钮或按 `⇧⌘E`，将正文另存为 UTF-8 `.md`。文件名默认使用笔记标题，正文保留 Markdown 源码。

## Agent 与数据

1. 点工具栏的「笔记对话」，选择已安装的 Codex、Claude Code、Hermes Agent 或 Kimi Code。
2. 选择发送范围，点眼睛按钮查看将发送的内容。发送分组时包含该分组内的全部文档。
3. 输入问题并发送。可继续追问、复制回复，或点「追加到文档」。

笔记、分组和模板保存在 `~/Library/Application Support/InkDesk/Library.json`。墨笺检查应用进程的 `PATH` 和常见安装目录，例如 `~/.local/bin` 与 `/opt/homebrew/bin`。所选 CLI 使用自己的模型、服务地址和登录配置处理发送的内容，并按自身策略管理会话记录。

## 测试

完整测试包含会操作窗口和键盘的界面测试。请在独立的 macOS 测试机或虚拟机上运行。

```sh
xcodebuild -project InkDesk.xcodeproj -scheme InkDesk \
  -destination 'platform=macOS' -derivedDataPath DerivedData test
```

自动化测试可使用 `INKDESK_LIBRARY_PATH` 环境变量指定临时笔记库。

功能范围与验收项见 [需求与验收](需求与验收.md)。
