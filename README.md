# OrCAD Capture Quick Tools

OrCAD Capture 原理图快捷工具集。当前版本为 **v0.26.7（2026.12.28）**，安装需要 **TCL 和 EXE 两个文件**。

[GitHub 下载安装包](https://raw.githubusercontent.com/XiaoHang9527/orcad-capture-quick-tools/main/downloads/OrCADQuickTools-2026.12.28-runtime.zip?v=0.26.7) · [Gitee 下载安装包](https://gitee.com/xiaohang_hw/orcad-capture-quick-tools/raw/main/downloads/OrCADQuickTools-2026.12.28-runtime.zip?v=0.26.7) · [校验值与安装说明](downloads/README.md) · [中文快捷操作速查](快捷操作速查.md) · [扩展指南](EXTENDING.md)

单选一根导线后按 `Alt+S`，直接在独立窗口查看器件引脚和跨页连接符。双击一行或按 Enter，即可跳转到目标页并选中对象。[更新记录](CHANGELOG.md)

作者：小航；联系方式（VX）：`XiaoHang_Sky`。工具内按 `Alt+F1` 查看中文帮助。下载目录仅保留当前安装包，Git 提交历史保留。

## 本版内容

- `Alt+F8` 重排当前页时会跳过其他页面占用的位号，并在日志中列出位号、页码和页名。当前页号段不足时，工具会在写入前停止。
- 工具的操作确认、进度、结果和常见错误提示使用中文。保留 Capture 属性原名、错误码和底层诊断信息，方便对照原理图和排查问题。导出的 Excel 表头和数据格式保持不变。
- **13 个快捷键**，注册、菜单与帮助共享同一配置表。全设计 PIN—网络导出使用 `Alt+Shift+F6`，`Alt+F6` 仍只导出所选器件。
- 全设计导出遍历当前 DSN 的所有原理图页，兼容未连接引脚的 NULL 与 1021/1043 状态。两种导出均使用工具内独立的 XLSX 写入模块，避免与旧脚本冲突。
- 跨页图形切换 **0.2.5**：补齐查库时的原生会话 Tcl 包装与预检，不删除或缓存借用会话。
- 单击器件时，日志显示位号、Value、封装、描述、物料编码、厂家和厂家型号，自动跳过空字段。公开版只有通用字段，可在本机配置自定义属性。
- 鼠标辅助程序 **0.26.2** 支持滚轮缩放、右键平移及独立导航窗口关联。鼠标移动 4 像素即可开始右键拖动。Capture 暂时忙碌时，后台只保留最新的鼠标位置。
- `Alt+F1` 帮助显示版本和仓库地址，点击「访问项目」可查看更新。

## 快捷操作

| 快捷键 / 操作 | 功能 | 范围 |
| --- | --- | --- |
| `Alt+F1` | 显示中文快捷帮助 | 原理图窗口 |
| `Alt+F2` | 在 Value 开头添加 `NC,` | 所选器件 |
| `Alt+F3` | 去掉 Value 开头的 `NC,` | 所选器件 |
| `Alt+F5` | 切换跨页符号输入/输出图形，保留网络名称 | 所选跨页符号 |
| `Alt+F6` | 导出所选器件 PIN—网络表为 XLSX | 所选器件 |
| `Alt+Shift+F6` | 导出全部器件 PIN—网络表为 XLSX | 当前 DSN 全部页 |
| `Alt+F7` | 统一标题栏 Doc，Title 同步实际页名 | 当前设计全部页 |
| `Alt+F8` | 按位置重排器件位号，跳过其他页已占用的位号 | 当前页 |
| `Alt+F9` | 使用现有 Page Number 重排全部位号 | 当前设计全部页 |
| `Alt+F10` | 重置 Page Number / Page Count，不改位号 | 当前设计全部页 |
| `Alt+R` | 修正新增器件位号到当前页号段，其他器件不动 | 所选器件 |
| `Alt+S` | 独立网络导航，查看引脚及跨页连接符 | 单选一根导线 |
| `Alt+Shift+S` | 通过右键菜单调用 Capture 的 Signals | 单选一根导线，鼠标停在该导线上 |
| 直接滚动鼠标滚轮 | 上滚放大、下滚缩小，无需 Ctrl | 可见绘图区 |
| 按住右键拖动 | 画布跟随鼠标平移，松开停止 | 可见绘图区 |
| 单击器件本体 | 在 Command Window / Session Log 显示参数 | 单个器件 |

菜单入口：`Accessories → 快捷工具`，包括鼠标导航和单击器件参数预览两个开关。开关状态会记住。

`Alt+Shift+F6` 与 `Shift+Alt+F6` 是同一组合。此前 `Ctrl+Alt+F6` 执行后出现过全屏十字光标；用户确认单按 F6 可恢复。新组合是否仍连带触发原生光标切换尚待实机确认，也可通过菜单执行。工具不自动发送 F6 或强制改变光标偏好。

`Alt+F4` 不属于本工具，`Alt+F11` 跨页引用刷新已撤回。BOM 自动过滤、BOM/库属性同步、全网络单节点检查不是本版功能。

## 安装与更新

1. 保存工程、关闭 Capture，备份旧工具和本机自定义配置。
2. 下载上方 ZIP，仅将 `OrCADQuickTools.tcl` 和 `OrCADWheelZoom.exe` 放入同一 `tools\capture\tclscripts\capAutoLoad` 目录。**17.4 必须使用实际运行的 17.4 安装目录，不要误放到另一版本路径。**
3. 将本工具旧的独立模块、重命名备份移出自动加载目录；不要删除 Capture 自带脚本。不要把 `src/source`、`test_*.tcl` 或开发分享包整体复制进去。
4. 同时更新两文件后重启 Capture，打开原理图，按 `Alt+F1` 核对新快捷键。
5. 组织专用字段和自定义绑定请自行迁移到本机源码后重新构建，不要将私有配置提交到公开仓库。

辅助程序负责鼠标增强和导航窗口关联。升级时请配套替换 TCL 与 EXE，重启 Capture 后按 `Alt+F1` 核对版本。

同一会话重载 Tcl 会保留已注册动作，避免重复注册导致失效；改变绑定或修正混合版本后须重启，不依赖热加载清除旧状态。默认绑定可在 `::OrCADQuickTools::ActionDefinitions` 修改；不要全局替换所有文字。

## 使用与限制

### PIN—网络表

`Alt+F6` 导出选中器件，`Alt+Shift+F6` 无需选择即可读取当前一个 DSN 的全部页。生成标准 XLSX，WPS/Excel 均可打开，**无需安装 Microsoft Excel**，不调用 Office 自动化。

器件信息按区块显示一次，明细为 Pin Number / Pin Name / Net Name / Connection。引脚自然排序为 `1、2、3…10、11`，字母数字引脚为 `A2 < A10`。全设计导出按 schematic／page、位号自然排序，独立放置单元分组，避免同位号单元误合并。

保留 NC 器件及未连接引脚，未连接项标红；无引脚单元在完成统计中单列，不生成假引脚行。表中 Parts 是实际有引脚的分组数。读取与导出不修改原理图，不生成网表、不切换页面或改选择。

范围仅为当前 DSN，不合并多个 DSN，不展平重复层级 occurrence；检测到重复层级或无法核验时停止，不能把定义页冒充完整实例数据。真实读取异常停止，不保存不完整采集结果。大设计会增加临时内存与等待时间，取消保存不会遍历设计。

### 页码与位号

- 新增器件修正：第 3 页已有 R301/R302，误编号 R3002 可用 Alt+R 续编到空号。
- Alt+F8/F9 按从左到右、从上到下规划，每页、每种前缀独立编号：第 3 页 R301–R399，第 23 页 Q2301–Q2399；同页同前缀最多 99 个，多单元器件保持共用位号。
- `Alt+F8` 会检查其他页的器件实例和层次实例位号。假如第 4 页占用 TP309，第 3 页排到 TP308 后会继续分配 TP310。跨页多单元器件按同一组处理，各单元仍同步更新。`Alt+F9` 允许重新分配参与全设计重排的位号。
- 预览时，Command Window 和可用的 Session Log 会逐个列出实际跳过的位号、占用页码和页名。重排确认、完成和常见报错使用中文。取消或号段不足时不会写入任何位号。
- 确认是单单元的未编号器件（如 `R?`）会参与编号。无法核验封装的未编号器件，以及带自定义字母后缀的单单元位号（如 `TP1A`），会保留并列出原因。发现重号或多单元归属冲突时，操作在写入前中止。
- 同时重置页码与位号：**Alt+F10 → 检查页码 → Alt+F9 → 检查位号**。
- 页名自然排序支持 P2 < P10、2 < 10，无数字按名称排序，不等于读取项目树任意手工排序。Title 不代替实际 Page Name，位号号段以 Page Number 为准。
- Alt+F7 处理标题栏 Doc 和 Title；其他自定义标题栏字段需要适配，不重命名工程或页面。

位号重排可能影响 PCB、ECO 及外部网表，首次请用工程副本验证。修改有校验和失败恢复，但不保证损坏设计可恢复。

### 跨页符号与独立网络导航

Alt+F5 须选符号本体，不是名称文字。支持 `OFFPAGELEFT-L ↔ OFFPAGELEFT-R`、`OFFPAGELEFT/L ↔ OFFPAGELEFT/R`；不增加任意自定义符号配对。只切换图形，保留网络名称/连接点，不修改引脚电气类型或刷新跨页引用页码。失败恢复提示仍保留；恢复失败时勿保存测试副本，应重开备份。

选中一根普通导线，按 `Alt+S` 或从 `Accessories > 快捷工具` 打开独立网络导航。鼠标可以移离导线。

如需 Capture 的 Signals，请把鼠标停在单选的导线上，按 `Alt+Shift+S`。辅助程序会打开右键菜单并选择 Signals，菜单可能短暂显示。

窗口默认位于 Capture 所在屏幕的右下角。用「全部」「器件引脚」「网络」切换列表。「网络」显示跨页连接符，缺少跨页符时提供该页导线定位点。用方向键选行，双击或按 Enter 定位并缩放，Esc 关闭。切换工程或修改连接后，请重新选线查询。

查询范围为同一原理图中的单根导线网络，按页码、位号和引脚号自然排序。总线和重复使用的层次原理图请使用 Capture 原生 Signals。

### 单击参数与鼠标导航

参数预览只在单击完成后读取当前单个器件，无轮询、额外进程或设计写入。同一器件参数不变时不重复输出。物料编码读取 `Part Number` 或 `Part_Number`。厂家型号按顺序读取 `Manufacturer P/N`、`ManuFacturer P/N`、`MPN`、`Manufacturer Part Number` 等属性，显示第一个非空值。字段和别名位于 `src/OrCADPartPreview.tcl` 的 `::PartPreview::Fields`，可按扩展指南在本机添加自定义项。公开版不包含组织专用属性键。

鼠标增强只作用于真实可见绘图区；项目树、表格、弹窗、其他软件及有修饰键时保留原操作。返回 Capture 绘图区无需先左键激活。平移受原生滚动范围限制，整页显示时可能无空间。

右键单击仍由原生输入回放，拖动不走该回放路径。新输入、切窗、弹窗会取消不安全的待处理操作。组件心跳异常时有限频恢复：至少间隔 10 秒、每分钟最多 3 次；手动关闭不会自动重开。不重启 Capture。

## 兼容性与错误排查

Capture 16.6 已实测独立窗口跨页导航与窗口关联。16.6 和 17.4 随附的 Tcl/Tk 均完成模拟测试，17.4 的真实工程导航待验证。

17.4 曾报告全设计导出报错：

```text
wrong # args: should be "::OrCADQuickTools::PinNetXlsx::WriteWorkbook pOutputFile pRows"
```

已在独立 Tcl 中复现：新版调用传三个参数，但运行时加载了只收两个参数的旧写入函数。它发生在写文件之前，不是 Excel 缺失或本次网络查询失败。具体哪个文件覆盖需检查该电脑的加载路径。

从 v0.26.3 起，所选器件和全设计导出都使用独立的写入模块。旧版独立脚本即使后加载，也不会覆盖新版的工作簿和表格生成函数。若仍看到上述错误，可在 Capture Command Window 检查实际加载的版本与写入函数。

```tcl
puts $::QuickToolsHelp::ToolsVersion
puts [info args ::OrCADQuickTools::PinNetXlsx::WriteWorkbook]
```

本版应输出 `0.26.7` 和 `pOutputFile pRows pTitle`。如果命令不存在或版本不符，请检查当前 Capture 的自动加载目录，移出重复的旧版工具副本，完整更新后重启。仅删除第三个参数可能导致全设计表标题错误、同位号的不同单元被合并。

| 问题 | 诊断位置 |
| --- | --- |
| 全设计导出、标题栏、页码/位号 | Capture Command Window |
| 所选器件导出失败 | `%TEMP%\OrCADPinNetExport.log` |
| 跨页图形替换 | `%TEMP%\OrCADOffPageToggle.log` |
| 鼠标导航 | `%TEMP%\OrCADWheelZoom-<PID>.log` 和 `OrCADWheelZoom-<PID>-controller.log` |
| 右键菜单 Signals | %TEMP%\OrCADSignalsNavigation.log 和 %TEMP%\OrCADSignalsNavigation-native.log |
| 独立网络导航 | Capture 命令窗口的「网络导航」提示，窗口关联日志 `%TEMP%\OrCADNetNavigator.log` |

反馈请提供软件版本、步骤、预期/实际结果及脱敏日志，不公开工程、BOM、截图或专用物料信息。

## 资源占用与开发

独立网络查询按快捷键触发。首次使用右键菜单 Signals 时启动辅助进程，后续调用复用该进程，关闭 Capture 后退出。窗口需要额外关联时，辅助程序处理完即退出。鼠标增强使用常驻辅助程序，可在快捷工具菜单关闭。

源码分七个 Tcl 模块，运行时不依赖独立源码文件：

- `build_tcl_bundle.ps1`：生成合并 TCL；`build_wheel_zoom.ps1`：编译 C# 辅助程序。
- `test_*.tcl`：各模块隔离模拟；`test_tcl_bundle.ps1`：双文件加载及真实 XLSX 包结构。
- `test_wheel_zoom_native.ps1`：x86/x64 策略及 ABI；可选只读监听生命周期、Signals 服务动作替身测试。
- `package_release.ps1`：生成安装 ZIP 和开发包；默认保留现有 EXE，修改 C# 后先编译。
- [扩展指南](EXTENDING.md)、[参与更新](CONTRIBUTING.md)、[更新记录](CHANGELOG.md)。

禁止把模拟测试加载进真实 Capture。仓库当前下载仅留最新版；本机备份、开发测试产物及提交历史不因清理下载而删除。

