# OrCAD Quick Tools · OrCAD 原理图快捷工具

在 OrCAD Capture 里按位号找器件、沿网络跨页跳转、对照 BOM 查差异，也可以批量重排位号和导出引脚网络表。工具直接集成到 Capture 的菜单和工具栏，支持自定义快捷键。

**v0.41.0 · 2026.12.30**　Windows · 面向 Capture / Allegro Design Entry CIS 16.6 和 17.4

**[从 Gitee 下载安装包](https://gitee.com/xiaohang_hw/orcad-capture-quick-tools/raw/main/downloads/OrCADQuickTools-2026.12.30-runtime.zip?v=0.41.0)**　·　**[从 GitHub 下载安装包](https://raw.githubusercontent.com/XiaoHang9527/orcad-capture-quick-tools/main/downloads/OrCADQuickTools-2026.12.30-runtime.zip?v=0.41.0)**

[安装与校验](downloads/README.md) · [快捷操作速查](快捷操作速查.md) · [更新记录](CHANGELOG.md)

## 第一次使用

1. 保存设计，退出要安装的 Capture。下载上方 `runtime.zip`，将原有工具和个人配置备份到自动加载目录之外。
2. 解压后，把 **`OrCADQuickTools.tcl` 和 `OrCADWheelZoom.exe` 两个文件一起**放进该版本安装目录下的 `tools\capture\tclscripts\capAutoLoad`。多版本共存时分别安装。
3. 重启 Capture，打开原理图，按 `Alt+F1`。右上角应显示 **v0.41.0**。也可以从顶部「快捷工具」打开「帮助与设置」。若当前环境无法创建顶级菜单，请查看 `Accessories → 快捷工具`。

从公开版 v0.26.7 升级，请先按上面步骤手动更新一次。已有「关于与更新」的版本可在那里检查更新。**如果旧脚本改过代码或预览字段，请先看[迁移说明](downloads/README.md)，避免覆盖本机改动。**

## 从一份 BOM 找回图纸上的器件

以下截图来自 v0.41.0 的实际窗口，图中的位号、网络和表格均为模拟示例。

### 粘贴位号，跨页定位

在绘图区按 **`Ctrl+F`**，粘贴 Excel 中的一列位号，或输入 `R201, R202, U201, C1001`。按 `Enter` 查找，`Shift+Enter` 换行。双击结果即可定位，想批量处理时点「选中该页」。

![批量位号定位示例，8 个位号分布在两页，可逐个跳转或选中该页](docs/images/locator.png)

反过来从图纸整理位号时，按 `Alt+Shift+R` 再框选，每次复制本次结果。要跨页合并多次选择，用 `Alt+Shift+A`。结果写入剪贴板并在日志显示，再按同一快捷键退出。

### 沿一条网络查连接点

选中一根导线、一个跨页符或一个引脚，按 **`Alt+S`**。这里的 `DATA[0]` 跨了两页。输入 `R1901` 可以直接找到另一页的电阻，也可以按「引脚」或「网络」筛选。双击或回车跳转，`F3` 和 `Shift+F3` 逐项查看。

![网络导航列出 DATA[0] 的引脚、导线、跨页符和所在页面](docs/images/network.png)

习惯用原生 **Signals** 时，单选导线，鼠标停在该线上按 `Alt+Shift+S`。这个入口调用 Capture 右键菜单，可能短暂显示菜单。

### 把表格和原理图放在一起核对

打开「快捷工具 → 设计检查 → BOM 对比」。导入 XLSX、CSV、TSV，或从 Excel 连同表头复制并粘贴。确认位号列和至少一个比较字段，例如 Value 或封装。下图中，`C1001` 的封装不一致，`C1002` 仅在 BOM 中出现，`R1003` 仅在图纸中出现。

![BOM 对比窗口，显示原理图值、BOM 值、来源行和差异原因](docs/images/bom.png)

对比只读。可双击有对应器件的行定位，或导出当前列表。外部表格更改后请重新导入。公式、重复位号和多单元器件需要人工核对。

「设计检查 → 全设计网络检查」还可按物理网络统计器件引脚，排查单引脚网络、跨页符和近似网名。测试点和有意预留的网络需要结合设计判断，检查结果可与 Capture DRC 一起使用。

## 把常用操作放在手边

`Alt+F1` 打开快捷操作速查，可按名称、说明或组合键搜索。点击右侧快捷键进入编辑，保存后重启 Capture 生效。若 `Ctrl+F` 与原有查找习惯冲突，可以为「批量位号定位」换键或取消绑定。

| 快捷操作 | 功能设置 | 工具栏布局 |
| --- | --- | --- |
| [![20 项操作和快捷键](docs/images/shortcuts.png)](docs/images/shortcuts.png) | [![鼠标导航和单击预览开关](docs/images/settings.png)](docs/images/settings.png) | [![勾选按钮并调整顺序](docs/images/layout.png)](docs/images/layout.png) |
| 查找功能，修改按键 | 管理交互，导入导出配置 | 单击勾选，上移或下移 |

- **工具栏**　在「功能设置 → 工具栏布局」中勾选要显示的按钮，点「保存布局」。隐藏按钮仍可用快捷键。浮动栏立即刷新，已加载的原生栏重启 Capture 后更新。
- **先点工具再选目标**　NC 标记、跨页符换向、修正位号、所选引脚表、同类器件和网络导航支持这种操作。开启连续操作后，双击图标可依次选择目标，再点图标或按 `Esc` 退出。
- **鼠标与参数**　开启鼠标导航后，在绘图区直接滚轮缩放，按住右键拖动画布。开启单击预览后，选中器件即可在日志窗口查看参数和厂家型号。

## 编辑与导出速查

| 要完成的事 | 默认快捷键 | 作用范围 |
| --- | --- | --- |
| 添加或移除 `NC,` | `Alt+F2` / `Alt+F3` | 选中器件的 Value 前缀 |
| 切换跨页符输入、输出图形 | `Alt+F5` | 选中受支持的符号本体，保留网络名和连接点 |
| 导出引脚网络表 | `Alt+F6` / `Alt+Shift+F6` | 所选器件 / 当前 DSN 全部页面，输出 XLSX |
| 同步标题栏 | `Alt+F7` | 统一项目名，按各页实际页名更新标题 |
| 修正新增器件位号 | `Alt+R` | 只处理选中器件，使用当前页号段 |
| 重排当前页 | `Alt+F8` | 跳过其他页占用的位号，日志列出占用页 |
| 重排全部页 | `Alt+F9` | 按现有 Page Number 分配位号，保留页码 |
| 重置页码和总页数 | `Alt+F10` | 按实际页名自然排序，支持 P2、P10、纯数字及无数字页名 |

**同时调整页码和位号时，先 `Alt+F10`，核对页码，再 `Alt+F9`。** 重排预览中的筛选只改变显示范围。确认前可导出完整映射，确认后可从「位号管理 → 最近位号重排记录」再次查看。

修改图纸前请备份，首次使用建议在副本上试运行。编辑后请检查结果并手动按 `Ctrl+S` 保存。有的环境需要切换视图后才显示页签星号。若提示恢复不完整，请勿保存，从备份重新打开。

全设计引脚表按器件单元分组，保留未连接引脚，无需安装 Excel。全设计范围限当前 DSN，遇到无法核实的重复层级实例会停止，避免导出不完整数据。

## 升级、兼容性与反馈

- 在 `Alt+F1 → 关于与更新` 中选择「检查更新」。本版优先访问 Gitee，获取失败或清单无效时尝试 GitHub。可关闭启动检查，也可选择「仅下载」。[升级与恢复步骤](downloads/README.md)
- 已使用 16.6 和 17.4 随附的 Tcl/Tk 及数据库示例副本进行回归。不同补丁版本、操作系统缩放、其他插件和快捷键冲突仍可能影响实际操作。
- [GitHub 反馈](https://github.com/XiaoHang9527/orcad-capture-quick-tools/issues) · [Gitee 反馈](https://gitee.com/xiaohang_hw/orcad-capture-quick-tools/issues)　请提供软件版本、操作步骤和脱敏截图，避免上传工程和原始 BOM。

[开发与验证](CONTRIBUTING.md) · [模块扩展](EXTENDING.md) · [GitHub 仓库](https://github.com/XiaoHang9527/orcad-capture-quick-tools) · [Gitee 仓库](https://gitee.com/xiaohang_hw/orcad-capture-quick-tools)

作者　小航　·　VX　`XiaoHang_Sky`
