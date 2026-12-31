# OrCAD Quick Tools 安装与升级

**v0.44.0 · 2026.12.31**　适用于 Windows 上的 OrCAD Capture / Allegro Design Entry CIS 16.6 和 17.4。

[GitHub 下载安装包](https://raw.githubusercontent.com/XiaoHang9527/orcad-capture-quick-tools/main/downloads/OrCADQuickTools-2026.12.31-runtime.zip?v=0.44.0) · [Gitee 下载安装包](https://gitee.com/xiaohang_hw/orcad-capture-quick-tools/raw/main/downloads/OrCADQuickTools-2026.12.31-runtime.zip?v=0.44.0)

下载 `OrCADQuickTools-2026.12.31-runtime.zip`。两个镜像提供相同内容。压缩包根目录应只有两个文件。

| 文件 | 作用 |
| --- | --- |
| `OrCADQuickTools.tcl` | 自动加载入口，包含菜单、工具栏、快捷键和业务功能 |
| `OrCADWheelZoom.exe` | 配套辅助程序，文件版本 `0.44.0.0`，处理鼠标导航、窗口关联、表格读取和更新等 |

## 首次安装或从 v0.26.7 迁移

1. 保存原理图，退出目标版本的 Capture。备份原先的两个文件和本机配置。备份放在自动加载目录之外。
2. 在所用版本的安装目录中找到 `tools\capture\tclscripts\capAutoLoad`。可以从正在运行的 Capture 程序所在位置反查安装目录。16.6 和 17.4 各有自己的目录。
3. 将 ZIP 里的两个文件解压到该目录。保留其他插件、个人配置和 Cadence 自带文件。若有旧的独立快捷工具脚本或改名后的 Tcl 备份，请移出该目录，避免重复加载。
4. 重启 Capture，打开原理图。按 `Alt+F1` 检查窗口版本，选中一根导线按 `Alt+S` 试用网络导航。

**旧脚本有手动改动时请先停在第 1 步。** 通用安装包无法自动合并手写 Tcl。请先记录改动，使用新版的「自定义快捷键」和「功能设置」重建需要的配置。通过工具箱管理的安装请保留原方案，使用匹配新版的工具箱重新应用。不要把仓库源码、测试脚本或整份仓库 ZIP 放进自动加载目录。

## 从工具内升级

支持在线升级的版本可在 `Alt+F1 → 关于与更新` 手动检查。新版默认按 Capture 版本每天启动检查一次，可关闭。检查只获取版本信息，安装需要用户选择。

- 「仅下载」保存经过校验的 ZIP。之后按上面的手动安装步骤操作。
- 「立即升级」校验更新清单签名和安装包，默认选择发起更新的版本。核对要升级的目录，保存工作并退出所选 Capture，等待更新完成。
- 已识别的安装会保留受支持的快捷键、布局及开关设置。无法识别文件或迁移方案时会停止。可用「功能设置 → 导出配置」额外备份 `.oqtsettings`，导入时先核对差异，完成后重启。

升级程序在 `%LOCALAPPDATA%\OrCADQuickTools\backups` 按目标备份。需要恢复时，先关闭对应 Capture，再从同一份备份恢复配套的两个文件。不要混用不同版本的脚本和辅助程序。

## 核对下载

[ZIP 的 SHA-256](OrCADQuickTools-2026.12.31-runtime.zip.sha256) · [解压后两个文件的 SHA-256](OrCADQuickTools-2026.12.31-files.sha256) · [版本清单](latest.txt) · [清单签名](latest.sig)

在下载目录打开 PowerShell，执行下面的命令，将输出与 ZIP 校验文件中的第一列比对。若不一致，请重新下载。

```powershell
(Get-FileHash -LiteralPath '.\OrCADQuickTools-2026.12.31-runtime.zip' -Algorithm SHA256).Hash
```

## 常见问题

- **版本没变或找不到菜单**　确认实际启动的是哪个 Capture，核对该版本的自动加载目录，移出旧副本后完全退出再启动。顶部没有「快捷工具」时也可查看 `Accessories → 快捷工具`。
- **全设计导出提示 WriteWorkbook 参数数量错误**　在 Capture 的 Command Window 中输入 `puts [info args ::OrCADQuickTools::PinNetXlsx::WriteWorkbook]`。本版应输出 `pOutputFile pRows pTitle`。若只显示两个参数，请排查重复加载或旧入口。
- **工具栏隐藏后如何恢复**　按 `Alt+F1`，在「功能设置」中开启「显示快捷工具栏」。若只缺个别按钮，请检查「工具栏布局」并按提示重启。

[返回首页](../README.md) · [快捷操作速查](../快捷操作速查.md) · [更新记录](../CHANGELOG.md)
