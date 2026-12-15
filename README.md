# 文页

文页是原生 macOS Markdown 写作应用。你可以按分组管理笔记，用模板写日记和会议纪要，也可以选择本机 Agent，只围绕指定的笔记内容提问。

- **写作** · 新建分组、自定义默认模板、搜索标题和正文，一键打开今日日记。
- **Markdown** · 导入 `.md` 和 `.markdown`，在同一个排版编辑区直接书写标题、列表、任务列表、引用、表格、代码块、删除线和脚注，再另存为 `.md`。
- **笔记对话** · 选择本机 Agent，将整篇文档、选中文字或当前分组作为对话范围，也可以把回复追加到文档。

## 运行

运行要求 macOS 14 或更高版本。从源码构建需要 Xcode 和 XcodeGen。编辑器前端资源已随仓库提供，构建应用不需要 Node.js。在仓库根目录运行以下命令。

```sh
xcodegen generate
xcodebuild -project InkDesk.xcodeproj -scheme InkDesk -configuration Release \
  -destination 'platform=macOS' -derivedDataPath DerivedData build
open 'DerivedData/Build/Products/Release/文页.app'
```

## 使用

首次打开时，在「选择笔记库文件夹」选一个本地文件夹。之后应用会打开同一个笔记库。

1. 在左栏点「分组」旁的加号，并选择该分组默认的模板。
2. 按 `⌘N` 用默认模板新建，或从文档列表的加号菜单任选模板。
3. 在「管理模板」新增自定义模板。标题和正文中的 `{{date}}` 会换成创建日期。
4. 点「今日日记」直接打开当天日记。第二次打开会回到同一篇文档。

## Markdown 文件

- 点左栏「导入 Markdown」或按 `⌘O`，把 UTF-8 `.md` 或 `.markdown` 文件作为副本导入当前分组。也可以在 Finder 右键文件，选择「打开方式」里的「文页」。
- 打开文档后直接在排版后的编辑区书写，不需要切换编辑和预览。选中文字会出现格式栏，输入 `# `、`- `、`> `、`- [ ] ` 等 Markdown 快捷语法会即时转换，也可以输入 `/` 打开插入菜单。
- 编辑时保留可识别的 YAML 头和 BOM。保存时沿用文件首个换行符的类型，未修改正文时保留原始字节。
- 可以从本机插入图片，图片会嵌入 Markdown 文件。打开文档时只显示嵌入图片。
- 点文档顶部的导出按钮或按 `⇧⌘E`，将正文另存为 UTF-8 `.md`。文件名默认使用笔记标题，正文保留 Markdown 源码。

如需修改编辑器前端，进入 `Editor` 目录运行 `npm ci && npm run build`，重新生成 `Sources/EditorAssets`。

## Agent 与数据

1. 点工具栏的「笔记对话」，选择已安装的 Codex、Claude Code、Hermes Agent 或 Kimi Code。
2. 选择发送范围，点眼睛按钮查看将发送的内容。发送分组时包含该分组内的全部文档。
3. 输入问题并发送。可继续追问、复制回复，或点「追加到文档」。

应用检查进程的 `PATH` 和常见安装目录，例如 `~/.local/bin` 与 `/opt/homebrew/bin`。所选 CLI 使用自己的模型、服务地址和登录配置处理发送的内容，并按自身策略管理会话记录。

## 本地笔记库

笔记正文以 UTF-8 `.md` 文件自动保存到所选文件夹的 `Markdown` 子目录，文件名使用稳定的文档标识。左栏「打开笔记文件夹」可在 Finder 查看这些文件。隐藏文件 `.wenye-library.json` 保存标题、分组和模板配置。备份或搬迁时，请将整个笔记库文件夹一起复制。

升级时首次选择新的存储文件夹，旧版笔记、分组和模板会复制到新笔记库，旧库文件保留。选择已经存在的文页笔记库会直接打开它。

## 测试

完整测试包含会操作窗口和键盘的界面测试。请在独立的 macOS 测试机或虚拟机上运行。

```sh
xcodebuild -project InkDesk.xcodeproj -scheme InkDesk \
  -destination 'platform=macOS' -derivedDataPath DerivedData test
```

自动化测试可使用 `INKDESK_LIBRARY_PATH` 环境变量指定临时笔记库。

功能范围与验收项见 [需求与验收](需求与验收.md)。

## 开源许可

文页的原创代码和文档采用 [MIT 许可证](LICENSE)。保留版权和许可声明即可使用、修改和再分发，也可用于商业项目。

随应用分发的第三方组件各自适用原许可证，见[编辑器依赖声明](Sources/EditorAssets/THIRD_PARTY_NOTICES.txt)和 [swift-cmark 许可声明](Sources/ThirdParty/swift-cmark-COPYING.txt)。
