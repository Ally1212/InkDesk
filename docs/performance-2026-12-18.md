# 文页性能前后对比

## 实测结果

同一台 Apple M3 Pro、macOS 27.3、Xcode 27.3。基线为 `ea87fa45317c4eb5bec09852805467874c03b87d` 加任务开始前工作区已有的修改。使用生成的临时笔记库和相同输入。耗时取中位数，每项 8 次，ZIP 每项 6 次。表中的客户端组件基准与完整应用的桌面用例独立运行。

| 测量项 | 优化前 | 优化后 | 耗时变化 |
| --- | ---: | ---: | ---: |
| 打开笔记库并读完 2,000 篇 Markdown | 131.00 ms | 75.71 ms | −42.2% |
| 同一侧栏列表连续读取 100 次 | 72.82 ms | 0.74 ms | −99.0% |
| 同一个正文查询连续读取 10 次，含首次全文搜索 | 1,316.24 ms | 137.37 ms | −89.6% |
| 准备 2,000 篇分组的对话上下文标签与范围 | 1.04 ms | 0.20 ms | −80.4% |
| 准备并生成 2,000 篇分组的完整对话原文 | 1.24 ms | 0.58 ms | −52.9% |
| 修改正文并保存 Markdown 和索引 | 6.44 ms | 5.49 ms | −14.8% |
| 导出 800 篇同名文档为 ZIP | 491.62 ms | 186.04 ms | −62.2% |
| WebKit 首次呈现 40 段和公式，并确认 KaTeX 字体加载 | 168.74 ms | 174.34 ms | +3.3% |

侧栏与搜索两行衡量同一数据、同一查询在连续刷新时的工作量。输入新查询时仍会做一次完整的本地匹配。保存耗时区间有重叠，14.8% 是这组样本的中位数变化。WebKit 的前后样本区间重叠，未验证编辑器首屏提速。测试未测量整个应用的冷启动、常驻内存或真实 Agent 服务响应时间。

| 产物 | 优化前 | 优化后 | 变化 |
| --- | ---: | ---: | ---: |
| Universal Release 应用内文件总大小 | 13,972,655 字节 | 13,153,552 字节 | −5.9% |
| 编辑器资源 | 4,404,152 字节 | 3,542,416 字节 | −19.6% |
| KaTeX 字体文件 | 60 | 20 | −40 个同字体的重复编码 |

## 改动

- 同一分组复用列表排序和最近查询结果。修改、导入、删除和调整分组后会重新计算。侧栏普通文档摘要只读取首个非空行。
- 读取笔记库时复用 Markdown 目录路径。macOS 15 及以上单次校验 UTF-8，macOS 14 保留原有严格校验。保存仍以原子写入提交，并检查磁盘外部修改。
- Agent 侧栏按需生成预览和问答的完整 Markdown，保留文档顺序、发送范围和原文字节。
- ZIP 只创建所需目录，记住已用的重名序号，保留原文件内容、命名结果和归档结构。
- 编辑器只打包原先启用的 Milkdown 功能，去掉已禁用的内置 AI、顶部工具栏及其样式。保留客户端的四种本机 Agent、代码语言和公式。保留 KaTeX WOFF2 字体，移除重复的 WOFF、TTF 和已退出项目的 swift-cmark 许可证文件。

## 验证

- 85 项 XCTest 单元和集成用例通过。覆盖真实 WebKit 编辑与写回、UTF-8 字节保真、保存冲突、缓存失效、灵感、ZIP 和四种本机 Agent 的替身进程。
- 8 项 Node 编辑器测试通过。JavaScript 和 Shell 语法检查、`git diff --check` 通过。
- 10 项桌面用例中，5 项首轮通过，灵感编辑、取消删除、移到废纸篓和重启后的空状态在定向复跑通过，共 6 项通过。下表 4 项未通过，均在基线的同一断点复现。结果位于 `build/performance/final.xcresult`、`baseline-ui.xcresult` 和 `retry-ui.xcresult`。
- Release 构建和本地代码签名检查通过，包含 arm64 与 x86_64。运行时实测为 arm64，没有在 Intel Mac 或 macOS 14 设备上运行。
- 本次产物保存在工作区。所有测试使用临时笔记库。

| 未通过的桌面用例 | 基线和优化版的共同断点 |
| --- | --- |
| 文档缩放命令保留选中的笔记 | 快捷键操作后，XCUITest 未找到设置里的文档缩放控件 |
| 设置中侧栏和正文缩放互相独立 | XCUITest 未找到设置里的侧栏缩放控件 |
| 悬停灵感入口并点击开始写作 | XCUITest 无法为悬停后出现的滚动区域找到点击坐标 |
| 对选中文字发起 Agent 对话 | 选区预览阶段通过，XCUITest 在向输入框输入时未获得键盘焦点 |

## 复测

[基准源码](../Benchmarks/Performance.swift)和[运行脚本](../Benchmarks/run.sh)使用 Release 编辑器资产及 `swiftc -O`。本次两个版本的逐次结果位于 `build/performance/before-final.*.tsv` 和 `build/performance/after-final.*.tsv`。基线源码与工作区原始差异位于 `build/performance/baseline-src` 和 `build/performance/base.patch`。

```sh
bash Benchmarks/run.sh BASE_SOURCE BASE_APP build/performance/before
bash Benchmarks/run.sh OPTIMIZED_SOURCE OPTIMIZED_APP build/performance/after
```
