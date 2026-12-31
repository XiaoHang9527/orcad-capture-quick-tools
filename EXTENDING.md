# 扩展新的快捷操作

## 文件布局

通用包只安装 `OrCADQuickTools.tcl` 和 `OrCADWheelZoom.exe`，两者放在同一目录。工具箱本地方案可另有 `OrCADQuickTools.profile.json`，不随通用包分发。

合并后的 Tcl 是可读的明文源码。文件顶部列出各模块，正文用 BEGIN / END 标出边界。所有模块定义完毕后统一初始化。

Tcl 模块位于 `src`，辅助程序和构建脚本位于项目根目录。

| 文件 | 负责内容 |
| --- | --- |
| `src/OrCADQuickTools.core.tcl` | 公共函数、快捷操作、配置列表、菜单/帮助及初始化 |
| `src/OrCADPinNetXlsx.tcl` | XLSX 写入 |
| `src/OrCADOffPageToggle.tcl` | 跨页连接符图形替换 |
| `src/OrCADWheelZoom.tcl` | 鼠标导航控制 |
| `src/OrCADQuickLog.tcl`、`QuickDiagnostics.cs` | 共享调试开关、诊断文件写入、旧文件和失效状态清理 |
| `src/OrCADPartPreview.tcl` | 单击器件的只读参数显示、字段配置及菜单开关 |
| `src/OrCADDesignPinNetExport.tcl` | 当前 DSN 全部页面的 PIN—网络表采集与保存 |
| `src/OrCADQuickTable.tcl` | 共享虚拟列表和窗口布局 |
| `src/OrCADPartFinder.tcl` | 批量位号定位、同类器件和活动设计复核 |
| `src/OrCADQuickReports.tcl` | 文本单元格、冻结表头和筛选的 XLSX 报表 |
| `src/OrCADBomCompare.tcl` | BOM 字段映射、只读比较、差异定位与报表 |
| `QuickBomReader.cs` | 配套程序离线读取工作表和本地文本，输出有界数据 |
| `src/OrCADWorkspace.tcl` | 工具栏布局、配置导入导出及诊断摘要 |
| `src/OrCADReferencePlan.tcl` | 重排预览、确认后校验及会话内成功记录 |
| `src/OrCADNetReview.tcl` | 展平网络和跨页连接检查 |
| `src/OrCADNetNavigator.tcl` | 独立网络导航、筛选与跨页定位 |
| `src/OrCADReferenceCopy.tcl` | 框选位号、跨页累加、剪贴板回读和日志 |
| `src/OrCADToolbarIcons.tcl` | 工具栏图标及本地缓存 |
| `build_toolbar_icons.cjs` | 开发期矢量图稿和抗锯齿采样。改稿后运行 `node build_toolbar_icons.cjs`，再重新合并 Tcl。使用插件无需 Node。 |
| `src/OrCADNativeToolbar.tcl` | 原生按钮映射、注册、状态及用户设置文件读写 |
| `src/OrCADToolbarPalette.tcl` | 原生注册失败时的浮动栏、窗口定位和提示 |
| `src/OrCADToolPick.tcl` | 工具栏单次与连续选取、预选区复核、事件合并、切页和 Esc 取消 |
| `OrCADWheelZoom.cs` | 鼠标导航、原生 Signals、窗口关联及工具栏的临时 Esc 检测进程 |
| `src/OrCADShortcutSettings.tcl` | 本机快捷键覆盖、录入、冲突检查与方案导入导出 |
| `src/OrCADHelpCenter.tcl` | 帮助与设置窗口、速查与改键、搜索与筛选、功能开关、项目信息 |
| `src/OrCADQuickUpdate.tcl` | 按 Capture 版本管理启动检查、手动查询、仅下载、升级入口及窗口状态 |
| `QuickUpdate.cs` | 优先查询 Gitee 清单，必要时改查 GitHub，下载并校验通用包 |
| `QuickUpgrade.cs` | 校验发布签名、识别安装目标并启动独立升级流程 |
| `QuickBaselines.cs` | 记录发布公钥，核对当前及已知历史版本的安装文件 |
| `UpgradeDialog.cs` | 选择目标、等待程序退出、显示升级结果和备份位置，按用户选择重新启动 |
| `QuickInstall.cs` | 核对匹配的个性化方案，备份、替换及检查运行文件，失败时尝试恢复 |
| `src/OrCADQuickMenu.tcl` | 动态创建分组菜单，检查注册结果，处理操作可用性与开关状态 |

保留 `ActionDefinitions` 的字面列表格式，以便 Cadence 工具箱生成安装方案。启动时 `EffectiveActions` 按稳定的 ActionName 叠加本机绑定，未绑定项仍进入菜单和帮助。菜单、工具栏和速查表显示当前生效的按键，编辑草稿只影响改键模式的「下次启动」列。

从 v0.30.0 开始，`::OrCADQuickTools::Catalog` 通过回调把操作与菜单和工具栏关联。每行依次为稳定 ID、分组、短标题、回调。分组留空表示直接放在「快捷工具」下。新增开关时在 `::OrCADQuickTools::Checked` 提供状态。新增按钮还需在 `::QuickWorkspace::Defaults` 的显示或候选列表中加入 ID，准备对应图标。

工具栏选取、框选复制与单击预览共用 `::PartPreview::Initialize` 注册的 `_cdnOrSchViewCmdComplete` 事件。通过 `NeedsCallback` 和 `OnCommand` 分发，避免重复注册。即使关闭参数预览也需保留事件分发。工具激活时优先处理目标选取，暂停框选复制，退出后恢复原模式。跨页累加只保存位号文本，旧页面和设计标识仅用于比较。

## 扩展工具栏选取

`::QuickPick::Supports` 列出可先点工具再选目标的七项操作。新增此类操作时，先在正常的快捷键和菜单入口做目标检查，再按以下约定接入工具栏。

1. 在 `Supports` 登记工具 ID，在 `Guide` 说明支持的对象。原生栏和浮动栏通过 `::QuickToolbar::Run` 共用 `::QuickPick::Click`。允许进入选取和允许执行写入是两项检查，保留原有动作的选择条件。
2. 有有效预选区时，单击等待双击判定后执行。第二次点击同一按钮可转入连续选取，取消预选区任务。`::QuickPick::DoubleEnabled` 默认开启，通过 `::QuickPick::ToggleDouble` 写入对应 Capture 版本的 `toolbar.double`。关闭该选项后预选区单击无需等待。
3. 将 `SelectBlock` 和 `OnLButtonUp` 合并，等 Capture 完成鼠标事件后再执行。复查当前工具、页面和选择，避免使用旧选区、重叠对象或已失效的句柄。数据库写入仍由原有动作负责。不要在鼠标回调里直接修改设计。
4. `OrCADWheelZoom.exe --pick-escape <PID>` 仅在工具激活期间按需启动，检测前台所属 Capture 的 Esc。退出选取时关闭管道并取消计时器。保留再次点击当前按钮退出的路径，避免接管 Capture 的 Esc 绑定。
5. 更新 `test_tool_pick.tcl`、`test_help_center.tcl` 及工具栏测试，核对帮助中搜索「工具栏」的结果。原生 Signals 依赖鼠标悬停，不加入这组选取工具。

开发时优先修改 `src`，再执行 `build_tcl_bundle.ps1` 生成根目录的 `OrCADQuickTools.tcl`。生成文件也能直接修改，但下次构建会覆盖它：直接修改后必须同步回相应 `src` 模块。

## 新增一个快捷键

只调整单击参数预览字段时，修改 `::PartPreview::Fields` 即可，不需要增加快捷键或改 EXE。每项三个字段：中文显示名（源码用 Unicode 转义）、优先顺序的属性键列表、可选原生读取方法。通用示例为 `[list "Custom field" {User_P/N} {}]`，属性键按字面名称读取。组织专用配置请仅保存在本机，不要提交到公开仓库。构建后运行 `test_part_preview.tcl` 与双文件集成测试。不要在回调中清空日志、调用 `sReleaseAllCreatedPtrs` 或修改器件属性；不得注销共享 `_cdnOrSchViewCmdComplete` 事件，以免影响其他插件。

下面仅为结构示例，不会默认启用或新增快捷键。

### 1. 在核心模块内增加独立命名空间和函数

```tcl
namespace eval ::MyNewTool {}

proc ::MyNewTool::Enabler {} {
    # 只有原理图视图有效时才启用。实际功能可增加选择对象检查。
    return [IsSchematicViewActive]
}

proc ::MyNewTool::Run {} {
    # 在这里实现功能；写入前检查作用范围，失败时明确报错。
    puts "My new tool executed."
}
```

源代码中的中文界面文字使用 `\uXXXX` 转义，避免 Capture 16.6 默认编码差异。中文注释可放在文档中；构建脚本要求模块源码为 ASCII 文本。

### 2. 在 Defaults 中增加操作

`::OrCADQuickTools::Defaults` 在工具箱可识别的 `ActionDefinitions` 基础上合并新增操作。`Ctrl+F` 仅为批量位号定位开放，其他操作沿用保留键限制。新增无默认按键的功能时，将六字段记录放到 `Defaults` 的追加列表中。保持原有动作名称及顺序，Key 用空字符串。

| 字段 | 说明 |
| --- | --- |
| ActionName | 稳定的内部动作名称；更新函数时保持名称与绑定不变，重新装入时保留原注册 ID |
| Hotkey | 快捷键，如 Alt+F12；先确认不冲突 |
| Label | 中文功能说明，用于帮助和提示 |
| Enabler | 判断功能是否可用的函数 |
| Callback | 执行功能的函数 |
| Context | Capture 的注册上下文，现有操作使用 Schematic |

按快捷键顺序把下面的示例条目加入 `return [list ...]`，注意相邻行的续行反斜杠：

```tcl
[list "My New Tool" "Alt+F12" \
    "\u65B0\u529F\u80FD" \
    "::MyNewTool::Enabler" "::MyNewTool::Run" "Schematic"]
```

快捷键注册和帮助会自动读取此列表。若未在 `Catalog` 指定分组，新增回调会归入「其他操作」。要加入已有分组，请在 `Catalog` 对应位置添加记录，回调名称须与 `Defaults` 一致。菜单和工具栏回调都不再绑定快捷键。初始化会检查重复动作名、重复快捷键（不区分大小写）、缺失函数和字段数量。

`::QuickMenu::Install` 通过 `InsertXMLMenu` 动态创建菜单。仅在 Capture 能确认菜单项目时，`Accessories → 快捷工具` 才会隐藏。验证时要覆盖完整兼容列表和顶级菜单两条路径，避免因单个按键被占用而丢失鼠标入口。

Capture 16.6 同一会话反复注销/注册可能留下失效的快捷键。当前注册器更新函数体但保留原动作 ID 和共享菜单事件；若改动快捷键、回调名称或注册上下文，应保存设计后重启，不要用反复 `UnregisterAction` 修复。

不要占用 Alt+F4；Alt+F11 跨页引用刷新已经撤回，不应未经验证再次启用。

### 3. 如果新增独立源码模块

将文件放进 `src`，在 `build_tcl_bundle.ps1` 的 `$modules` 列表中添加它。打包脚本通过 `-ListModules` 读取模块清单。新测试需在 `package_release.ps1` 的 `$sourceNames` 中登记。新模块会嵌入同一个入口文件，不增加运行时安装文件。不要在新模块顶层执行原理图修改。

### 4. 构建、测试和打包

```powershell
.\build_tcl_bundle.ps1
.\build_wheel_zoom.ps1
.\test_tcl_bundle.ps1
.\test_wheel_zoom_native.ps1
.\test_online_upgrade.ps1
.\package_release.ps1
```

菜单、速查、改键和在线升级的双版本验证步骤见[参与更新](CONTRIBUTING.md)。涉及位号/页码、跨页替换、鼠标控制时，还应分别运行相应 Tcl 模拟测试，并在设计副本内验证。测试 Tcl 只在独立解释器中运行，禁止装入真实 Capture 的自动加载目录。

辅助程序会校验合并脚本并记录其 SHA-256。改动 Tcl 或 C# 后都要重新构建配套的 EXE。也可先合并脚本，再通过 `package_release.ps1 -RebuildMouseHelper` 重建辅助程序。

打包同时生成仅含两个运行文件的 `*-runtime.zip` 和包含说明/源码/测试的完整分享包。不要把开发源码、测试脚本或旧模块重新复制回自动加载目录。

## 在线升级

### 版本发现和下载

在线升级从 v0.33.0 开始提供。首次使用需先手动部署 v0.33.0 或更高版本。启动检查默认按 Capture 版本每天最多执行一次，可在「关于与更新」关闭。手动检查不受此开关限制。检查阶段不下载运行包。

从 v0.33.1 起，启动检查和手动检查都先查询 Gitee。只要返回有效清单，就使用该清单与本机版本比较，即使结果为同版或旧版也不再查询 GitHub。仅当 Gitee 不可达或清单无效时才尝试 GitHub。「更新说明」指向所选仓库的 `CHANGELOG.md`，不接受清单提供的任意地址或命令。

`downloads/latest.txt` 使用单行 ASCII，格式为 `OQT1 VERSION YYYY.MM.DD SHA256`。字段间用空格分隔，版本决定是否提示更新，日期对应 `OrCADQuickTools-YYYY.MM.DD-runtime.zip` 的文件名，SHA-256 对应 ZIP 本身。旧仓库缺少 `latest.txt` 时，可读取同一仓库的 `downloads/README.md` 和对应的 `.zip.sha256` 发现版本。

Gitee 的原始文件有时会返回 HTTP 302。仅允许一次 HTTPS 跳转到 `raw.giteeusercontent.com` 的相同仓库、分支及文件路径，保留版本查询参数并检查签名参数格式。其他跳转按获取失败处理。文件服务的临时链接与发布清单的数字签名分别校验。

安装包和签名分别优先从提供清单的仓库获取。若需切换到另一仓库，仍按已选清单的版本、日期和 SHA-256 校验，不能改用另一份发布记录。

「仅下载」核对大小、SHA-256 和 ZIP 里的两个运行文件。「立即升级」还必须验证 `latest.sig` 与版本记录匹配。不得将缺少签名的旧包当作可安装的新版。签名与发布流程见[构建与发布](CONTRIBUTING.md#构建与发布)。

### 保留用户配置

- 通过稳定的 ActionName 合并快捷键。保留 `ActionDefinitions` 的字面列表、初始化入口和版本声明格式。新增操作时，检查默认快捷键是否与旧方案冲突。
- 原版脚本和辅助程序必须匹配已知版本。工具箱方案必须与旧脚本内的配置一致，按校验后的本机方案重新生成适配代码。保持 `OrCADQuickTools.profile.json`、各版本本地设置和工具箱自身管理记录不变。工具箱可能显示「自定义版本」。
- 不执行旧 Tcl 或载入下载的程序集。无法识别的安装、手动改写的文件、无法迁移的方案均应拒绝覆盖。扩展已知版本清单前先核验相应版本的两个原始文件。

### 文件替换

独立窗口默认只勾选发起操作的版本。等待用户退出所选 Capture 和辅助程序，等待时允许取消。写入前再次核对安装状态，先在 `%LOCALAPPDATA%\OrCADQuickTools\backups` 按目标备份，再替换运行文件并回读。任一目标失败时尝试恢复所有已替换文件，保留备份供核对。成功后只有用户选中当前版本并确认重新打开时，才启动对应 Capture。

## 读取与写入 Capture 数据库

`::QuickToolsDbo::String` 适用于通过 CString 输出参数返回文本的 API。`Read` 适用于接收 DboState 并直接返回对象或数值的 API。两者都检查 Capture 返回的状态。

```tcl
set value [::QuickToolsDbo::String $part GetPartValue]
set ref [::QuickToolsDbo::String $part GetEffectivePropStringValue Reference]
set package [::QuickToolsDbo::Read $part GetPackage]
foreach pin [::QuickToolsDbo::Objects $part NewPinsIter NextPin delete_DboPartInstPinsIter] {
    set number [::QuickToolsDbo::String $pin GetPinNumber]
}
```

`Objects` 会释放迭代器，并在重复返回同一对象或遇到异常状态时停止。正常结束为空对象且调用成功，或者为空对象且状态为 1022。网络查询中的 1021 和 1043 只在网络查询返回空对象时才可按缺失处理。

`WriteStrings $object $method 1 ...` 会释放入参 CString，并要求写入方法返回有效状态。修改设计后仍需读回确认。批量写入先完成预检，再保存原值，以便失败时恢复。枚举返回的器件、引脚和缓存封装是 Capture 持有的对象。
