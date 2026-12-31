# Pure Tcl 8.4 integration test; never run this mock inside Capture.
proc assert {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}
set ::registrations {}; set ::unregistrations {}; set ::menus {}
proc RegisterAction args {lappend ::registrations $args}
proc UnregisterAction args {lappend ::unregistrations $args}
proc AddAccessoryMenu args {lappend ::menus $args}
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {
    set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)
} else {set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]}
set output ""
if {[info exists ::env(ORCAD_BUNDLE_TEST_XLSX)]} {set output $::env(ORCAD_BUNDLE_TEST_XLSX)}
array set savedTemp {}
foreach name {TMP TEMP USERPROFILE LOCALAPPDATA} {
    if {[info exists ::env($name)]} {set savedTemp($name) $::env($name); unset ::env($name)}
}
source $entry
puts "Tcl [info patchlevel]; zlib=[expr {[llength [info commands ::zlib]] > 0}]"
assert {$::SignalsNavigation::ServerDirectory eq ""} "Signals selected an unverified fallback directory"
foreach name [array names savedTemp] {set ::env($name) $savedTemp($name)}
unset ::SignalsNavigation::ServerDirectory
source $entry
assert {[string first "\u53F3\u952E\u5355\u51FB\uFF1A\u4ECD\u663E\u793A\u539F\u6709\u83DC\u5355" [::QuickToolsHelp::ShortcutText]] < 0} "Native right-click description must not appear in help"
assert {[string first "Alt+S\uFF1A\u5355\u9009\u4E00\u6839\u5BFC\u7EBF" [::QuickToolsHelp::ShortcutText]] < 0} "Supplemental Signals usage must not appear in help"
assert {[string first "Alt+F5\uFF1A\u9009\u4E2D\u8DE8\u9875\u7B26\u53F7\u672C\u4F53" [::QuickToolsHelp::ShortcutText]] < 0} "Supplemental off-page usage must not appear in help"
assert {[string first "\u4FEE\u6539\u8BBE\u8BA1\u524D\u8BF7\u5907\u4EFD" [::QuickToolsHelp::ShortcutText]] < 0} "Supplemental backup guidance must not appear in help"
assert {[string first "\u8DE8\u9875\u66FF\u6362\u6062\u590D\u5931\u8D25\u65F6\u52FF\u4FDD\u5B58" [::QuickToolsHelp::ShortcutText]] < 0} "Supplemental recovery guidance must not appear in help"
assert {[string first "\u4F5C\u8005\uFF1A" [::QuickToolsHelp::ShortcutText]] < 0} "Author name must not appear in help"
assert {[string first "XiaoHang_Sky" [::QuickToolsHelp::ShortcutText]] < 0} "Author contact must not appear in help"
assert {[llength $::registrations] == 17} "Expected fourteen bound actions, two menu callbacks and one shared selection event"
assert {[lindex [lindex $::registrations end] 0] eq "_cdnOrSchViewCmdComplete"} "Part preview click event missing"
assert {[string first "\u5355\u51FB\u5668\u4EF6\uFF1A\u65E5\u5FD7\u663E\u793A\u53C2\u6570\u3002" [::QuickToolsHelp::ShortcutText]] >= 0} "Generic part-preview help missing"
assert {[llength $::unregistrations] == 0} "Do not unregister native accelerators on load"
set hotkeys {}
foreach registration [lrange $::registrations 0 13] {lappend hotkeys [lindex $registration 2]}
assert {$hotkeys eq {Alt+F1 Alt+F2 Alt+F3 Alt+F5 Alt+F6 Alt+Shift+F6 Alt+F7 Alt+F8 Alt+F9 Alt+F10 Alt+R Alt+S Alt+Shift+S Ctrl+F}} "Merged hotkeys changed"
assert {[lrange [lindex $::registrations 13] 1 end] eq {::QuickParts::Enabler Ctrl+F ::QuickParts::Locate Schematic}} "Find must only register in schematic context"
foreach registration $::registrations {
    assert {[lindex $registration 3] ne "::ReferenceCopy::ToggleAdd" && [lindex $registration 3] ne "::ReferenceCopy::ToggleReplace"} "Reference copy should be unbound by default"
}
assert {[lindex $::registrations 11 3] eq "::NetNavigator::Run"} "Alt+S must keep independent navigation"
assert {[lrange [lindex $::registrations 12] 1 end] eq {::SignalsNavigation::Enabler Alt+Shift+S ::SignalsNavigation::Run Schematic}} "Incorrect native Signals registration"
foreach command {::OrCADQuickTools::PinNetXlsx::WriteWorkbook ::OffPageDirection::Run ::OrCADWheel::Toggle ::PartPreview::Toggle ::DesignPinNetExport::Run} {
    assert {[llength [info commands $command]] == 1} "Embedded module missing"
}
assert {$::OrCADWheel::Directory eq [file dirname $entry]} "Helper directory is not the merged entry directory"
assert {![file exists [file join [file dirname $entry] OrCADPinNetXlsx.tcl]]} "Test must exclude separate XLSX module"
assert {![file exists [file join [file dirname $entry] OrCADOffPageToggle.tcl]]} "Test must exclude separate off-page module"
assert {![file exists [file join [file dirname $entry] OrCADWheelZoom.tcl]]} "Test must exclude separate mouse module"
assert {![file exists [file join [file dirname $entry] OrCADPartPreview.tcl]]} "Test must exclude separate part-preview module"
::QuickToolsHelp::AddAccessoryMenus
assert {[llength $::menus] == [llength [::OrCADQuickTools::Defaults]]+4 && [lindex $::menus end-3 2] eq "::QuickToolsHelp::Invoke ::QuickToolbar::Toggle" &&
        [lindex $::menus end-2 2] eq "::QuickToolsHelp::Invoke ::QuickKeys::Show"} "Expected all tool actions, settings and three feature switches"
assert {[lindex $::menus 14 2] eq "::QuickToolsHelp::Invoke ::SignalsNavigation::Run"} "Native Signals menu dispatch missing"
assert {[lindex $::menus 10 2] eq "::QuickToolsHelp::Invoke ::ReferenceCopy::ToggleAdd" && [lindex $::menus 12 2] eq "::QuickToolsHelp::Invoke ::ReferenceCopy::ToggleReplace"} "Reference copy menu dispatch missing"

# Validate extension records and refuse errors before any registration changes.
set definitions [::OrCADQuickTools::ActionDefinitions]
proc ::BundleTestEnabler {} {return 1}
proc ::BundleTestRun {} {return}
set extra [list "Bundle Test Extension" "Alt+F12" "Test extension" ::BundleTestEnabler ::BundleTestRun Schematic]
::OrCADQuickTools::ValidateActions [concat $definitions [list $extra]]
set duplicate [lindex $definitions 0]
lset duplicate 0 "Different Action With Conflicting Key"
lset duplicate 1 "alt+f1"
assert {[catch {::OrCADQuickTools::ValidateActions [concat $definitions [list $duplicate]]}]} "Duplicate hotkey accepted"
set missing $extra; lset missing 4 ::CommandDoesNotExist
assert {[catch {::OrCADQuickTools::ValidateActions [list $missing]}]} "Missing callback accepted"
assert {[catch {::OrCADQuickTools::ValidateActions [list [list bad short]]}]} "Short action record accepted"
rename ::OrCADQuickTools::ActionDefinitions ::OrCADQuickTools::TestOriginalDefinitions
proc ::OrCADQuickTools::ActionDefinitions {} {return [concat [::OrCADQuickTools::TestOriginalDefinitions] [list $::extra]]}
assert {[llength [::QuickToolsHelp::ShortcutItems]] == [llength $definitions]+6} "Extension not shared with help/menu"
assert {[string first Alt+F12 [::QuickToolsHelp::ShortcutText]] >= 0} "Extension help missing"
set ::extra $duplicate
set count [llength $::registrations]
assert {[catch {::OrCADQuickTools::RegisterActions}]} "Invalid registry not rejected"
assert {[llength $::registrations] == $count} "Invalid registry partially changed registration"
rename ::OrCADQuickTools::ActionDefinitions {}
rename ::OrCADQuickTools::TestOriginalDefinitions ::OrCADQuickTools::ActionDefinitions

# A reload must preserve controller state/timers, never launch another helper.
set ::OrCADWheel::StateFile saved-state
set ::OrCADWheel::Enabled 1
set savedTimer [after 300000 {error "Test timer unexpectedly fired"}]
set ::OrCADWheel::Timer $savedTimer
source $entry
assert {[llength $::registrations] == 17 && [llength $::unregistrations] == 0} "Reload changed native accelerators/menu/preview events"
assert {$::OrCADWheel::StateFile eq "saved-state" && $::OrCADWheel::Enabled == 1 && $::OrCADWheel::Timer eq $savedTimer} "Reload reset controller state"
after cancel $savedTimer
set ::OrCADWheel::Enabled 0; set ::OrCADWheel::Timer ""

# Centralized initialization schedules automatic startup only once.
proc IsSchematicViewActive {} {return 1}
rename ::OrCADWheel::AutoStart ::OrCADWheel::TestOriginalAutoStart
set ::startupCalls 0
proc ::OrCADWheel::AutoStart {} {incr ::startupCalls}
::OrCADWheel::Initialize
::OrCADWheel::Initialize
update idletasks
assert {$::startupCalls == 1} "Automatic helper startup scheduled more than once"
::OrCADQuickTools::Initialize
update idletasks
assert {$::startupCalls == 1} "Reload scheduled another helper startup"
rename ::OrCADWheel::AutoStart {}
rename ::OrCADWheel::TestOriginalAutoStart ::OrCADWheel::AutoStart
rename IsSchematicViewActive {}

# Actual export from the single entry, with numeric pin ordering and escaping.
assert {[info args ::OrCADPinNetXlsx::WriteWorkbook] eq {pOutputFile pRows pTitle}} "Missing compatibility entry point"
proc ::OrCADPinNetXlsx::WriteWorkbook {pOutputFile pRows} {error "unexpected standalone export"}
proc ::OrCADPinNetXlsx::BuildSheet {pRows} {error "unexpected standalone sheet builder"}
proc ::OrCADPinNetXlsx::WriteZip {path entries} {error "unexpected standalone zip writer"}
foreach {data expected} {{} 00000000 a E8B7BE43 123456789 CBF43926 {The quick brown fox jumps over the lazy dog} 414FA339} {
    assert {[format %08X [::OrCADQuickTools::PinNetXlsx::CRC32 $data]] eq $expected} "CRC regression for $data"
}
set longBytes [encoding convertto utf-8 [string repeat "OrCAD\u6D4B\u8BD5" 7000]]
assert {[format %08X [::OrCADQuickTools::PinNetXlsx::CRC32 $longBytes]] eq "126F9BD5"} "Multiblock CRC did not match reference"
assert {[string first {_x005F_x0041_} [::OrCADQuickTools::PinNetXlsx::InlineCell A1 _x0041_ 0]] >= 0} "Literal SpreadsheetML escape changed"
assert {[catch {::OrCADQuickTools::PinNetXlsx::InlineCell A1 [string repeat A 32768] 0}]} "Oversized cell was accepted"
set controlText "A[binary format c 0][binary format c 8][binary format c 11][binary format c 12][binary format c 14][binary format c 31]B"
assert {[::OrCADQuickTools::PinNetXlsx::XmlEscape $controlText] eq "AB"} "Normalized control-character regex changed behavior"
set rows [list \
    [list "P03. \u6D4B\u8BD5" U301 "=SUM(1,2)" 10 OUT "NET<&>" Connected] \
    [list "P03. \u6D4B\u8BD5" U301 "=SUM(1,2)" 2 IN "NET2" Connected] \
    [list "P03. \u6D4B\u8BD5" U301 "=SUM(1,2)" 1 GND "" Unconnected]]
set standalone [expr {$output eq ""}]
if {$standalone} {
    set output [::OrCADQuickTools::TempPath OrCADBundleTest-[pid]-[clock clicks].xlsx]
    assert {$output ne ""} "Provide ORCAD_BUNDLE_TEST_XLSX or a writable temporary directory"
}
set writeCode [catch {
    ::OrCADQuickTools::PinNetXlsx::WriteWorkbook $output $rows {Test _x0041_ title}
    assert {[file exists $output] && [file size $output] > 0} "Merged XLSX writer failed"
} writeError]
if {$standalone} {catch {file delete -- $output}}
if {$writeCode} {error $writeError}
puts "PASS: two-file loading, fourteen shortcuts, menu/help registry, safe extensions, reload state and XLSX creation"

# Exercise the actual packaged EXE and pipe protocol against this Tcl PID.
# It is not Capture and no input hook or design is involved.
rename ::OrCADWheel::StopFinished ::OrCADWheel::TestSavedStopFinished
proc ::OrCADWheel::StopFinished {failed message} {set ::stopResult [list $failed $message]}
set ::OrCADWheel::StateFile ""
::OrCADWheel::RequestStop
set timeout [after 5000 {set ::stopResult {1 {Stop worker timed out}}}]
vwait ::stopResult
after cancel $timeout
assert {![lindex $::stopResult 0]} "Packaged helper shutdown check failed: $::stopResult"
puts "PASS: packaged helper acknowledged asynchronous stop"
