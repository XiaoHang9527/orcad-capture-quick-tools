# 参与更新

欢迎通过 Issue 记录问题或提出新功能建议。

提交问题时建议包含：

- OrCAD Capture 的具体版本；
- 操作步骤和使用的快捷键；
- 预期结果与实际结果；
- Capture Command Window 中的相关输出；
- 已脱敏的截图或最小示例工程。

提交代码前，按涉及的功能运行测试：

- `test_page_auto_annotate.tcl`：页码、位号、中文帮助与菜单。
- `test_offpage_toggle.tcl`：跨页符号替换及失败恢复，首次与连续快捷操作无说明弹窗，真实失败仍有错误提示。
- `test_offpage_session.tcl`：会话包装、库查找与替换前预检失败保护。
- `test_part_preview.tcl`：原生点击事件、通用自定义字段、去重、开关及资源释放。
- `test_reference_copy.tcl` 使用模拟选区和剪贴板检查覆盖、跨页累加、重复事件、切换设计、剪贴板错误及单击预览共存。请在独立 tclsh 中运行。
- `test_design_pin_net.tcl`：全设计页面/器件/引脚、未连接状态、自然排序和读取失败保护。
- `test_wheel_zoom.tcl`：鼠标组件启动、回执、心跳、偏好与关闭，成功开关不弹说明，启动失败仍提示。
- `test_quick_log.tcl` 在独立临时目录调用配套 EXE，检查脱敏、调试开关持久化、按字节限额、后台清理和手动清理。请先构建配套的两个运行文件。`test_wheel_zoom_native.ps1` 同时运行 `test_quick_diagnostics.cs`，覆盖双架构的旧日志预算、占用保护及过期处理。
- `test_signals_navigation.tcl` 检查 Alt+Shift+S 调用原生 Signals 时的选线条件、中文错误提示和辅助程序回执。
- `test_net_navigator.tcl` 检查网络归属、自然排序、筛选、跨页定位和过期结果保护。
- `test_wheel_zoom_native.ps1` 检查 x86/x64 鼠标导航策略、消息编码和结构布局，并运行 `test_quick_update.cs` 检查 C# 更新逻辑。
- `test_online_upgrade.ps1` 在隔离环境检查升级流程。`test_quick_install.cs` 用临时文件检查安装和恢复。`test_upgrade_dialog.cs` 通过隐藏的 WinForms 窗口和模拟回调检查选择、等待、取消、写入时关闭保护及重启。
- `test_tcl_bundle.ps1`：在双文件隔离目录中实际加载合并 Tcl，检查注册/菜单/帮助、扩展冲突、重复加载、单次自动启动和 XLSX 文件内容。

Tcl 测试使用 Capture 安装附带的独立解释器，在源码目录运行。不要在 Capture 中执行模拟测试，也不要将测试脚本放进 `capAutoLoad`。

- `test_native_toolbar.tcl` 和 `test_toolbar_icons.tcl` 检查原生记录、图标缓存、回调、显隐偏好和重复加载。
- `test_toolbar_palette.tcl` 和 `test_dialog_placement.tcl` 检查浮动栏、帮助和设置的多屏定位、标题栏窗口取消和系统对话框父窗口。设置环境变量 `ORCAD_TEST_TOOLBAR_TK=1` 可让图标测试校验 Tk 像素和透明度。
- `test_custom_keys.tcl` 模拟多次启动、冲突和异常配置。`test_shortcut_dialog.tcl` 使用两版真实 Tk 控件，在隐藏窗口内检查录入、恢复、保存与重开。原生停靠和快捷键路由还需在 Capture 界面验证。
- `test_quick_menu.tcl` 模拟 Capture 菜单接口，覆盖分组、回调、重复加载和回退路径。`test_help_center.tcl` 检查统一窗口的页签、速查、改键与筛选。
- `test_toolbar_settings.tcl` 检查工具栏显隐与设置窗口共存。`test_quick_update.tcl` 检查启动提醒、手动检查、下载和升级入口的状态。
- `test_tool_pick.tcl` 在真实 Tk 按钮和模拟 Capture 选区中检查七项操作、预选区、单击与双击、事件去重、换页取消、Esc、累加列表保留和设置持久化。

- `test_part_finder.tcl` 使用独立模拟设计和模拟剪贴板，检查位号解析、复用拦截、跨页定位、选区回读、恢复、条件匹配及一万行列表。

## v0.40.0 BOM 和数据库回归

运行 `test_bom_compare.tcl` 和 `test_bom_reader.ps1`。使用模拟器件、独立生成的表格和模拟剪贴板，检查文本前导零、重复位号、单侧记录、手动选列、公式、输入文件保护和陈旧定位。另用独立表格软件检查筛选后导出值和行数。

有两个 Cadence 环境时，在 PowerShell 运行 `.\test_cadence_sample.ps1 -CadenceRoots @($root16,$root17)`。变量指向各版本安装根目录。可用 `-RuntimeDirectory` 指向要验证的双文件目录。测试在独立进程内使用 Cadence 标准 DboTclWriteBasic 接口读取官方示例副本，禁用位号写入并在预览处取消。每次比对示例及副本的 SHA-256。测试依赖随附示例的特定内容，其他安装介质的样例可能不同。该项不会启动 Capture 图形界面。

在获准的工程副本中补测实际的选择、跨页定位、快捷键冲突、工具栏显隐与多屏布局。不要用生产设计验证写操作。

## v0.38.0 配置与布局验收

运行 `test_workspace.tcl` 检查按钮排序、浮动栏重建、导出字段、配置预览、确认后冲突、失败恢复和脱敏诊断。复核原生栏在重启后使用新布局。两版间迁移时确认共享开关提示，预览属性方案不得被覆盖。

## v0.37.0 重排预览验收

`test_reference_plan.tcl` 覆盖模态确认、取消、关窗、无变化、跨页单元和过滤后导出全量映射。`test_page_auto_annotate.tcl` 仿真确认间隙的位号及页码变化，必须拒绝旧计划。真实验证只在获准使用的副本上进行。保留重排前后映射，检查跨页封装、占用跳过、原位号恢复及重开后结果。

## v0.42.0 物理网络检查验收

`test_net_review.tcl` 使用十个物理网络的模拟设计。实机使用工程副本，分别验证一只电源符号加一只器件引脚、多页同网、同名孤立网、重复单元、TP、不连接标记及没有目标页的跨页符。用网表对照物理引脚数，核对隐藏引脚和未核实提示。只改变过滤与选区，确认导出的工作簿不含被忽略项。

同一页放置两个同名跨页符，另一页放一个同名跨页符。「同页重名」应显示前两个，逐行双击应分别选中对应符号。删除其中一个后旧结果应拒绝定位，重新检查后该组消失。符号名忽略大小写和首尾空格。总线符号只参与名称检查。切换页面时观察窗口是否保持在前，核对底部未完整显示的行不会跳到相邻项。

## v0.35.0 网络导航验收

双版本分别用导线、跨页符及能单独选中的单线引脚打开网络。核对大网络筛选、清空、复制、最近记录、同名隔离、跨页定位和多屏位置。通过状态栏和真实选区区分精确引脚和器件回退。关闭窗口后确认原生 Signals 操作不受影响。

## v0.34.0 器件查找验收

在 16.6 和 17.4 的测试设计副本上分别粘贴当前页、异页、重复和不存在的位号，核对选区、缩放、缺失清单和原理图未被修改。选择同值不同封装及不同型号的样本，验证组合条件和当前页范围。切换到另一设计后，旧窗口应拒绝跳转。小屏下展开、收起条件，验证工具栏与自定义按键。

## v0.40.9 原理图修改与保存重开验证

用 `test_page_auto_annotate.tcl` 验证原生页签刷新命令缺失、可用和执行失败三种情况。修改不得排队切换视图，重复操作不得额外重绘。两个数据库测试套件共用 `verify_edit_view.tcl` 模拟编辑器，检查八个写入操作均未调用项目管理器或重开页面，并限制每次成功修改只发出一次原位重绘。

执行 `./test_edit_persistence.ps1 -CadenceRoots @($root16,$root17)`。只在校验通过的 TUTOR2、CMOSCPU、bench_allegro 临时副本上运行 Alt+R、Alt+F5、Alt+F7、Alt+F8、Alt+F9、Alt+F10 的处理逻辑。按原生数据库标志和文件哈希区分未保存退出、保存和新进程重开。逐页检查实例与层次实例位号、跨页符号和连接点、Doc、Title、页码与总页数。每版含 31 个测试阶段（含 4 个样例准备阶段）。

位号回归在 TUTOR2 临时副本中为 BT1 预先写入非空 ID，重开后检查 BT101 保留该值。逐个核对数据库对象编号、单元、自定义 ID、Value 与 PCB Footprint。在 bench_allegro 中先核对其他页占用 C101 至 C136，再验证 Alt+R 和 Alt+F8 均将 A 页 C1 改为 C137，且其他页未变。

手工复核时先打开干净的样例副本，执行操作，核对页签 `*`、保存后的标记和重开结果。再测试取消、重复操作、已存在其他未保存编辑，以及修改后切换页签。跨多页时，在项目管理器选中 `.DSN` 后按 `Ctrl+S`。

在 TUTOR2 样例副本上选中 BT1，依次执行 `Alt+F2`、`Alt+F3`、`Alt+R`、`Alt+F2`。逐次检查活动窗口、页面及选区保持不变。命令记录里不应出现 `ui::PMActivate` 或 `OPage`。保存前核对文件哈希未变，用 `Ctrl+S` 保存，重复添加 NC 并确认没有再次登记修改。关闭后用独立进程重开，检查 BT101 的 Value 为 `NC,9V`，并比对其余 37 个单元。不要在定时器中跨保存复用器件句柄。分别检查原生待保存状态和星号，16.6 和 17.4 的星号都可能延迟。

执行 `./test_nc_persistence.ps1 -CadenceRoots @($root16,$root17)`。该测试只修改校验通过的官方 TUTOR2 和 bench_allegro 样例的临时副本。每个样例使用独立进程验证添加、移除、重复操作、不保存退出和保存重开。用 `-RuntimeDirectory` 可指定待测的运行文件目录。测试不替快捷工具标记页面，只在模拟用户保存时调用 `SaveDesign`。实机另需检查页面星号、工具栏操作和 `Ctrl+S`。

## v0.43.0 工具栏、菜单、帮助窗口与更新验收

在项目根目录运行以下 PowerShell 命令，先把两个示例路径改为本机 Capture 16.6 和 17.4 配套的 `tclsh.exe`，分别使用 Tcl/Tk 8.4 和 8.6。

```powershell
$engines = @(
    'C:\Cadence\Cadence_SPB_16.6\tools\tcl84\bin\tclsh.exe',
    'C:\Cadence\SPB_17.4\tcltk\bin\tclsh.exe'
)
.\build_tcl_bundle.ps1
.\build_wheel_zoom.ps1
foreach ($engine in $engines) {
    foreach ($test in 'test_quick_menu.tcl','test_help_center.tcl','test_custom_keys.tcl',
                      'test_shortcut_dialog.tcl','test_dialog_placement.tcl',
                      'test_native_toolbar.tcl','test_toolbar_palette.tcl','test_tool_pick.tcl',
                      'test_reference_copy.tcl','test_part_preview.tcl',
                      'test_toolbar_settings.tcl','test_quick_log.tcl','test_quick_update.tcl') {
        $driver = 'puts [info patchlevel]; if {[catch {source ' + $test + '} reason]} {puts stderr $::errorInfo; exit 1}; exit 0'
        $result = $driver | & $engine
        if ($LASTEXITCODE -ne 0 -or -not ($result -match '^PASS')) { throw "$engine $test" }
        $result
    }
}
.\test_tcl_bundle.ps1 -Tclsh $engines
.\test_wheel_zoom_native.ps1
.\test_online_upgrade.ps1
```

离线测试完成后，在两版 Capture 中分别核对以下操作，记录版本、当前视图和结果。

1. 从起始页切换到工程管理器和原理图副本，检查「快捷工具」只在顶栏出现一次，确认 `Accessories` 中没有同名入口，核对分组、灰显与开关状态。顶级菜单无法建立时，确认 `Accessories → 快捷工具` 仍有完整列表。
2. 从问号或 `Alt+F1` 打开速查表，分别试用搜索、分类、直接点按键及「自定义快捷键」。点击「返回速查」，检查表内仍是当前按键。测试冲突、取消录入、切换屏幕和关闭未保存的提示。
3. 用测试配置保存一项改键。确认本次会话仍使用原按键，重启后新按键只触发一次，菜单、工具栏提示和「当前生效」一致。检查另一版本的本地设置保持不变。
4. 从齿轮打开「功能设置」，依次隐藏、显示工具栏，确认窗口始终可操作，开关与实际显隐一致。
5. 进入「关于与更新」，确认启动检查默认开启。验证同一版本当天重复启动不会再自动检查，关闭开关不影响手动检查，另一版本的开关不变。核对「更新说明」打开项目更新记录。「仅下载」应只保存已校验的通用包，不修改安装目录。

6. 在隔离测试账户中，同时打开两个版本。切换「调试日志」，切回另一个版本时核对开关。关闭后确认滚轮、平移和导航不再追加正常操作详情。清理日志后，两个版本的鼠标导航、工具栏布局和按键设置都应保持正常。

### 在线升级专项自查

v0.33.0 已支持在线升级。首次使用时，先手动部署 v0.33.0 或更高版本。复测 v0.33.1 的更新来源时，用离线样本记录启动检查和手动检查的请求顺序。

- Gitee 返回有效清单时，确认未访问 GitHub。分别覆盖新版、同版、旧版和有效的旧格式清单。
- 模拟 Gitee 不可达或清单无效，确认工具随后查询 GitHub。两个来源都无效时，不提供下载或升级。
- 分别模拟安装包和签名获取失败，确认优先使用提供清单的仓库，切换来源仍核对原清单的版本、日期和 SHA-256。

1. 用离线样本覆盖损坏的 ZIP、无效或缺失的签名，确保不符合条件的包无法进入安装。用隔离目录做模拟测试。对已有签名的运行包，可运行 `.\test_online_upgrade.ps1 -SignedPackage <路径>-runtime.zip`，旁边需有同名的 `-latest.txt` 和 `-latest.sig`。可另加 `-InstalledSources` 指定一个或两个 `capAutoLoad` 目录，测试只读原件，在临时副本中验证升级和回退。
2. 在获准的测试安装中准备可辨认的两套配置，记录原 TCL 和 EXE 的摘要、快捷键、预览字段与开关。分别测试通用版和工具箱方案，验证不匹配的方案、未知版本或改过的脚本不会被覆盖。
3. 对可用的更高签名版本点击「立即升级」，确认独立窗口在 Capture 所在屏幕出现，默认只选当前版本。分别测试仅选当前、仅选另一版本及同时选择两版。等待退出时取消，核对文件未变。确认所选程序未完全退出时不写入。
4. 在隔离目录模拟写入失败，核对两版已变更的文件都能按原摘要恢复。恢复失败应显示备份位置和人工核对提示。写入期间点关闭按钮不得打断操作。
5. 成功后检查 `%LOCALAPPDATA%\OrCADQuickTools\backups` 下的备份。确认取消勾选重启或只升级另一版本时不会启动当前 Capture。重启后核对版本和个性化设置，未选目标应保持原状。没有更高签名版本可用时，将联网升级标为待验。

### 工具栏交互专项自查

在两版 Capture 上分别使用工程副本，记录实际出现的是原生栏还是浮动栏。核对 TCL 为 `0.43.0`、EXE 为 `0.43.0.0`。以下步骤供实机复测，独立 Tcl 测试无法确认真实鼠标事件和窗口焦点。

用 `test_workspace.tcl` 验证工具栏布局。滚到中间单击复选框，确认列表位置不变。对最下方露出半行的工具，单击复选框、快速双击复选框和双击名称应分别只切换该项一次。取消时布局不变，保存后重开布局仍能读到勾选结果。隐藏“重排全部页位号”只影响图标，`Alt+F9` 的绑定不变。

在原理图绘图区按 `Ctrl+F` 检查与 Capture 原生 Find 的优先级。核对多行粘贴、输入框回车查找、Shift+Enter 换行、结果行回车跳转及重复 Ctrl+F 选中原输入。确认 `Edit → Find` 仍能打开原生查找，帮助及网络导航窗口内的 Ctrl+F 仍可搜索。

从另一页查找一个确实存在的位号。在输入末尾按 `Shift+Enter` 增加空行，再双击结果。应跳转并选中目标器件，保留结果列表。把位号改成另一个值后双击旧结果，应提示重新查找，当前图页和选区保持不变。

1. 按 `Alt+F1` 搜索「工具栏」，应找到七项操作。清空选区，依次从图标启动添加 NC、移除 NC、切换跨页符方向、导出所选器件引脚网络表、修正所选位号、独立网络导航、选取同类器件。核对每次只处理正确对象一次，浮动栏蓝色「单次」标记随后消失。选中网络名文字时不能切换跨页符。
2. 预选 R1 再单击「添加 NC 标记」，检查双击判定结束后只修改 R1。预选另一只器件并双击同一图标，检查原选区未被修改，浮动栏显示绿色「连续」。分两次框选不同器件，检查每次只处理本次对象。重叠选区先取消选择，再重新框选。核对修改前后的 Value 和日志。
3. 分别用 `Esc`、再点当前图标、切换工具、切换页面和隐藏工具栏退出。检查旧选取不会延迟执行，退出后对应的 `--pick-escape` 临时进程结束。切到其他应用按 Esc 时，不应取消仍处于原页的工具。
4. 先开启框选复制的累加模式，框选一组器件。执行工具栏单次操作，检查剪贴板未被这次选取覆盖。退出后再框选另一组，结果应保留先前的位号。覆盖模式也要检查暂停和恢复。关闭单击预览后，应仍能先点工具再选目标。
5. 在「功能设置」关闭双击连续操作，确认预选后单击无需等待。重启后核对该版本记住开关，另一版本的偏好保持不变。恢复开关并核对原有快捷键和菜单流程，特别是 `Alt+Shift+S` 仍要求鼠标停在所选导线上。

## 构建与发布

开发优先修改 `src` 下的 Tcl 模块，再运行 `build_tcl_bundle.ps1` 生成根目录合并入口。新增功能按 `EXTENDING.md` 在共享配置中登记，不重复编写注册、帮助和菜单。直接修改生成文件后须同步回源模块，否则下次构建会覆盖修改。

先运行 `build_tcl_bundle.ps1`，再运行 `build_wheel_zoom.ps1`。辅助程序会记录合并 TCL 的 SHA-256，用于校验安装文件。修改 Tcl 后也要重建 EXE。`package_release.ps1` 生成双文件安装 ZIP 和含说明、源码的开发分享包。默认复用已有 EXE，可加 `-RebuildMouseHelper` 重新编译。输出在 `dist`，不自动发布。仅安装同版 `OrCADQuickTools.tcl` 与 `OrCADWheelZoom.exe`。

提交前运行 `build_tcl_bundle.ps1 -Check` 校验合并 Tcl。`build_tcl_bundle.ps1` 指定工具版本和包日期，`OrCADWheelZoom.manifest` 中的版本需要同步更新。需要复现 EXE 二进制时，向 `build_wheel_zoom.ps1` 提供支持 `/deterministic` 的 Roslyn `csc.exe` 路径（`-DeterministicCompiler`），两次构建应使用相同的编译器和框架引用程序集。

发布时同时核对 `build_tcl_bundle.ps1` 中的 `$quickToolsVersion`（工具版本）和 `$releaseVersion`（安装包日期）。安装包文件名、包内文件日期和校验文件名取自后者。同步更新首页、快捷操作速查和下载说明中的版本与链接。

日常本地打包无需发布密钥。原发布者可在持有匹配签名密钥的 Windows 用户下运行 `package_release.ps1 -SignUpdate`，生成本地签名清单。`sign_update.ps1` 只使用已有密钥，缺失或不匹配时停止。不要把私钥、用户方案或安装备份加入源码和发布包。

提交并审阅发布改动后，使用 `package_release.ps1 -PrepareDownload -DeterministicCompiler <编译器路径>`。要求微软签名有效的 Roslyn `csc.exe`，并强制为更新清单签名。脚本校验 Git 工作区、模块清单和合并 Tcl，两次构建辅助程序并比较 SHA-256，将双文件安装 ZIP、ZIP 校验值、解压文件校验值、`latest.txt` 及 `latest.sig` 暂存到 `downloads`。

`latest.txt` 为单行 ASCII，格式为 `OQT1 VERSION YYYY.MM.DD SHA256`。`latest.sig` 对应这一行及末尾一个 LF 的数字签名。发布前核对版本、包日期、摘要与签名。分别核验 GitHub 和 Gitee 的公开下载、清单、签名及校验文件一致，避免只更新其中一项。

避免把实际工程、BOM、日志、私人截图或个人路径提交到仓库。模拟测试通过仍需设计副本实机验证；请分别记录“模拟测试通过”和“用户实机确认”，不要混为一谈。
