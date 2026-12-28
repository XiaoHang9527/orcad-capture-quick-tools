# OrCAD Capture Quick Tools - 2026.12.28 / merged two-file edition / helper 0.26
# Runtime: OrCADQuickTools.tcl + OrCADWheelZoom.exe in the same directory.
# Tcl 8.4; ASCII source / Unicode-escaped UI; no external Tcl source calls.
#
# MODULE INDEX:
#   01 CORE / ACTION REGISTRY / EDITING OPERATIONS / HELP
#   02 EMBEDDED XLSX WRITER (NO EXCEL DEPENDENCY)
#   03 OFF-PAGE INPUT/OUTPUT GRAPHIC TOGGLE
#   04 MOUSE NAVIGATION CONTROLLER
#   05 READ-ONLY PART CLICK PREVIEW / CONFIGURABLE FIELDS
#   06 ALL-DESIGN PIN-NET EXPORT
#   07 SCHEMATIC NET NAVIGATOR
#   08 INITIALIZATION (runs only after all modules are defined)
#
# EXTENDING: implement a namespaced command and add one six-field record
# to ::OrCADQuickTools::ActionDefinitions near the top of module 01.
# Registration, menu and help share that registry. Duplicate keys are rejected.
# Prefer editing src modules and rebuilding with build_tcl_bundle.ps1.
# If editing this published file directly, sync edits into src before rebuilding.

namespace eval ::QuickToolsHelp { variable ReleaseVersion 2026.12.28 }
namespace eval ::QuickToolsHelp { variable ToolsVersion 0.26.7 }

# ============================================================================
# BEGIN MODULE: 01 CORE / ACTION REGISTRY / EDITING OPERATIONS / HELP
# Development source: src/OrCADQuickTools.core.tcl
# ============================================================================
# OrCAD Capture 16.6 quick tools.
# Alt+F1: show all quick-tool shortcuts.
# Alt+F2: add "NC," to selected part values.
# Alt+F3: remove one leading "NC," from selected part values.
# Alt+F5: replace selected off-page input/output graphics, preserving names.
# Alt+F6: export selected part pin-to-net data to an Excel workbook.
# Alt+Shift+F6: export all placed parts on every page of the current DSN.
# Alt+F7: update every title block Doc and synchronize Title with Page Name.
# Alt+F8: reannotate the current page from left to right, top to bottom.
# Alt+F9: reannotate all pages by position using existing page numbers.
# Alt+F10: reset Page Number and Page Count only.
# Alt+R: move selected misplaced references into the current page range.
# Alt+S: list connected pins and off-page connectors directly from Capture.
# Alt+Shift+S: invoke Capture Signals via the selected wire's context menu.

package require Tcl 8.4
set ::QuickToolsDboLoadFailed [catch {package require DboTclWriteBasic 16.3.0} ::QuickToolsDboLoadResult]

namespace eval ::OrCADQuickTools {
    variable ScriptDirectory [file dirname [info script]]
    if {![info exists RegisteredActions]} {variable RegisteredActions; array set RegisteredActions {}}
    if {![info exists MenuEventsRegistered]} {variable MenuEventsRegistered 0}
}

proc ::OrCADQuickTools::TempDirectory {} {
    foreach name {TMP TEMP USERPROFILE} {
        if {[info exists ::env($name)] && $::env($name) ne "" &&
            [file isdirectory $::env($name)] && [file writable $::env($name)]} {
            return [file normalize $::env($name)]
        }
    }
    return ""
}

proc ::OrCADQuickTools::TempPath {name} {
    set directory [TempDirectory]
    if {$directory eq ""} {return ""}
    return [file join $directory $name]
}

proc ::OrCADQuickTools::PreferencePath {name} {
    if {[info exists ::env(LOCALAPPDATA)] && $::env(LOCALAPPDATA) ne ""} {
        return [file join $::env(LOCALAPPDATA) OrCADQuickTools $name]
    }
    return [TempPath [file join OrCADQuickTools $name]]
}

# Read-only Capture calls. Fresh DboState objects distinguish an empty
# iterator from a failed read, even on interfaces that do not reset status.
namespace eval ::QuickToolsDbo {}
proc ::QuickToolsDbo::Null {object} {expr {$object eq "" || $object eq "NULL"}}
proc ::QuickToolsDbo::SchematicMode {} {
    if {![info exists ::IterDefs_SCHEMATICS]} {
        set detail ""
        if {$::QuickToolsDboLoadFailed} {set detail "\nDboTclWriteBasic: $::QuickToolsDboLoadResult"}
        error "\u65E0\u6CD5\u8BBF\u95EE\u539F\u7406\u56FE\u6570\u636E\u5E93\u3002\u8BF7\u5728 Capture \u4E2D\u6253\u5F00\u8BBE\u8BA1\u540E\u91CD\u8BD5\u3002$detail"
    }
    return $::IterDefs_SCHEMATICS
}
proc ::QuickToolsDbo::Check {state stage} {
    if {![$state Succeeded]} {error "$stage \u5931\u8D25\uFF08Capture \u72B6\u6001\u7801 [$state Code]\uFF09\u3002"}
}
proc ::QuickToolsDbo::Next {iterator method} {
    set state [DboState]
    set code [catch {
        set object [$iterator $method $state]
        # Success can accompany an empty result. 1022 is the documented end
        # of iteration, and only valid when no object was returned.
        if {![$state Succeeded] && !([Null $object] && [$state Code] == 1022)} {
            Check $state $method
        }
    } message]
    catch {$state -delete}
    if {$code} {error $message}
    return $object
}
proc ::QuickToolsDbo::Objects {owner create next destroy args} {
    set iterator ""
    set state [DboState]
    set code [catch {
        set iterator [eval [linsert $args 0 $owner $create $state]]
        Check $state $create
        if {[Null $iterator]} {error "$create \u672A\u8FD4\u56DE\u53EF\u7528\u7684\u8FED\u4EE3\u5668\u3002"}
        set objects {}
        array set seen {}
        for {set object [Next $iterator $next]} {![Null $object]} {set object [Next $iterator $next]} {
            if {[info exists seen($object)]} {error "$next \u91CD\u590D\u8FD4\u56DE\u4E86\u540C\u4E00\u5BF9\u8C61\u3002"}
            set seen($object) 1
            lappend objects $object
        }
    } message]
    if {![Null $iterator]} {catch {$destroy $iterator}}
    catch {$state -delete}
    if {$code} {error $message}
    return $objects
}
proc ::QuickToolsDbo::Read {object method} {
    set state [DboState]
    set code [catch {
        set value [$object $method $state]
        Check $state $method
    } message]
    catch {$state -delete}
    if {$code} {error $message}
    return $value
}
proc ::QuickToolsDbo::FreeStrings {pointers} {
    foreach pointer $pointers {
        if {![Null $pointer]} {catch {DboTclHelper_sDeleteCString $pointer}}
    }
}

# Write to the Command Window and, when available, the Capture Session Log.
proc ::OrCADQuickTools::Log {message} {
    puts $message
    if {[llength [info commands DboState_WriteToSessionLog]]} {
        set text ""
        catch {
            set text [DboTclHelper_sMakeCString $message]
            DboState_WriteToSessionLog $text
        }
        ::QuickToolsDbo::FreeStrings [list $text]
    }
}

proc ::QuickToolsDbo::String {object method args} {
    set pointers {}
    set status ""
    set code [catch {
        foreach arg $args {lappend pointers [DboTclHelper_sMakeCString $arg]}
        set value [DboTclHelper_sMakeCString]
        lappend pointers $value
        set status [eval [linsert $pointers 0 $object $method]]
        if {![Null $status] && [namespace which -command $status] ne ""} {Check $status $method}
        set result [DboTclHelper_sGetConstCharPtr $value]
    } message]
    FreeStrings $pointers
    if {![Null $status] && [namespace which -command $status] ne ""} {catch {$status -delete}}
    if {$code} {error "$method: $message"}
    return $result
}
proc ::QuickToolsDbo::WriteStrings {object method requiredStatus args} {
    set pointers {}
    set status ""
    set code [catch {
        foreach arg $args {lappend pointers [DboTclHelper_sMakeCString $arg]}
        set status [eval [linsert $pointers 0 $object $method]]
        if {$requiredStatus || (![Null $status] && [namespace which -command $status] ne "")} {
            if {[Null $status] || ![$status OK]} {error "$method \u5199\u5165\u5931\u8D25\u3002"}
        }
    } message]
    FreeStrings $pointers
    if {![Null $status] && [namespace which -command $status] ne ""} {catch {$status -delete}}
    if {$code} {error $message}
}
proc ::QuickToolsDbo::SchematicPages {design} {
    set pages {}
    foreach view [Objects $design NewViewsIter NextView delete_DboLibViewsIter [SchematicMode]] {
        set schematic [DboViewToDboSchematic $view]
        if {[Null $schematic]} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u89C6\u56FE\u3002"}
        foreach page [Objects $schematic NewPagesIter NextPage delete_DboSchematicPagesIter] {
            lappend pages [list $schematic $page]
        }
    }
    return $pages
}

# =============================================================================
# EXTENSION POINT: add one record here for each new keyboard operation.
# Fields: stable ActionName, Hotkey, Chinese Label, Enabler, Callback, Context.
# This ordered registry drives Capture registration, menu and help together.
# Implement the new callback in its own namespace; do not duplicate RegisterAction.
# Chinese UI text uses Unicode escapes for Capture 16.6 encoding compatibility.
# =============================================================================
proc ::OrCADQuickTools::ActionDefinitions {} {
    return [list \
        [list "Show OrCAD Quick Tools Shortcut Help" "Alt+F1" \
            "\u663E\u793A\u672C\u5FEB\u6377\u952E\u5217\u8868" \
            "::QuickToolsHelp::Enabler" "::QuickToolsHelp::Show" "Schematic"] \
        [list "Add NC Prefix To Selected Part Values" "Alt+F2" \
            "\u7ED9\u6240\u9009\u5668\u4EF6 Value \u524D\u6DFB\u52A0 NC," \
            "::NCValuePrefix::Enabler" "::NCValuePrefix::Run" "Schematic"] \
        [list "Remove NC Prefix From Selected Part Values" "Alt+F3" \
            "\u5220\u9664\u6240\u9009\u5668\u4EF6 Value \u5F00\u5934\u7684 NC," \
            "::NCValuePrefix::Enabler" "::NCValuePrefix::Remove" "Schematic"] \
        [list "Toggle Selected Off Page Graphics" "Alt+F5" \
            "\u5207\u6362\u6240\u9009\u8DE8\u9875\u7B26\u53F7\u7684\u8F93\u5165/\u8F93\u51FA\u56FE\u5F62\uFF08\u4FDD\u7559\u540D\u79F0\uFF09" \
            "::OffPageDirection::Enabler" "::OrCADQuickTools::ToggleOffPage" "Schematic"] \
        [list "Export Selected Part Pin Net Table To Excel" "Alt+F6" \
            "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868 (XLSX)" \
            "::SelectedPinNetExport::Enabler" "::SelectedPinNetExport::Run" "Schematic"] \
        [list "Export All Design Part Pin Net Table To Excel" "Alt+Shift+F6" \
            "\u5BFC\u51FA\u5168\u8BBE\u8BA1\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868 (XLSX)" \
            "::DesignPinNetExport::Enabler" "::DesignPinNetExport::Run" "Schematic"] \
        [list "Synchronize All Title Blocks" "Alt+F7" \
            "\u540C\u6B65\u6240\u6709\u9875\u9762\u6807\u9898\u680F" \
            "::TitleBlockSync::Enabler" "::TitleBlockSync::Run" "Schematic"] \
        [list "Reannotate Current Page By Position" "Alt+F8" \
            "\u91CD\u6392\u5F53\u524D\u9875\u4F4D\u53F7\uFF08\u8DF3\u8FC7\u5176\u4ED6\u9875\u5DF2\u7528\u4F4D\u53F7\uFF09" \
            "::PageAutoAnnotate::Enabler" "::PageAutoAnnotate::RunCurrent" "Schematic"] \
        [list "Reannotate All Pages By Position" "Alt+F9" \
            "\u6309\u73B0\u6709\u9875\u7801\u91CD\u6392\u6240\u6709\u9875\u4F4D\u53F7" \
            "::PageAutoAnnotate::Enabler" "::PageAutoAnnotate::RunAll" "Schematic"] \
        [list "Reset All Page Numbers" "Alt+F10" \
            "\u4EC5\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            "::PageAutoAnnotate::Enabler" "::PageAutoAnnotate::RunPageNumbers" "Schematic"] \
        [list "Fix Selected Part References To Current Page" "Alt+R" \
            "\u4FEE\u6B63\u6240\u9009\u65B0\u589E\u5668\u4EF6\u4F4D\u53F7\u5230\u5F53\u524D\u9875\u53F7\u6BB5" \
            "::PageReferenceFix::Enabler" "::PageReferenceFix::Run" "Schematic"] \
        [list "Navigate Schematic Net Connections" "Alt+S" \
            "\u72EC\u7ACB\u7F51\u7EDC\u5BFC\u822A\uFF08\u5F15\u811A\u548C\u8DE8\u9875\u8FDE\u63A5\u7B26\uFF09" \
            "::SignalsNavigation::Enabler" "::NetNavigator::Run" "Schematic"] \
        [list "Open Native Wire Signals Menu" "Alt+Shift+S" \
            "\u8C03\u7528\u53F3\u952E\u83DC\u5355 Signals\uFF08\u9F20\u6807\u505C\u5728\u6240\u9009\u5BFC\u7EBF\u4E0A\uFF09" \
            "::SignalsNavigation::Enabler" "::SignalsNavigation::Run" "Schematic"]]
}

# -----------------------------------------------------------------------------
# Shared wire selection and native Signals controller.
# The companion opens the REAL RMB menu and invokes its accessible Signals item.
# Do not dispatch 14844 after the helper: that would run the action twice.
# A returned menu action is NOT a readback of the Signals result pane.
# No database writes, pointer moves, left clicks or global key injection.
# -----------------------------------------------------------------------------
namespace eval ::SignalsNavigation {
    if {![info exists Pending]} {variable Pending ""}
    if {![info exists Busy]} {variable Busy 0}
    if {![info exists ServerDirectory]} {
        variable ServerDirectory [::OrCADQuickTools::TempPath OrCADSignalsServer-[pid]-[clock clicks]]
    }
    if {![info exists ServerStarted]} {variable ServerStarted 0}
    if {![info exists RequestStarted]} {variable RequestStarted 0}
    variable LogFile [::OrCADQuickTools::TempPath OrCADSignalsNavigation.log]
}

proc ::SignalsNavigation::Log {message} {
    variable LogFile
    set f ""
    catch {
        set f [open $LogFile a]
        fconfigure $f -encoding utf-8
        puts $f "[clock format [clock seconds] -format {%Y-%m-%dT%H:%M:%S}] $message"
        close $f; set f ""
    }
    if {$f ne ""} {catch {close $f}}
    puts "\u539F\u751F Signals \u5BFC\u822A\uFF1A$message"
}

proc ::SignalsNavigation::Shortcut {} {
    foreach item [::QuickToolsHelp::ShortcutItems] {
        if {[lindex $item 2] eq "::SignalsNavigation::Run"} {return [lindex $item 0]}
    }
    return "Signals"
}

proc ::SignalsNavigation::Notice {message} {
    catch {tk_messageBox -type ok -icon warning -title "\u539F\u751F\u7F51\u7EDC\u5BFC\u822A Signals - [Shortcut]" -message $message}
}

proc ::SignalsNavigation::SelectedWire {} {
    if {[IsSchematicViewActive] != 1} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u7ED8\u56FE\u533A\u3002"}
    set objects [GetSelectedObjects]
    if {[llength $objects] != 1} {error "\u8BF7\u53EA\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\u3002"}
    set object [lindex $objects 0]
    # WIRE_SCALAR=20 is verified for Capture 16.6. Prefer its native enum.
    set scalar 20
    if {[info exists ::DboBaseObject_WIRE_SCALAR]} {set scalar $::DboBaseObject_WIRE_SCALAR}
    if {[DboBaseObject_GetObjectType $object] != $scalar} {error "\u8BF7\u9009\u4E2D\u5355\u6839\u5BFC\u7EBF\uFF0C\u907F\u5F00\u603B\u7EBF\u548C\u7F51\u7EDC\u540D\u79F0\u6587\u5B57\u3002"}
    return $object
}

proc ::SignalsNavigation::Enabler {args} {
    return [expr {![catch {::SignalsNavigation::SelectedWire}]}]
}

proc ::SignalsNavigation::Snapshot {} {
    set object [SelectedWire]
    set page [GetActivePage]
    if {$page eq "" || $page eq "NULL"} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"}
    set status [DboState]
    set code [catch {
        set id [$object GetId $status]
        if {![$status OK]} {error "\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BFC\u7EBF\u7684 ID\u3002"}
        if {![string is integer -strict $id] || $id < 0} {error "\u65E0\u6CD5\u8BC6\u522B\u6240\u9009\u5BFC\u7EBF\u3002"}
        set netName ""
        catch {set netName [::QuickToolsDbo::String $object GetNetName]}
        # Only identities/strings cross an idle callback, not a wire pointer.
        set snapshot [list $page $id $netName]
    } message]
    catch {$status -delete}
    if {$code} {error $message}
    return $snapshot
}

proc ::SignalsNavigation::StillSelected {snapshot} {
    if {[catch {set current [Snapshot]}]} {return 0}
    return [expr {$current eq $snapshot}]
}

proc ::SignalsNavigation::Run {args} {
    variable Pending
    variable Busy
    if {$Busy} {Log "\u6B63\u5728\u5904\u7406\u4E0A\u4E00\u6B21\u8BF7\u6C42\uFF0C\u672C\u6B21\u91CD\u590D\u64CD\u4F5C\u5DF2\u5FFD\u7565\u3002"; return}
    if {$Pending ne ""} {after cancel $Pending; set Pending ""}
    if {[catch {SelectedWire} message]} {
        Log "\u672A\u6267\u884C\u5BFC\u822A\u3002$message"
        # Usage belongs in Alt+F1, not in a modal dialog on first use.
        Log "\u8BF7\u5355\u51FB\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\uFF0C\u5C06\u9F20\u6807\u505C\u5728\u5BFC\u7EBF\u4E0A\uFF0C\u518D\u6309 [Shortcut]\u3002\u5FEB\u6377\u952E\u8BF4\u660E\u89C1 Alt+F1\u3002"
        return
    }
    if {[catch {set snapshot [Snapshot]} message]} {
        Log "\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u7F51\u7EDC\u3002$message"
        Notice "\u8BFB\u53D6\u6240\u9009\u7F51\u7EDC\u5931\u8D25\uFF1A\n$message"
        return
    }
    Log "\u8BF7\u6C42\u5BFC\u822A\uFF0C\u9875\u9762=[lindex $snapshot 0]\uFF0C\u5BFC\u7EBF ID=[lindex $snapshot 1]\uFF0C\u7F51\u7EDC=[lindex $snapshot 2]\u3002"
    set Pending [after idle [list ::SignalsNavigation::Refresh $snapshot]]
}

proc ::SignalsNavigation::Refresh {snapshot} {
    variable Pending
    variable Busy
    variable ServerDirectory
    variable RequestStarted
    set Pending ""
    if {![StillSelected $snapshot]} {Log "\u9875\u9762\u6216\u6240\u9009\u5BFC\u7EBF\u5DF2\u6539\u53D8\uFF0C\u672C\u6B21\u5BFC\u822A\u5DF2\u53D6\u6D88\u3002"; return}
    set resultFile [file join $ServerDirectory request-[clock clicks].result]
    set RequestStarted [clock clicks -milliseconds]
    if {[catch {StartContext $resultFile} message]} {
        Log "\u65E0\u6CD5\u542F\u52A8 Signals \u83DC\u5355\u64CD\u4F5C\u3002$message"
        Notice "\u65E0\u6CD5\u8C03\u7528 Signals \u53F3\u952E\u83DC\u5355\u3002\n$message"
        return
    }
    set Busy 1
    set Pending [after 20 [list ::SignalsNavigation::PollContext $snapshot $resultFile 0]]
}

proc ::SignalsNavigation::StartContext {resultFile} {
    variable ServerDirectory
    variable ServerStarted
    set helper [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]
    if {![file exists $helper]} {error "\u627E\u4E0D\u5230 OrCADWheelZoom.exe\uFF0C\u8BF7\u5C06\u5B83\u4E0E OrCADQuickTools.tcl \u653E\u5728\u540C\u4E00\u76EE\u5F55\u4E0B\u3002"}
    if {$ServerDirectory eq ""} {error "\u6CA1\u6709\u53EF\u5199\u7684\u4E34\u65F6\u76EE\u5F55\uFF0C\u8BF7\u68C0\u67E5\u4E34\u65F6\u76EE\u5F55\u6743\u9650\u3002"}
    file mkdir $ServerDirectory
    if {!$ServerStarted} {
        set started [clock clicks -milliseconds]
        exec $helper --signals-server [pid] $ServerDirectory < NUL >& NUL &
        set ServerStarted 1
        Log "\u5DF2\u8BF7\u6C42\u542F\u52A8 Signals \u8F85\u52A9\u7A0B\u5E8F\uFF0C\u8017\u65F6 [expr {[clock clicks -milliseconds]-$started}] \u6BEB\u79D2\u3002"
    } else {
        Log "\u6B63\u5728\u4F7F\u7528\u5DF2\u542F\u52A8\u7684 Signals \u8F85\u52A9\u7A0B\u5E8F\u3002"
    }
    # Publish atomically AFTER the launcher returns. The server never acts on
    # staging files, and cannot replay this request after it has been claimed.
    set f ""
    if {[catch {
        set f [open "$resultFile.request-writing" {WRONLY CREAT EXCL}]
        puts -nonewline $f "capture-ready-v21"
        close $f; set f ""
        file rename "$resultFile.request-writing" "$resultFile.request"
    } message]} {
        if {$f ne ""} {catch {close $f}}
        error "\u65E0\u6CD5\u5411 Signals \u8F85\u52A9\u7A0B\u5E8F\u53D1\u9001\u8BF7\u6C42\u3002$message"
    }
}

# Translate only the UI. Keep the native result verbatim in the diagnostic
# log and leave success tokens and the no-retry rule unchanged.
proc ::SignalsNavigation::ResultHint {result} {
    switch -glob -- $result {
        "error: Keep pointer over the selected network wire*" {
            return "\u8BF7\u5355\u51FB\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\uFF0C\u9F20\u6807\u505C\u5728\u8BE5\u5BFC\u7EBF\u4E0A\uFF0C\u518D\u6309 [Shortcut]\u3002"
        }
        "error: Capture lost foreground" -
        "error: Target is not Capture" {
            return "\u8BF7\u5207\u56DE Capture\uFF0C\u5E76\u5728\u539F\u7406\u56FE\u7ED8\u56FE\u533A\u4F7F\u7528 [Shortcut]\u3002"
        }
        "error: Release mouse buttons*" {
            return "\u8BF7\u5148\u677E\u5F00\u9F20\u6807\u6309\u952E\uFF0C\u518D\u6309 [Shortcut]\u3002"
        }
        "error: Pointer or input changed*" -
        "error: Pointer or active window changed*" -
        "error: New mouse/key gesture*" {
            return "\u68C0\u6D4B\u5230\u9F20\u6807\u3001\u6309\u952E\u6216\u6D3B\u52A8\u7A97\u53E3\u53D1\u751F\u53D8\u5316\u3002\u8BF7\u4FDD\u6301\u9F20\u6807\u505C\u5728\u5BFC\u7EBF\u4E0A\uFF0C\u7B49\u5F85\u83DC\u5355\u64CD\u4F5C\u5B8C\u6210\u3002"
        }
        "error: Signals request cancelled by Escape" {
            return "\u5DF2\u6309 Esc \u53D6\u6D88\u5BFC\u822A\u3002"
        }
        "error: Signals request expired*" -
        "error: Signals request cancelled*" -
        "error: Signals menu changed*" {
            return "\u8BF7\u6C42\u5DF2\u8D85\u65F6\u6216\u53D6\u6D88\u3002\u8BF7\u786E\u8BA4\u5F53\u524D\u9875\u548C\u6240\u9009\u5BFC\u7EBF\u3002"
        }
        "error: No accessible enabled Signals*" -
        "error: Ambiguous Signals items*" -
        "error: Signals item became unavailable" {
            return "\u65E0\u6CD5\u786E\u5B9A\u53EF\u7528\u7684 Signals \u83DC\u5355\u9879\u3002\u8BF7\u68C0\u67E5\u6240\u9009\u5BFC\u7EBF\u7684\u53F3\u952E\u83DC\u5355\u4E2D\u80FD\u5426\u4F7F\u7528 Signals\u3002"
        }
        "error: Native right click failed:*" {
            return "\u65E0\u6CD5\u6253\u5F00\u53F3\u952E\u83DC\u5355\uFF0C\u8BF7\u786E\u8BA4 Capture \u7A97\u53E3\u5904\u4E8E\u524D\u53F0\u3002"
        }
        "context-ready" -
        "error: Invalid Signals request protocol" -
        "error: Capture launch handshake timed out*" {
            return "\u8BF7\u540C\u65F6\u66F4\u65B0 OrCADQuickTools.tcl \u548C OrCADWheelZoom.exe\uFF0C\u7136\u540E\u91CD\u542F Capture\u3002"
        }
        default {return $result}
    }
}

proc ::SignalsNavigation::PollContext {snapshot resultFile attempt} {
    variable Pending
    variable Busy
    variable RequestStarted
    set Pending ""
    set result ""
    if {[file exists $resultFile]} {
        set f ""
        catch {
            set f [open $resultFile r]; fconfigure $f -encoding utf-8
            set result [string trim [read $f]]; close $f; set f ""
        }
        if {$f ne ""} {catch {close $f}}
    }
    # Cancel pending work if selection changes, before the server acts. Never
    # launch a replacement process or retry an uncertain native action.
    if {$result eq "" && ![StillSelected $snapshot]} {
        catch {set f [open "$resultFile.cancel" w]; close $f}
    }
    if {$result eq "" && $attempt < 275 && [expr {[clock clicks -milliseconds]-$RequestStarted}] < 5500} {
        set Pending [after 20 [list ::SignalsNavigation::PollContext $snapshot $resultFile [expr {$attempt+1}]]]
        return
    }
    if {$result eq ""} {catch {set f [open "$resultFile.cancel" w]; close $f}}
    set Busy 0
    catch {file delete $resultFile}
    catch {file delete "$resultFile.ready"}
    if {$result ne "signals-invoked" && $result ne "signals-invoked-menu-open"} {
        if {$result eq ""} {set result "\u7B49\u5F85 Signals \u8F85\u52A9\u7A0B\u5E8F\u54CD\u5E94\u8D85\u65F6\uFF0C\u8BF7\u786E\u8BA4 TCL \u548C EXE \u5DF2\u914D\u5957\u66F4\u65B0\u3002"}
        Log "\u672A\u80FD\u786E\u8BA4 Signals \u83DC\u5355\u64CD\u4F5C\u662F\u5426\u5B8C\u6210\u3002$result"
        Notice "\u672A\u80FD\u786E\u8BA4 Signals \u662F\u5426\u5DF2\u6267\u884C\u3002\n[ResultHint $result]"
        return
    }
    if {![StillSelected $snapshot]} {
        Log "Signals \u83DC\u5355\u5DF2\u8FD4\u56DE\uFF0C\u4F46\u9875\u9762\u3001\u5BFC\u7EBF\u6216\u7F51\u7EDC\u5DF2\u6539\u53D8\uFF0C\u672A\u6838\u5B9E\u9762\u677F\u663E\u793A\u7ED3\u679C\u3002"
    } else {
        Log "Signals \u83DC\u5355\u5DF2\u8FD4\u56DE\uFF0C\u76EE\u6807\u7F51\u7EDC=[lindex $snapshot 2]\uFF0C\u5BFC\u7EBF ID=[lindex $snapshot 1]\u3002\u672A\u6838\u5B9E\u9762\u677F\u663E\u793A\u7ED3\u679C\u3002"
    }
    Log "\u6536\u5230\u54CD\u5E94\uFF0C\u8017\u65F6 [expr {[clock clicks -milliseconds]-$RequestStarted}] \u6BEB\u79D2\u3002"
    if {$result eq "signals-invoked-menu-open"} {
        Log "\u5DF2\u8C03\u7528\u4E00\u6B21 Signals\uFF0C\u53F3\u952E\u83DC\u5355\u4ECD\u7136\u53EF\u89C1\uFF0C\u672A\u91CD\u590D\u6267\u884C\u3002"
        Notice "Signals \u5DF2\u8C03\u7528\uFF0C\u4F46\u53F3\u952E\u83DC\u5355\u672A\u81EA\u52A8\u6536\u8D77\u3002\n\u8BF7\u6309 Esc \u5173\u95ED\u83DC\u5355\uFF0C\u65E0\u9700\u91CD\u590D\u6267\u884C [Shortcut]\u3002\n\u8BF7\u63D0\u4F9B OrCADSignalsNavigation-native.log \u4EE5\u4FBF\u5206\u6790\u3002"
    }
}

proc ::OrCADQuickTools::ToggleOffPage {} {
    if {[catch {
        ::OffPageDirection::Run
    } message]} {
        tk_messageBox -type ok -icon error -title "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411 - Alt+F5" -message "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411\u5931\u8D25\u3002\n$message"
    }
}

proc ::OrCADQuickTools::ToggleWheelZoom {} {
    if {[catch {
        ::OrCADWheel::Toggle
    } message]} {
        tk_messageBox -type ok -icon error -title "\u9F20\u6807\u5BFC\u822A" -message "\u65E0\u6CD5\u5207\u6362\u9F20\u6807\u5BFC\u822A\u3002\n$message"
    }
}

proc ::OrCADQuickTools::IsPlacedPart {pObject} {
    if {[catch {set lObjectType [DboBaseObject_GetObjectType $pObject]}]} {
        return 0
    }
    # Capture 16.6: 13 is DboBaseObject_PLACED_INSTANCE.
    return [expr {$lObjectType == 13}]
}

proc ::OrCADQuickTools::HasSelectedPart {} {
    if {[catch {set lSelectedObjects [GetSelectedObjects]}]} {
        return 0
    }
    foreach lObject $lSelectedObjects {
        if {[::OrCADQuickTools::IsPlacedPart $lObject]} {
            return 1
        }
    }
    return 0
}

# -----------------------------------------------------------------------------
# Add/remove NC value prefix
# -----------------------------------------------------------------------------

namespace eval ::NCValuePrefix {
    variable Prefix "NC,"
}

proc ::NCValuePrefix::Enabler {} {
    return [::OrCADQuickTools::HasSelectedPart]
}

proc ::NCValuePrefix::Run {} {::NCValuePrefix::Update 1}

proc ::NCValuePrefix::Remove {} {::NCValuePrefix::Update 0}

proc ::NCValuePrefix::Update {pAdd} {
    variable Prefix
    if {[catch {GetSelectedObjects} lSelectedObjects]} {
        puts "\u4FEE\u6539 NC \u524D\u7F00\u65F6\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BF9\u8C61\u3002$lSelectedObjects"
        return
    }

    set lUpdated 0
    set lUnchanged 0
    set lSkipped 0
    set lFailed 0
    set lPrefixLength [string length $Prefix]
    foreach lObject $lSelectedObjects {
        if {![::OrCADQuickTools::IsPlacedPart $lObject]} {
            incr lSkipped
            continue
        }
        if {[catch {::QuickToolsDbo::String $lObject GetPartValue} lOldValue]} {
            incr lFailed
            continue
        }
        set lPrefixed [string equal -nocase [string range $lOldValue 0 [expr {$lPrefixLength - 1}]] $Prefix]
        if {$lPrefixed == $pAdd} {
            incr lUnchanged
            continue
        }
        if {$pAdd} {
            set lNewValue "$Prefix$lOldValue"
        } else {
            set lNewValue [string range $lOldValue $lPrefixLength end]
        }
        if {[catch {
            ::QuickToolsDbo::WriteStrings $lObject SetPartValue 0 $lNewValue
            if {[::QuickToolsDbo::String $lObject GetPartValue] ne $lNewValue} {error "\u5668\u4EF6\u503C\uFF08Value\uFF09\u7684\u56DE\u8BFB\u7ED3\u679C\u4E0E\u5199\u5165\u503C\u4E0D\u4E00\u81F4\u3002"}
        } lError]} {
            incr lFailed
            puts "\u4FEE\u6539 NC \u524D\u7F00\u5931\u8D25\u3002$lError"
        } else {
            incr lUpdated
        }
    }

    catch {Menu "View::Zoom::Redraw"}
    puts "NC \u524D\u7F00\uFF1A\u5DF2\u66F4\u65B0 $lUpdated \u4E2A\uFF0C\u539F\u503C\u7B26\u5408\u8981\u6C42 $lUnchanged \u4E2A\uFF0C\u8DF3\u8FC7\u975E\u5668\u4EF6\u5BF9\u8C61 $lSkipped \u4E2A\uFF0C\u5931\u8D25 $lFailed \u4E2A\u3002"
    if {$lFailed > 0} {
        catch {tk_messageBox -type ok -icon warning -title "\u4FEE\u6539\u5668\u4EF6\u503C\u7684 NC \u524D\u7F00" \
            -message "\u90E8\u5206\u5668\u4EF6\u672A\u80FD\u66F4\u65B0\u6216\u901A\u8FC7\u6821\u9A8C\u3002\n\n\u5DF2\u66F4\u65B0\uFF1A$lUpdated\n\u539F\u503C\u7B26\u5408\u8981\u6C42\uFF1A$lUnchanged\n\u8DF3\u8FC7\u7684\u975E\u5668\u4EF6\u5BF9\u8C61\uFF1A$lSkipped\n\u66F4\u65B0\u6216\u6821\u9A8C\u5931\u8D25\uFF1A$lFailed"}
    }
}

# -----------------------------------------------------------------------------
# Correct selected references to the current page range
# -----------------------------------------------------------------------------

namespace eval ::PageReferenceFix {
    variable NumbersPerPage 100
}

proc ::PageReferenceFix::Enabler {} {
    return [::OrCADQuickTools::HasSelectedPart]
}

proc ::PageReferenceFix::SplitReference {pReference pPrefixName pNumberName} {
    upvar 1 $pPrefixName lPrefix
    upvar 1 $pNumberName lNumber

    set lPrefix ""
    set lNumber ""
    if {[regexp {^([^0-9]+)([0-9]+)$} $pReference lWhole lFoundPrefix lFoundNumber]} {
        set lPrefix $lFoundPrefix
        set lNumber [expr {int($lFoundNumber)}]
        return 1
    }
    return 0
}

proc ::PageReferenceFix::GetReference {pPart} {
    if {![catch {::QuickToolsDbo::String $pPart GetEffectivePropStringValue Reference} lValue] &&
        [string trim $lValue] ne ""} {
        return [string trim $lValue]
    }
    if {[catch {::QuickToolsDbo::String $pPart GetReference} lValue]} {return ""}
    return $lValue
}

proc ::PageReferenceFix::GetCurrentPageNumber {pPage pStatus} {
    foreach lTitleBlock [::QuickToolsDbo::Objects $pPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter] {
        if {![catch {::QuickToolsDbo::String $lTitleBlock GetEffectivePropStringValue "Page Number"} lCandidate] &&
            [string is integer -strict $lCandidate] && $lCandidate > 0} {
            return $lCandidate
        }
    }

    # The title-block property is the sheet number users see and edit.  The
    # DboPage number can instead be a separate database position.
    if {![catch {
        set lPageNumber [$pPage GetPageNumber $pStatus]
        ::QuickToolsDbo::Check $pStatus GetPageNumber
    }]} {
        if {[string is integer -strict $lPageNumber] && $lPageNumber > 0} {
            return $lPageNumber
        }
    }

    if {![catch {::QuickToolsDbo::String $pPage GetName} lPageName]} {
        if {[regexp {([0-9]+)$} $lPageName lWhole lCandidate]} {
            if {$lCandidate > 0} {
                return [expr {int($lCandidate)}]
            }
        }
    }
    return 0
}

proc ::PageReferenceFix::CollectPageReferences {pPage pUsedName pMaxName} {
    upvar 1 $pUsedName lUsed
    upvar 1 $pMaxName lMax

    foreach lPart [::QuickToolsDbo::Objects $pPage NewPartInstsIter NextPartInst delete_DboPagePartInstsIter] {
        if {[::OrCADQuickTools::IsPlacedPart $lPart]} {
            set lReference [::PageReferenceFix::GetReference $lPart]
            if {$lReference eq ""} {error "\u5F53\u524D\u9875\u6709\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u3002"}
            if {[::PageReferenceFix::SplitReference $lReference lPrefix lNumber]} {
                set lPrefixKey [string toupper $lPrefix]
                set lUsed($lPrefixKey,$lNumber) 1
                if {![info exists lMax($lPrefixKey)] || $lNumber > $lMax($lPrefixKey)} {
                    set lMax($lPrefixKey) $lNumber
                }
            }
        }
    }
}

proc ::PageReferenceFix::FindNextNumber {pPrefixKey pRangeStart pRangeEnd pUsedName pMaxName} {
    upvar 1 $pUsedName lUsed
    upvar 1 $pMaxName lMax

    set lCandidate $pRangeStart
    if {[info exists lMax($pPrefixKey)] && $lMax($pPrefixKey) >= $pRangeStart && $lMax($pPrefixKey) <= $pRangeEnd} {
        set lCandidate [expr {$lMax($pPrefixKey) + 1}]
    }

    if {$lCandidate <= $pRangeEnd && ![info exists lUsed($pPrefixKey,$lCandidate)]} {
        return $lCandidate
    }

    for {set lCandidate $pRangeStart} {$lCandidate <= $pRangeEnd} {incr lCandidate} {
        if {![info exists lUsed($pPrefixKey,$lCandidate)]} {
            return $lCandidate
        }
    }
    return 0
}

proc ::PageReferenceFix::Run {} {
    variable NumbersPerPage

    if {[catch {set lPage [GetActivePage]} lPageError] || $lPage == "NULL" || $lPage == ""} {
        puts "\u4FEE\u6B63\u4F4D\u53F7\u524D\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"
        return
    }
    if {[catch {set lSelectedObjects [GetSelectedObjects]} lSelectionError]} {
        puts "\u4FEE\u6B63\u4F4D\u53F7\u65F6\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BF9\u8C61\u3002$lSelectionError"
        return
    }

    set lStatus [DboState]
    set lReadFailed [catch {::PageReferenceFix::GetCurrentPageNumber $lPage $lStatus} lPageNumber]
    catch {$lStatus -delete}
    if {$lReadFailed || $lPageNumber <= 0} {
        puts "\u65E0\u6CD5\u786E\u5B9A\u5F53\u524D\u9875\u7801\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002\u8BF7\u68C0\u67E5\u6807\u9898\u680F\u4E2D\u7684 Page Number\u3002"
        return
    }

    set lRangeStart [expr {$lPageNumber * $NumbersPerPage + 1}]
    set lRangeEnd [expr {$lPageNumber * $NumbersPerPage + $NumbersPerPage - 1}]
    array set lUsed {}
    array set lMax {}
    if {[catch {::PageReferenceFix::CollectPageReferences $lPage lUsed lMax} lError]} {
        catch {tk_messageBox -type ok -icon error -title "\u4FEE\u6B63\u6240\u9009\u5668\u4EF6\u4F4D\u53F7" -message "\u65E0\u6CD5\u8BFB\u53D6\u5F53\u524D\u9875\u7684\u5668\u4EF6\u4F4D\u53F7\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002\n\n$lError"}
        return
    }

    set lUpdated 0
    set lAlreadyCorrect 0
    set lSkipped 0
    set lFailed 0

    foreach lObject $lSelectedObjects {
        if {![::OrCADQuickTools::IsPlacedPart $lObject]} {
            incr lSkipped
            continue
        }

        set lOldReference [::PageReferenceFix::GetReference $lObject]
        if {![::PageReferenceFix::SplitReference $lOldReference lPrefix lOldNumber]} {
            incr lFailed
            continue
        }

        if {$lOldNumber >= $lRangeStart && $lOldNumber <= $lRangeEnd} {
            incr lAlreadyCorrect
            continue
        }

        set lPrefixKey [string toupper $lPrefix]
        set lNewNumber [::PageReferenceFix::FindNextNumber $lPrefixKey $lRangeStart $lRangeEnd lUsed lMax]
        if {$lNewNumber == 0} {
            incr lFailed
            continue
        }

        set lNewReference "${lPrefix}${lNewNumber}"
        set lUsed($lPrefixKey,$lNewNumber) 1
        if {[catch {::PageAutoAnnotate::SetReference $lObject $lNewReference} lOK] || !$lOK} {
            incr lFailed
            continue
        }

        set lMax($lPrefixKey) $lNewNumber
        incr lUpdated
        puts "\u4FEE\u6B63\u4F4D\u53F7\uFF1A$lOldReference \u2192 $lNewReference"
    }

    catch {Menu "View::Zoom::Redraw"}
    puts "\u4FEE\u6B63\u4F4D\u53F7\uFF1A\u7B2C $lPageNumber \u9875\uFF0C\u7F16\u53F7\u8303\u56F4 $lRangeStart\u2013$lRangeEnd\uFF0C\u5DF2\u66F4\u65B0 $lUpdated \u4E2A\uFF0C\u539F\u4F4D\u53F7\u5728\u8303\u56F4\u5185 $lAlreadyCorrect \u4E2A\uFF0C\u8DF3\u8FC7 $lSkipped \u4E2A\uFF0C\u5931\u8D25 $lFailed \u4E2A\u3002"
    if {$lFailed > 0} {
        catch {tk_messageBox -type ok -icon warning -title "\u4FEE\u6B63\u6240\u9009\u5668\u4EF6\u4F4D\u53F7" \
            -message "\u90E8\u5206\u4F4D\u53F7\u672A\u80FD\u4FEE\u6B63\u3002\u8BF7\u68C0\u67E5\u4F4D\u53F7\u683C\u5F0F\u53CA\u672C\u9875\u5269\u4F59\u53EF\u7528\u7F16\u53F7\u3002\n\n\u5DF2\u66F4\u65B0\uFF1A$lUpdated\n\u539F\u4F4D\u53F7\u5728\u8303\u56F4\u5185\uFF1A$lAlreadyCorrect\n\u8DF3\u8FC7\uFF1A$lSkipped\n\u66F4\u65B0\u6216\u6821\u9A8C\u5931\u8D25\uFF1A$lFailed"}
    }
}

# -----------------------------------------------------------------------------
# Synchronize all title blocks in the active design.
# -----------------------------------------------------------------------------

namespace eval ::TitleBlockSync {
    variable ProjectName ""
    variable DialogResult ""
    if {![info exists Busy]} {variable Busy 0}
}

proc ::TitleBlockSync::Enabler {} {
    return 1
}

proc ::TitleBlockSync::GetActiveDesign {} {
    if {![info exists ::DboSession_s_pDboSession]} {
        return "NULL"
    }
    set lSession $::DboSession_s_pDboSession
    catch {DboSession -this $lSession}
    set lDesign "NULL"
    catch {set lDesign [$lSession GetActiveDesign]}
    return $lDesign
}

proc ::TitleBlockSync::GetObjectString {pObject pMethod} {
    if {[catch {::QuickToolsDbo::String $pObject $pMethod} lValue]} {return ""}
    return $lValue
}

proc ::TitleBlockSync::GetCurrentDoc {} {
    set lPage "NULL"
    catch {set lPage [GetActivePage]}
    if {$lPage == "NULL" || $lPage == ""} {
        return ""
    }

    if {![catch {::QuickToolsDbo::Objects $lPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter} lBlocks] &&
        [llength $lBlocks] && ![catch {::QuickToolsDbo::String [lindex $lBlocks 0] GetEffectivePropStringValue Doc} lDoc]} {
        return $lDoc
    }
    return ""
}

proc ::TitleBlockSync::PromptProjectName {} {
    variable DialogOpen
    if {[info exists DialogOpen] && $DialogOpen} {return ""}
    set DialogOpen 1
    set lCode [catch {PromptDialog} lResult]
    set DialogOpen 0
    if {$lCode} {
        catch {destroy .orcadTitleBlockSync}
        error $lResult
    }
    return $lResult
}

proc ::TitleBlockSync::PromptDialog {} {
    variable ProjectName
    variable DialogResult

    if {[catch {package require Tk} lTkError]} {
        puts "\u65E0\u6CD5\u6253\u5F00\u6807\u9898\u680F\u8BBE\u7F6E\u7A97\u53E3\uFF0CTk \u4E0D\u53EF\u7528\u3002$lTkError"
        return ""
    }

    set ProjectName [::TitleBlockSync::GetCurrentDoc]
    set DialogResult ""
    set lWindow .orcadTitleBlockSync
    catch {destroy $lWindow}
    toplevel $lWindow
    wm title $lWindow "\u540C\u6B65\u6240\u6709\u9875\u9762\u6807\u9898\u680F"
    wm resizable $lWindow 0 0
    wm protocol $lWindow WM_DELETE_WINDOW {
        set ::TitleBlockSync::DialogResult cancel
    }

    label $lWindow.message -text "\u9879\u76EE\u540D\u79F0\uFF08\u5199\u5165\u6BCF\u9875\u6807\u9898\u680F\u7684 Doc \u5B57\u6BB5\uFF09" -anchor w
    entry $lWindow.project -width 48 -textvariable ::TitleBlockSync::ProjectName
    label $lWindow.note -text "\u6BCF\u9875\u7684\u6807\u9898\uFF08Title\uFF09\u5C06\u4E0E\u5BF9\u5E94\u7684\u9875\u540D\uFF08Page Name\uFF09\u540C\u6B65\u3002" -anchor w
    frame $lWindow.buttons
    button $lWindow.buttons.ok -text "\u786E\u5B9A" -width 10 -default active -command {
        set ::TitleBlockSync::DialogResult ok
    }
    button $lWindow.buttons.cancel -text "\u53D6\u6D88" -width 10 -command {
        set ::TitleBlockSync::DialogResult cancel
    }

    pack $lWindow.message -side top -fill x -padx 14 -pady [list 14 5]
    pack $lWindow.project -side top -fill x -padx 14
    pack $lWindow.note -side top -fill x -padx 14 -pady [list 7 12]
    pack $lWindow.buttons.ok $lWindow.buttons.cancel -side left -padx 5
    pack $lWindow.buttons -side bottom -pady [list 0 12]

    bind $lWindow.project <Return> {
        set ::TitleBlockSync::DialogResult ok
    }
    bind $lWindow <Escape> {
        set ::TitleBlockSync::DialogResult cancel
    }
    bind $lWindow <Destroy> {
        if {%W eq ".orcadTitleBlockSync"} {set ::TitleBlockSync::DialogResult cancel}
    }
    focus $lWindow.project
    $lWindow.project selection range 0 end
    catch {grab set $lWindow}
    tkwait variable ::TitleBlockSync::DialogResult
    catch {grab release $lWindow}

    set lResult $DialogResult
    set lProjectName [string trim $ProjectName]
    catch {destroy $lWindow}
    if {$lResult != "ok"} {
        return ""
    }
    return $lProjectName
}

proc ::TitleBlockSync::WriteProperty {pObject pName pValue} {
    return [expr {![catch {::QuickToolsDbo::WriteStrings $pObject SetEffectivePropStringValue 1 $pName $pValue}]}]
}

proc ::TitleBlockSync::Run {} {
    variable Busy
    if {$Busy} {return}
    set Busy 1
    set lCode [catch {::TitleBlockSync::Execute} lMessage]
    set Busy 0
    if {$lCode} {
        catch {destroy .orcadTitleBlockSync}
        catch {tk_messageBox -type ok -icon error -title "\u540C\u6B65\u6807\u9898\u680F" -message "\u540C\u6B65\u6807\u9898\u680F\u5931\u8D25\u3002\n$lMessage"}
    }
}

proc ::TitleBlockSync::Execute {} {
    set lDesign [::TitleBlockSync::GetActiveDesign]
    if {$lDesign == "NULL" || $lDesign == ""} {
        catch {tk_messageBox -type ok -icon warning -title "\u540C\u6B65\u6807\u9898\u680F" \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u540C\u6B65\u6807\u9898\u680F\u7684\u8BBE\u8BA1\u3002"}
        puts "\u540C\u6B65\u6807\u9898\u680F\uFF1A\u672A\u627E\u5230\u6D3B\u52A8\u8BBE\u8BA1\u3002"
        return
    }

    set lProjectName [::TitleBlockSync::PromptProjectName]
    if {$lProjectName == ""} {
        puts "\u540C\u6B65\u6807\u9898\u680F\uFF1A\u5DF2\u53D6\u6D88\u6216\u672A\u586B\u5199\u9879\u76EE\u540D\u79F0\u3002"
        return
    }

    set lConfirmation [tk_messageBox -type okcancel -default cancel -icon question \
        -title "\u540C\u6B65\u6807\u9898\u680F" \
        -message "\u662F\u5426\u66F4\u65B0\u5F53\u524D\u8BBE\u8BA1\u7684\u6240\u6709\u6807\u9898\u680F\uFF1F\n\n\u9879\u76EE\u540D\u79F0\uFF08Doc\uFF09\uFF1A$lProjectName\n\u6807\u9898\uFF08Title\uFF09\uFF1A\u4F7F\u7528\u5404\u9875\u7684\u5B9E\u9645\u9875\u540D"]
    if {$lConfirmation != "ok"} {
        puts "\u5DF2\u53D6\u6D88\u540C\u6B65\u6807\u9898\u680F\u3002"
        return
    }

    set lPageCount 0
    set lPageWithoutTitleBlockCount 0
    set lPlan {}
    foreach lPageRecord [::QuickToolsDbo::SchematicPages $lDesign] {
        set lPage [lindex $lPageRecord 1]
        set lPageName [::QuickToolsDbo::String $lPage GetName]
        if {$lPageName eq ""} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u540D\u3002"}
        incr lPageCount
        set lBlocks [::QuickToolsDbo::Objects $lPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter]
        if {![llength $lBlocks]} {incr lPageWithoutTitleBlockCount}
        foreach lBlock $lBlocks {lappend lPlan [list $lBlock $lPageName]}
    }
    set lTitleBlockCount [llength $lPlan]
    set lUpdatedCount 0
    set lFailedPropertyCount 0
    foreach lItem $lPlan {
        foreach {lBlock lPageName} $lItem break
        set lDocOK [::TitleBlockSync::WriteProperty $lBlock Doc $lProjectName]
        set lTitleOK [::TitleBlockSync::WriteProperty $lBlock Title $lPageName]
        if {$lDocOK && $lTitleOK} {incr lUpdatedCount}
        incr lFailedPropertyCount [expr {!$lDocOK + !$lTitleOK}]
    }
    catch {Menu "View::Zoom::Redraw"}

    if {$lTitleBlockCount == 0} {
        set lIcon warning
        set lMessage "\u672A\u627E\u5230\u6807\u9898\u680F\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u5C5E\u6027\u3002"
    } elseif {$lFailedPropertyCount > 0} {
        set lIcon warning
        set lMessage "\u90E8\u5206\u6807\u9898\u680F\u672A\u80FD\u5B8C\u6210\u540C\u6B65\u3002\n\n\u603B\u9875\u6570\uFF1A$lPageCount\n\u5DF2\u66F4\u65B0\u6807\u9898\u680F\uFF1A$lUpdatedCount / $lTitleBlockCount\n\u5199\u5165\u5931\u8D25\u7684\u5C5E\u6027\uFF1A$lFailedPropertyCount\n\u6CA1\u6709\u6807\u9898\u680F\u7684\u9875\u9762\uFF1A$lPageWithoutTitleBlockCount\n\n\u8BF7\u6838\u5BF9\u7ED3\u679C\u540E\u518D\u4FDD\u5B58\u8BBE\u8BA1\u3002"
    } else {
        set lIcon info
        set lMessage "\u6807\u9898\u680F\u540C\u6B65\u5B8C\u6210\u3002\n\n\u603B\u9875\u6570\uFF1A$lPageCount\n\u5DF2\u66F4\u65B0\u6807\u9898\u680F\uFF1A$lUpdatedCount\n\u6CA1\u6709\u6807\u9898\u680F\u7684\u9875\u9762\uFF1A$lPageWithoutTitleBlockCount\n\n\u8BF7\u6838\u5BF9\u7ED3\u679C\u540E\u4FDD\u5B58\u8BBE\u8BA1\u3002"
    }
    catch {tk_messageBox -type ok -icon $lIcon -title "\u540C\u6B65\u6807\u9898\u680F" -message $lMessage}
    puts "\u6807\u9898\u680F\u540C\u6B65\uFF1A\u5171 $lPageCount \u9875\uFF0C\u6807\u9898\u680F $lTitleBlockCount \u4E2A\uFF0C\u5DF2\u66F4\u65B0 $lUpdatedCount \u4E2A\uFF0C\u7F3A\u5C11\u6807\u9898\u680F $lPageWithoutTitleBlockCount \u9875\uFF0C\u5199\u5165\u5931\u8D25 $lFailedPropertyCount \u9879\uFF0C\u9879\u76EE\u540D\u79F0\uFF08Doc\uFF09\u4E3A $lProjectName\u3002"
}

# -----------------------------------------------------------------------------
# Page-based reference reannotation.
# Each reference prefix has its own 01-99 sequence on each page. Components are
# ordered in horizontal rows, from left to right and then from top to bottom.
# -----------------------------------------------------------------------------

namespace eval ::PageAutoAnnotate {
    variable RowTolerance 25
}

proc ::PageAutoAnnotate::Enabler {} {
    return 1
}

proc ::PageAutoAnnotate::GetPrefix {pReference} {
    if {[regexp {^([^0-9?]+)} [string trim $pReference] lWhole lPrefix]} {
        return [string toupper [string trim $lPrefix]]
    }
    return ""
}

proc ::PageAutoAnnotate::ReferenceForm {reference} {
    if {[regexp {^([^0-9?]+[0-9]+)([A-Za-z]*)$} $reference -> base suffix]} {
        return [list $base $suffix 1]
    }
    if {[regexp {^[^0-9?]+\??$} $reference]} {return [list $reference "" 0]}
    error "\u4E0D\u652F\u6301\u6B64\u4F4D\u53F7\u683C\u5F0F\uFF1A$reference"
}

# Capture's physical-view exporter uses the cached package size and section
# designator. Cache/package identity alone cannot distinguish two copies.
proc ::PageAutoAnnotate::PartPackage {part} {
    set placed [DboPartInstToDboPlacedInst $part]
    if {[::QuickToolsDbo::Null $placed]} {error "\u65E0\u6CD5\u8BFB\u53D6\u5668\u4EF6\u5B9E\u4F8B\u3002"}
    set package [::QuickToolsDbo::Read $placed GetPackage]
    if {[::QuickToolsDbo::Null $package]} {error "\u65E0\u6CD5\u8BFB\u53D6\u7F13\u5B58\u4E2D\u7684\u5668\u4EF6\u5C01\u88C5\u3002"}
    set size [::QuickToolsDbo::Read $package GetSize]
    if {![string is integer -strict $size] || $size < 1} {error "\u65E0\u6CD5\u8BFB\u53D6\u5C01\u88C5\u7684\u5355\u5143\u6570\u91CF\u3002"}
    return [list $placed $package $size]
}

proc ::PageAutoAnnotate::PackageMember {part occurrence {packageInfo {}}} {
    if {$packageInfo eq ""} {set packageInfo [PartPackage $part]}
    foreach {placed package size} $packageInfo break
    if {$size <= 1} {error "\u591A\u4E2A\u5668\u4EF6\u5171\u7528\u540C\u4E00\u4F4D\u53F7\uFF0C\u4F46\u5C01\u88C5\u53EA\u6709\u4E00\u4E2A\u5355\u5143\u3002\u8BF7\u5148\u5904\u7406\u91CD\u53F7\u3002"}
    set unit [string trim [::QuickToolsDbo::String $placed GetDeviceDesignator]]
    if {$unit eq ""} {error "\u65E0\u6CD5\u786E\u5B9A\u5668\u4EF6\u7684\u5355\u5143\u6807\u8BC6\u3002"}
    if {![::QuickToolsDbo::Null $occurrence]} {
        set occurrenceUnit [string trim [::QuickToolsDbo::String $occurrence GetDesignator]]
        if {![string equal -nocase $unit $occurrenceUnit]} {
            error "\u5668\u4EF6\u5B9E\u4F8B\u4E0E\u5C42\u6B21\u5B9E\u4F8B\u7684\u5355\u5143\u6807\u8BC6\u4E0D\u4E00\u81F4\u3002"
        }
    }
    return [list $package $size [string toupper $unit]]
}

proc ::PageAutoAnnotate::ConfirmGroup {records skipName} {
    upvar 1 $skipName skip
    set skip ""
    set members {}
    set package ""
    array set usedUnits {}
    set groupSize [llength $records]
    foreach record $records {
        set suffixes {}
        foreach original [lrange $record 7 8] {
            if {$original ne ""} {
                lappend suffixes [lindex [ReferenceForm $original] 1]
            }
        }
        set identity {}
        set effective [lindex $record 8]
        if {$effective eq ""} {set effective [lindex $record 7]}
        set part [lindex $record 0]
        if {![lindex [ReferenceForm $effective] 2]} {
            if {[catch {PartPackage $part} packageInfo]} {
                set skip "\u65E0\u6CD5\u6838\u5B9E\u672A\u7F16\u53F7\u5668\u4EF6\u7684\u5355\u5143\u6570\u91CF\uFF0C\u5DF2\u4FDD\u7559\u539F\u4F4D\u53F7\u3002$packageInfo"
                return $records
            }
            if {[lindex $packageInfo 2] > 1} {
                error "\u8BF7\u5148\u4E3A\u591A\u5355\u5143\u5668\u4EF6\u8BBE\u7F6E\u5171\u7528\u4F4D\u53F7\uFF0C\u518D\u6267\u884C\u91CD\u6392\u3002"
            }
        }
        if {$groupSize > 1 || [join $suffixes {}] ne ""} {
            set packageInfo [PartPackage $part]
            if {$groupSize == 1 && [lindex $packageInfo 2] == 1} {
                set skip "\u5355\u5355\u5143\u5668\u4EF6\u7684\u4F4D\u53F7\u5E26\u5B57\u6BCD\u540E\u7F00\uFF0C\u5DF2\u4FDD\u7559\u539F\u4F4D\u53F7\u3002"
                return $records
            }
            set identity [PackageMember $part [lindex $record 6] $packageInfo]
            foreach {cache size unit} $identity break
            if {$package ne "" && $cache ne $package} {error "\u540C\u4E00\u4F4D\u53F7\u5BF9\u5E94\u4E0D\u540C\u5C01\u88C5\uFF0C\u8BF7\u5148\u5904\u7406\u91CD\u53F7\u3002"}
            if {[info exists usedUnits($unit)]} {error "\u5355\u5143 $unit \u91CD\u590D\u51FA\u73B0\uFF0C\u8BF7\u6838\u5BF9\u4F4D\u53F7\u3002"}
            foreach suffix $suffixes {
                if {$suffix ne "" && ![string equal -nocase $unit $suffix]} {
                    error "\u4F4D\u53F7\u540E\u7F00 $suffix \u4E0E\u5C01\u88C5\u5355\u5143 $unit \u4E0D\u4E00\u81F4\u3002"
                }
            }
            set package $cache
            set usedUnits($unit) 1
            if {[array size usedUnits] > $size} {error "\u5171\u7528\u8BE5\u4F4D\u53F7\u7684\u5355\u5143\u6570\u91CF\u8D85\u51FA\u5C01\u88C5\u5B9A\u4E49\u3002"}
        }
        lappend members [linsert $record end $identity]
    }
    return $members
}

proc ::PageAutoAnnotate::CheckGroupMember {record} {
    set expected [lindex $record 9]
    if {$expected ne "" && [PackageMember [lindex $record 0] [lindex $record 6]] ne $expected} {
        error "[lindex $record 2] \u7684\u5668\u4EF6 [lindex $record 7] \u5728\u91CD\u6392\u671F\u95F4\u53D1\u751F\u4E86\u5355\u5143\u53D8\u5316\u3002"
    }
}

proc ::PageAutoAnnotate::ReferenceTarget {base original} {
    return "$base[lindex [ReferenceForm $original] 1]"
}

proc ::PageAutoAnnotate::GetCoordinates {pPart pStatus} {
    set lLocation "NULL"
    if {![catch {set lLocation [$pPart GetLocation $pStatus]}] &&
        $lLocation != "NULL" && $lLocation != ""} {
        if {![catch {
            set lX [DboTclHelper_sGetCPointX $lLocation]
            set lY [DboTclHelper_sGetCPointY $lLocation]
        }]} {
            return [list $lX $lY]
        }
    }

    set lBoundingBox "NULL"
    if {![catch {set lBoundingBox [$pPart GetBoundingBox]}] &&
        $lBoundingBox != "NULL" && $lBoundingBox != ""} {
        if {![catch {
            set lTopLeft [DboTclHelper_sGetCRectTopLeft $lBoundingBox]
            set lX [DboTclHelper_sGetCPointX $lTopLeft]
            set lY [DboTclHelper_sGetCPointY $lTopLeft]
        }]} {
            return [list $lX $lY]
        }
    }
    return [list 0 0]
}

proc ::PageAutoAnnotate::CompareYX {pLeft pRight} {
    set lLeftY [lindex $pLeft 2]
    set lRightY [lindex $pRight 2]
    if {$lLeftY < $lRightY} {
        return -1
    }
    if {$lLeftY > $lRightY} {
        return 1
    }
    set lLeftX [lindex $pLeft 1]
    set lRightX [lindex $pRight 1]
    if {$lLeftX < $lRightX} {
        return -1
    }
    if {$lLeftX > $lRightX} {
        return 1
    }
    return [string compare [lindex $pLeft 0] [lindex $pRight 0]]
}

proc ::PageAutoAnnotate::CompareX {pLeft pRight} {
    set lLeftX [lindex $pLeft 1]
    set lRightX [lindex $pRight 1]
    if {$lLeftX < $lRightX} {
        return -1
    }
    if {$lLeftX > $lRightX} {
        return 1
    }
    set lLeftY [lindex $pLeft 2]
    set lRightY [lindex $pRight 2]
    if {$lLeftY < $lRightY} {
        return -1
    }
    if {$lLeftY > $lRightY} {
        return 1
    }
    return [string compare [lindex $pLeft 0] [lindex $pRight 0]]
}

proc ::PageAutoAnnotate::SortSpatial {pRecords} {
    variable RowTolerance
    set lByY [lsort -command ::PageAutoAnnotate::CompareYX $pRecords]
    set lResult {}
    set lRow {}
    set lRowAnchorY 0

    foreach lRecord $lByY {
        set lY [lindex $lRecord 2]
        if {[llength $lRow] == 0} {
            set lRow [list $lRecord]
            set lRowAnchorY $lY
        } elseif {[expr {abs($lY - $lRowAnchorY)}] <= $RowTolerance} {
            lappend lRow $lRecord
        } else {
            set lResult [concat $lResult [lsort -command ::PageAutoAnnotate::CompareX $lRow]]
            set lRow [list $lRecord]
            set lRowAnchorY $lY
        }
    }
    if {[llength $lRow] > 0} {
        set lResult [concat $lResult [lsort -command ::PageAutoAnnotate::CompareX $lRow]]
    }
    return $lResult
}

proc ::PageAutoAnnotate::CompareBucketKeys {pLeft pRight} {
    set lLeftPage [lindex $pLeft 0]
    set lRightPage [lindex $pRight 0]
    if {$lLeftPage < $lRightPage} {
        return -1
    }
    if {$lLeftPage > $lRightPage} {
        return 1
    }
    return [string compare [lindex $pLeft 1] [lindex $pRight 1]]
}

proc ::PageAutoAnnotate::ReadReferenceProperty {pObject} {
    if {[catch {::QuickToolsDbo::String $pObject GetEffectivePropStringValue Reference} lText]} {
        return [list 0 ""]
    }
    return [list 1 [string trim $lText]]
}

proc ::PageAutoAnnotate::CollectPartOccurrences {pDesign pStatus pOccurrencesName} {
    upvar 1 $pOccurrencesName lOccurrences
    array set lOccurrences {}
    if {[catch {set lReused [$pDesign DesignHasReusedSchematics]}]} {
        return "\u65E0\u6CD5\u68C0\u67E5\u539F\u7406\u56FE\u7684\u5C42\u6B21\u590D\u7528\u60C5\u51B5\uFF0C\u5DF2\u505C\u6B62\u91CD\u6392\u3002"
    }
    if {$lReused} {
        return "\u68C0\u6D4B\u5230\u91CD\u590D\u5F15\u7528\u7684\u539F\u7406\u56FE\uFF0C\u65E0\u6CD5\u5B89\u5168\u91CD\u6392\u5C42\u6B21\u5B9E\u4F8B\u7684\u4F4D\u53F7\u3002"
    }
    # Capture may still display occurrence-level Reference values even when
    # DesignHasOccurrenceProperties reports false.  Build the root occurrence
    # and enumerate it unconditionally so mixed instance/occurrence designs do
    # not update only a subset of the visible references.
    if {[catch {set lRootExists [$pDesign IsRootOccurrenceExisting]}]} {
        return "\u65E0\u6CD5\u68C0\u67E5\u8BBE\u8BA1\u7684\u6839\u5C42\u6B21\u5B9E\u4F8B\u3002"
    }
    if {!$lRootExists} {
        set lRoot "NULL"
        if {[catch {set lRoot [$pDesign GetRootOccurrence $pStatus]}] ||
            $lRoot == "NULL" || $lRoot == ""} {
            return "\u65E0\u6CD5\u5EFA\u7ACB\u8BBE\u8BA1\u7684\u6839\u5C42\u6B21\u5B9E\u4F8B\u3002"
        }
    }
    if {[catch {DboDesignOccurrencesIter quickToolsOccurrencesIter $pDesign}]} {
        return "\u65E0\u6CD5\u8BFB\u53D6\u8BBE\u8BA1\u4E2D\u7684\u5C42\u6B21\u5B9E\u4F8B\u3002"
    }
    set lError ""
    if {[catch {
        array set lSeen {}
        while {1} {
            set lOccurrence [::QuickToolsDbo::Next quickToolsOccurrencesIter NextOccurrence]
            if {[::QuickToolsDbo::Null $lOccurrence]} {break}
            if {[info exists lSeen($lOccurrence)]} {error "\u8BFB\u53D6\u5C42\u6B21\u5B9E\u4F8B\u65F6\u91CD\u590D\u8FD4\u56DE\u4E86\u540C\u4E00\u5BF9\u8C61\u3002"}
            set lSeen($lOccurrence) 1
            set lPart [$lOccurrence GetPartInst $pStatus]
            if {![::QuickToolsDbo::Null $lPart]} {
                ::QuickToolsDbo::Check $pStatus GetPartInst
                if {[::OrCADQuickTools::IsPlacedPart $lPart]} {
                    if {[info exists lOccurrences($lPart)]} {
                        error "\u540C\u4E00\u5668\u4EF6\u5BF9\u5E94\u591A\u4E2A\u5C42\u6B21\u5B9E\u4F8B\u3002"
                    }
                    set lOccurrences($lPart) $lOccurrence
                }
            }
        }
    } lReadError]} {
        set lError "\u65E0\u6CD5\u8BFB\u53D6\u8BBE\u8BA1\u4E2D\u7684\u5C42\u6B21\u5B9E\u4F8B\u3002$lReadError"
    }
    catch {rename quickToolsOccurrencesIter {}}
    return $lError
}

proc ::PageAutoAnnotate::SetReference {pPart pReference {pExpected ""}} {
    if {$pExpected eq ""} {set pExpected $pReference}
    if {[catch {::QuickToolsDbo::WriteStrings $pPart SetReference 1 $pReference}]} {return 0}
    set lVisible [::PageAutoAnnotate::ReadReferenceProperty $pPart]
    if {![lindex $lVisible 0] || ![string equal -nocase [lindex $lVisible 1] $pExpected]} {
        if {![::TitleBlockSync::WriteProperty $pPart "Reference" $pExpected]} {
            puts "\u5199\u5165\u4F4D\u53F7\u5C5E\u6027\u5931\u8D25\uFF0C\u76EE\u6807\u4F4D\u53F7\u4E3A $pExpected\u3002"
            return 0
        }
        set lVisible [::PageAutoAnnotate::ReadReferenceProperty $pPart]
    }
    if {![lindex $lVisible 0] || ![string equal -nocase [lindex $lVisible 1] $pExpected]} {
        puts "\u4F4D\u53F7\u56DE\u8BFB\u5931\u8D25\uFF0C\u9884\u671F $pExpected\uFF0C\u5B9E\u9645\u4E3A [lindex $lVisible 1]\u3002"
        return 0
    }
    return 1
}

proc ::PageAutoAnnotate::ApplyReferenceToGroup {pRecords pReference} {
    foreach lRecord $pRecords {
        set lPart [lindex $lRecord 0]
        if {![SetReference $lPart $pReference [ReferenceTarget $pReference [lindex $lRecord 7]]]} {
            return 0
        }
        set lOccurrence [lindex $lRecord 6]
        if {$lOccurrence != "" && $lOccurrence != "NULL" &&
            ![SetReference $lOccurrence $pReference [ReferenceTarget $pReference [lindex $lRecord 8]]]} {
            return 0
        }
        CheckGroupMember $lRecord
    }
    return 1
}

proc ::PageAutoAnnotate::ReadTitleProperty {pTitleBlock pName} {
    if {[catch {::QuickToolsDbo::String $pTitleBlock GetEffectivePropStringValue $pName} lText]} {
        return [list 0 ""]
    }
    return [list 1 [string trim $lText]]
}

proc ::PageAutoAnnotate::ReadPageTitleBlocks {pPage} {
    set lRecords {}
    foreach lTitleBlock [::QuickToolsDbo::Objects $pPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter] {
        set lOldVisibleNumber [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Number"]
        set lOldVisibleCount [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Count"]
        lappend lRecords [list $lTitleBlock $lOldVisibleNumber $lOldVisibleCount]
    }
    return $lRecords
}

proc ::PageAutoAnnotate::ApplyPageNumbers {pPagePlan pPageCount pJournalName} {
    upvar 1 $pJournalName lJournal
    foreach lPageRecord $pPagePlan {
        set lNumber [lindex $lPageRecord 3]
        set lPageName [lindex $lPageRecord 2]
        foreach lTitleRecord [lindex $lPageRecord 5] {
            set lTitleBlock [lindex $lTitleRecord 0]
            foreach {lProperty lValue lOldIndex} [list "Page Number" $lNumber 1 "Page Count" $pPageCount 2] {
                lappend lJournal [list $lTitleBlock $lProperty [lindex [lindex $lTitleRecord $lOldIndex] 1]]
                if {![::TitleBlockSync::WriteProperty $lTitleBlock $lProperty $lValue]} {
                    error "\u65E0\u6CD5\u66F4\u65B0 $lPageName \u6807\u9898\u680F\u4E2D\u7684 $lProperty\u3002"
                }
            }
            set lVisibleNumber [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Number"]
            set lVisibleCount [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Count"]
            if {![lindex $lVisibleNumber 0] || [lindex $lVisibleNumber 1] != $lNumber ||
                ![lindex $lVisibleCount 0] || [lindex $lVisibleCount 1] != $pPageCount} {
                error "$lPageName \u7684\u9875\u7801\u548C\u603B\u9875\u6570\u6821\u9A8C\u5931\u8D25\u3002\n\u9884\u671F\uFF1A$lNumber / $pPageCount\n\u5B9E\u9645\uFF1A[lindex $lVisibleNumber 1] / [lindex $lVisibleCount 1]"
            }
            catch {puts "\u9875\u7801\u6821\u9A8C\u901A\u8FC7\uFF1A$lPageName \u2192 $lNumber / $pPageCount"}
        }
    }
}

proc ::PageAutoAnnotate::RestorePageNumbers {pJournal} {
    set lFailures 0
    for {set i [expr {[llength $pJournal] - 1}]} {$i >= 0} {incr i -1} {
        foreach {lTitleBlock lProperty lOriginal} [lindex $pJournal $i] break
        if {[catch {
            if {![::TitleBlockSync::WriteProperty $lTitleBlock $lProperty $lOriginal]} {error "\u6062\u590D\u539F\u5C5E\u6027\u65F6\u5199\u5165\u5931\u8D25\u3002"}
            set lRestored [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock $lProperty]
            if {![lindex $lRestored 0] || ![string equal [lindex $lRestored 1] $lOriginal]} {
                error "\u6062\u590D\u539F\u5C5E\u6027\u540E\u56DE\u8BFB\u6821\u9A8C\u5931\u8D25\u3002"
            }
        }]} {incr lFailures}
    }
    return $lFailures
}

# NewPagesIter is a database iterator, not the Project Manager's visible order.
# Compare names naturally: P2 < P10, 2 < 10, and Alpha < Beta.
# Refuse empty or naturally equivalent names rather than guessing their order.
proc ::PageAutoAnnotate::CompareNaturalPageNames {pLeft pRight} {
    set lLeft [string trim $pLeft]
    set lRight [string trim $pRight]
    while {$lLeft != "" && $lRight != ""} {
        set lLeftNumber [regexp {^([0-9]+)} $lLeft lMatch lLeftChunk]
        if {!$lLeftNumber} {
            regexp {^([^0-9]+)} $lLeft lMatch lLeftChunk
        }
        set lRightNumber [regexp {^([0-9]+)} $lRight lMatch lRightChunk]
        if {!$lRightNumber} {
            regexp {^([^0-9]+)} $lRight lMatch lRightChunk
        }

        if {$lLeftNumber != $lRightNumber} {
            if {$lLeftNumber} {return -1}
            return 1
        }
        if {$lLeftNumber} {
            regsub {^0+} $lLeftChunk "" lLeftDigits
            regsub {^0+} $lRightChunk "" lRightDigits
            if {$lLeftDigits == ""} {set lLeftDigits "0"}
            if {$lRightDigits == ""} {set lRightDigits "0"}
            set lComparison [expr {[string length $lLeftDigits] - [string length $lRightDigits]}]
            if {$lComparison == 0} {
                set lComparison [string compare $lLeftDigits $lRightDigits]
            }
        } else {
            set lComparison [string compare [string toupper $lLeftChunk] [string toupper $lRightChunk]]
        }
        if {$lComparison < 0} {return -1}
        if {$lComparison > 0} {return 1}
        set lLeft [string range $lLeft [string length $lLeftChunk] end]
        set lRight [string range $lRight [string length $lRightChunk] end]
    }
    if {$lLeft == "" && $lRight == ""} {return 0}
    if {$lLeft == ""} {return -1}
    return 1
}

proc ::PageAutoAnnotate::ComparePageRecords {pLeft pRight} {
    return [::PageAutoAnnotate::CompareNaturalPageNames [lindex $pLeft 2] [lindex $pRight 2]]
}

proc ::PageAutoAnnotate::ResolveNamedPageOrder {pPagePlan pInvalidPagesName} {
    upvar 1 $pInvalidPagesName lInvalidPages

    foreach lPageRecord $pPagePlan {
        set lPageName [string trim [lindex $lPageRecord 2]]
        if {$lPageName == ""} {
            lappend lInvalidPages "\u6709\u9875\u9762\u7684\u9875\u540D\u4E3A\u7A7A\u3002"
        }
    }
    if {[llength $lInvalidPages] > 0} {
        return {}
    }
    set lSortable [lsort -command ::PageAutoAnnotate::ComparePageRecords $pPagePlan]
    set lPreviousName ""
    foreach lPageRecord $lSortable {
        set lPageName [lindex $lPageRecord 2]
        if {$lPreviousName != "" &&
            [::PageAutoAnnotate::CompareNaturalPageNames $lPreviousName $lPageName] == 0} {
            lappend lInvalidPages "$lPageName \u4E0E $lPreviousName \u7684\u6392\u5E8F\u4F4D\u7F6E\u76F8\u540C\uFF0C\u8BF7\u68C0\u67E5\u9875\u540D\u3002"
        }
        set lPreviousName $lPageName
    }
    if {[llength $lInvalidPages] > 0} {return {}}

    set lOrderedPlan {}
    set lNewNumber 0
    foreach lPageRecord $lSortable {
        incr lNewNumber
        lappend lOrderedPlan [lreplace $lPageRecord 3 3 $lNewNumber]
    }
    return $lOrderedPlan
}

proc ::PageAutoAnnotate::CollectDesign {pDesign pStatus pMode pRecordsName pPrefixName pOldReferenceName pOrderName pExistingName pPagesName pInvalidPagesName pSkippedGroupsName pStatsName} {
    upvar 1 $pRecordsName lGroupRecords
    upvar 1 $pPrefixName lGroupPrefix
    upvar 1 $pOldReferenceName lGroupOldReference
    upvar 1 $pOrderName lGroupOrder
    upvar 1 $pExistingName lExistingOwners
    upvar 1 $pPagesName lPageOccurrences
    upvar 1 $pInvalidPagesName lInvalidPages
    upvar 1 $pSkippedGroupsName lSkippedGroups
    upvar 1 $pStatsName lStats

    array set lGroupRecords {}
    array set lGroupPrefix {}
    array set lGroupOldReference {}
    array set lExistingOwners {}
    array set lPageOccurrences {}
    array set lSkippedGroups {}
    set lGroupOrder {}
    set lInvalidPages {}
    set lPageCount 0
    set lPartCount 0
    set lSkippedCount 0

    array set lPartOccurrences {}
    set lOccurrenceError [::PageAutoAnnotate::CollectPartOccurrences $pDesign $pStatus lPartOccurrences]
    if {$lOccurrenceError != ""} {
        lappend lInvalidPages $lOccurrenceError
        set lStats [list 0 0 0]
        return 0
    }
    set lOccurrenceMode [expr {[array size lPartOccurrences] > 0}]

    foreach lPageRecord [::QuickToolsDbo::SchematicPages $pDesign] {
        set lPage [lindex $lPageRecord 1]
        incr lPageCount
        set lPageName [::TitleBlockSync::GetObjectString $lPage GetName]
        if {$lPageName eq ""} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u540D\u3002"}
        set lPageNumber [::PageReferenceFix::GetCurrentPageNumber $lPage $pStatus]
        if {$lPageNumber <= 0} {
            lappend lInvalidPages "$lPageName \u7F3A\u5C11\u6709\u6548\u7684\u9875\u7801\uFF08Page Number\uFF09\u3002"
        } else {
            lappend lPageOccurrences($lPageNumber) $lPageName
        }
        if {[catch {::QuickToolsDbo::Objects $lPage NewPartInstsIter NextPartInst delete_DboPagePartInstsIter} lParts]} {
            error "\u65E0\u6CD5\u8BFB\u53D6 $lPageName \u7684\u5668\u4EF6\u3002$lParts"
        }
        foreach lPart $lParts {
            if {![::OrCADQuickTools::IsPlacedPart $lPart]} {
                incr lSkippedCount
                continue
            }
            set lPartReference [::PageReferenceFix::GetReference $lPart]
            if {$lPartReference eq ""} {error "$lPageName \u4E2D\u6709\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u3002"}
            set lOccurrence ""
            set lOccurrenceReference ""
            if {[info exists lPartOccurrences($lPart)]} {
                set lOccurrence $lPartOccurrences($lPart)
                set lOccurrenceValue [::PageAutoAnnotate::ReadReferenceProperty $lOccurrence]
                if {![lindex $lOccurrenceValue 0] || [lindex $lOccurrenceValue 1] eq ""} {
                    error "$lPageName \u4E2D\u7684 $lPartReference \u65E0\u6CD5\u8BFB\u53D6\u5C42\u6B21\u5B9E\u4F8B\u4F4D\u53F7\u3002"
                }
                set lOccurrenceReference [lindex $lOccurrenceValue 1]
            } elseif {$lOccurrenceMode} {
                error "$lPageName \u4E2D\u7684 $lPartReference \u7F3A\u5C11\u5BF9\u5E94\u7684\u5C42\u6B21\u5B9E\u4F8B\u3002"
            }
            set lOldReference $lPartReference
            if {$lOccurrenceReference ne ""} {set lOldReference $lOccurrenceReference}
            if {[catch {
                foreach {lBase lSuffix lAssigned} [ReferenceForm $lOldReference] break
                set lInstanceBase [lindex [ReferenceForm $lPartReference] 0]
            } lError]} {error "$lPageName\uFF1A$lError"}
            set lPrefix [GetPrefix $lBase]
            set lReferenceKey [list $lPrefix [string toupper $lBase]]
            set lGroupKey $lReferenceKey
            if {!$lAssigned} {lappend lGroupKey $lPart}
            if {![info exists lGroupRecords($lGroupKey)]} {
                set lGroupPrefix($lGroupKey) $lPrefix
                set lGroupOldReference($lGroupKey) $lBase
                lappend lGroupOrder $lGroupKey
            }
            foreach {lX lY} [GetCoordinates $lPart $pStatus] break
            lappend lGroupRecords($lGroupKey) [list $lPart $lPageNumber $lPageName $lX $lY $lPage $lOccurrence $lPartReference $lOccurrenceReference]
            # Record the page of each alias, including units on other sheets.
            set lOwner [list $lGroupKey $lPageNumber $lPageName]
            lappend lExistingOwners($lReferenceKey) $lOwner
            set lInstanceKey [list [GetPrefix $lInstanceBase] [string toupper $lInstanceBase]]
            if {$lInstanceKey ne $lReferenceKey} {lappend lExistingOwners($lInstanceKey) $lOwner}
            incr lPartCount
        }
    }
    foreach key $lGroupOrder {
        if {[catch {ConfirmGroup $lGroupRecords($key) skipReason} members]} {
            set pageNames {}
            foreach record $lGroupRecords($key) {lappend pageNames [lindex $record 2]}
            set pages [join [lsort -unique $pageNames] { / }]
            lappend lInvalidPages "$lGroupOldReference($key)\uFF08$pages\uFF09\uFF1A$members"
        } elseif {$skipReason ne ""} {
            set lSkippedGroups($key) $skipReason
        } else {
            set lGroupRecords($key) $members
        }
    }
    set lStats [list $lPageCount $lPartCount $lSkippedCount]
    if {$pMode == "all" && $lPageCount == 0} {
        return 0
    }
    foreach lPageNumber [array names lPageOccurrences] {
        if {[llength $lPageOccurrences($lPageNumber)] > 1} {
            lappend lInvalidPages "\u9875\u7801 $lPageNumber \u91CD\u590D\uFF0C\u8BF7\u68C0\u67E5 [join $lPageOccurrences($lPageNumber) { / }]\u3002"
        }
    }
    return 1
}

# Reassigned groups vacate their old numbers, even for swaps and linked units.
# All other owners keep their instance and occurrence numbers.
proc ::PageAutoAnnotate::ReservedPages {key ownersName selectedName} {
    upvar 1 $ownersName owners $selectedName selected
    if {![info exists owners($key)]} {return {}}
    set pages {}
    foreach owner $owners($key) {
        foreach {group number name} $owner break
        if {![info exists selected($group)]} {
            lappend pages "\u7B2C $number \u9875\uFF08$name\uFF09"
        }
    }
    return [lsort -unique -dictionary $pages]
}

proc ::PageAutoAnnotate::RestoreOriginalReferences {pPlan pRecordsName} {
    upvar 1 $pRecordsName lGroupRecords
    set lFailures 0
    foreach lItem $pPlan {
        set lGroupKey [lindex $lItem 0]
        foreach lRecord $lGroupRecords($lGroupKey) {
            set lOld [lindex $lRecord 7]
            if {[catch {SetReference [lindex $lRecord 0] [lindex [ReferenceForm $lOld] 0] $lOld} lOK] || !$lOK} {
                incr lFailures
            }
            set lOccurrence [lindex $lRecord 6]
            set lOld [lindex $lRecord 8]
            if {$lOccurrence != "" && $lOccurrence != "NULL" &&
                ([catch {SetReference $lOccurrence [lindex [ReferenceForm $lOld] 0] $lOld} lOK] || !$lOK)} {
                incr lFailures
            }
            if {[catch {CheckGroupMember $lRecord}]} {incr lFailures}
        }
    }
    return $lFailures
}

proc ::PageAutoAnnotate::Run {pMode} {
    variable Busy
    if {[info exists Busy] && $Busy} {return}
    set Busy 1
    set title "\u91CD\u6392\u5668\u4EF6\u4F4D\u53F7"
    set code [catch {
        if {$pMode eq "pages"} {
            set title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570"
            ResetPageNumbers
        } else {
            Reannotate $pMode
        }
    } message]
    set Busy 0
    if {$code} {
        if {$pMode eq "pages"} {
            set message "\u9875\u7801\u91CD\u7F6E\u672A\u5B8C\u6210\u3002\u8BF7\u68C0\u67E5\u539F\u7406\u56FE\u548C\u6807\u9898\u680F\u3002\n\n$message"
        } else {
            set message "\u4F4D\u53F7\u91CD\u6392\u672A\u5B8C\u6210\u3002\u8BF7\u68C0\u67E5\u8BBE\u8BA1\u548C\u539F\u7406\u56FE\u9875\u3002\n\n$message"
        }
        catch {tk_messageBox -type ok -icon error -title $title -message $message}
    }
}

proc ::PageAutoAnnotate::Reannotate {pMode} {
    set lTitle "\u91CD\u6392\u5668\u4EF6\u4F4D\u53F7"
    set lDesign [::TitleBlockSync::GetActiveDesign]
    if {$lDesign == "NULL" || $lDesign == ""} {
        catch {tk_messageBox -type ok -icon warning -title $lTitle \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u91CD\u6392\u4F4D\u53F7\u7684\u8BBE\u8BA1\u3002"}
        puts "\u4F4D\u53F7\u91CD\u6392\uFF1A\u672A\u627E\u5230\u6D3B\u52A8\u8BBE\u8BA1\u3002"
        return
    }

    set lCurrentPage "NULL"
    catch {set lCurrentPage [GetActivePage]}
    if {$pMode == "current" && ($lCurrentPage == "NULL" || $lCurrentPage == "")} {
        catch {tk_messageBox -type ok -icon warning -title $lTitle \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u91CD\u6392\u4F4D\u53F7\u7684\u539F\u7406\u56FE\u9875\u3002"}
        return
    }

    set lStatus [DboState]
    set lCurrentPageName ""
    set lCurrentPageNumber 0
    if {$pMode == "current"} {
        set lCurrentPageName [::TitleBlockSync::GetObjectString $lCurrentPage "GetName"]
        if {[catch {::PageReferenceFix::GetCurrentPageNumber $lCurrentPage $lStatus} lCurrentPageNumber] ||
            $lCurrentPageNumber <= 0} {
            catch {$lStatus -delete}
            catch {tk_messageBox -type ok -icon error -title $lTitle \
                -message "\u65E0\u6CD5\u786E\u5B9A\u5F53\u524D\u9875\u7801\uFF0C\u8BF7\u68C0\u67E5\u6807\u9898\u680F\u4E2D\u7684 Page Number\u3002"}
            return
        }
    }

    array set lGroupRecords {}
    array set lGroupPrefix {}
    array set lGroupOldReference {}
    array set lExistingOwners {}
    array set lPageOccurrences {}
    array set lSkippedGroups {}
    set lGroupOrder {}
    set lInvalidPages {}
    set lStats {}
    set lReadCode [catch {::PageAutoAnnotate::CollectDesign $lDesign $lStatus $pMode \
        lGroupRecords lGroupPrefix lGroupOldReference lGroupOrder \
        lExistingOwners lPageOccurrences lInvalidPages lSkippedGroups lStats} lReadResult]
    if {$lReadCode || !$lReadResult} {
        catch {$lStatus -delete}
        set lDetail [join $lInvalidPages {, }]
        if {$lReadCode} {set lDetail $lReadResult}
        if {$lDetail == ""} {set lDetail "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u9762\u3002"}
        catch {tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u8BFB\u53D6\u8BBE\u8BA1\u5931\u8D25\uFF0C\u672A\u4F5C\u4EFB\u4F55\u4FEE\u6539\u3002\n\n$lDetail"}
        return
    }

    if {[llength $lInvalidPages] > 0} {
        catch {$lStatus -delete}
        catch {tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u4F4D\u53F7\u91CD\u6392\u5DF2\u505C\u6B62\uFF0C\u672A\u4F5C\u4EFB\u4F55\u4FEE\u6539\u3002\u8BF7\u68C0\u67E5\u4EE5\u4E0B\u9879\u76EE\u3002\n\n[join $lInvalidPages "\n"]"}
        return
    }

    array set lBuckets {}
    array set lSelectedGroups {}
    array set lAnchorPageName {}
    set lSkippedInScope {}
    foreach lGroupKey $lGroupOrder {
        set lAnchor ""
        foreach lRecord $lGroupRecords($lGroupKey) {
            set lPageNumber [lindex $lRecord 1]
            set lPageName [lindex $lRecord 2]
            set lX [lindex $lRecord 3]
            set lY [lindex $lRecord 4]
            if {$pMode == "current" &&
                !($lPageNumber == $lCurrentPageNumber && [string equal $lPageName $lCurrentPageName])} {
                continue
            }
            if {$lPageNumber <= 0} {
                continue
            }
            if {$lAnchor == "" ||
                $lPageNumber < [lindex $lAnchor 0] ||
                ($lPageNumber == [lindex $lAnchor 0] && $lY < [lindex $lAnchor 3]) ||
                ($lPageNumber == [lindex $lAnchor 0] && $lY == [lindex $lAnchor 3] && $lX < [lindex $lAnchor 2])} {
                set lAnchor [list $lPageNumber $lPageName $lX $lY]
            }
        }
        if {$lAnchor != ""} {
            if {[info exists lSkippedGroups($lGroupKey)]} {
                set lRecord [lindex $lGroupRecords($lGroupKey) 0]
                set lRef [lindex $lRecord 8]
                if {$lRef eq ""} {set lRef [lindex $lRecord 7]}
                lappend lSkippedInScope "[lindex $lAnchor 1] / $lRef: $lSkippedGroups($lGroupKey)"
                continue
            }
            set lSelectedGroups($lGroupKey) 1
            set lPageNumber [lindex $lAnchor 0]
            set lPageName [lindex $lAnchor 1]
            set lPrefix $lGroupPrefix($lGroupKey)
            set lBucketKey [list $lPageNumber $lPrefix]
            lappend lBuckets($lBucketKey) [list $lGroupKey [lindex $lAnchor 2] [lindex $lAnchor 3]]
            set lAnchorPageName($lGroupKey) $lPageName
        }
    }

    set lSkipSummary ""
    if {[llength $lSkippedInScope]} {
        foreach lSkipped $lSkippedInScope {puts "\u4F4D\u53F7\u91CD\u6392\u9884\u89C8\uFF1A\u4FDD\u7559 $lSkipped"}
        set lSkipSummary "\n\u4FDD\u7559\u539F\u4F4D\u53F7\uFF1A[llength $lSkippedInScope] \u4E2A\n[join [lrange $lSkippedInScope 0 4] \n]"
        if {[llength $lSkippedInScope] > 5} {append lSkipSummary "\n\u5176\u4F59\u6761\u76EE\u8BF7\u67E5\u770B\u547D\u4EE4\u7A97\u53E3\u3002"}
    }
    if {[array size lSelectedGroups] == 0} {
        catch {$lStatus -delete}
        catch {tk_messageBox -type ok -icon warning -title $lTitle \
            -message "\u5F53\u524D\u8303\u56F4\u5185\u6CA1\u6709\u53EF\u91CD\u6392\u7684\u5668\u4EF6\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002$lSkipSummary"}
        return
    }

    # Log only numbers actually reached during planning. A cancelled preview
    # or an exhausted range must not leave a partially renumbered design.
    set lOccupiedCount 0
    set lPlan {}
    set lPlanError ""
    foreach lBucketKey [lsort -command ::PageAutoAnnotate::CompareBucketKeys [array names lBuckets]] {
        set lPageNumber [lindex $lBucketKey 0]
        set lPrefix [lindex $lBucketKey 1]
        set lSorted [::PageAutoAnnotate::SortSpatial $lBuckets($lBucketKey)]
        set lMaxPerPrefix [expr {$::PageReferenceFix::NumbersPerPage - 1}]
        if {[llength $lSorted] > $lMaxPerPrefix} {
            set lPlanError "\u7B2C $lPageNumber \u9875\u9700\u8981 [llength $lSorted] \u4E2A $lPrefix \u4F4D\u53F7\uFF0C\u8D85\u8FC7\u6BCF\u9875 $lMaxPerPrefix \u4E2A\u7684\u4E0A\u9650\u3002"
            break
        }
        set lSequence 1
        set lReservedInRange 0
        foreach lSpatialRecord $lSorted {
            set lGroupKey [lindex $lSpatialRecord 0]
            while {$lSequence <= $lMaxPerPrefix} {
                set lNewReference "${lPrefix}[expr {$lPageNumber * $::PageReferenceFix::NumbersPerPage + $lSequence}]"
                set lOccupiedPages [ReservedPages [list $lPrefix $lNewReference] lExistingOwners lSelectedGroups]
                if {![llength $lOccupiedPages]} {break}
                incr lReservedInRange
                ::OrCADQuickTools::Log "\u4F4D\u53F7\u91CD\u6392\u9884\u89C8\uFF1A\u8DF3\u8FC7 $lNewReference\uFF0C\u5DF2\u7531[join $lOccupiedPages "\u3001"]\u5360\u7528\u3002"
                incr lSequence
            }
            if {$lSequence > $lMaxPerPrefix} {
                set lFree [expr {$lMaxPerPrefix - $lReservedInRange}]
                set lPlanError "\u7B2C $lPageNumber \u9875\u7684 $lPrefix \u53F7\u6BB5\u4E0D\u8DB3\uFF0C\u9700\u8981 [llength $lSorted] \u4E2A\uFF0C\u53EF\u7528 $lFree \u4E2A\u3002\n\u8BF7\u5728\u65E5\u5FD7\u4E2D\u67E5\u770B\u88AB\u5360\u7528\u7684\u4F4D\u53F7\u548C\u6240\u5728\u9875\u3002"
                break
            }
            lappend lPlan [list $lGroupKey $lGroupOldReference($lGroupKey) $lNewReference $lPrefix $lPageNumber $lAnchorPageName($lGroupKey)]
            incr lSequence
        }
        incr lOccupiedCount $lReservedInRange
        if {$lPlanError ne ""} {break}
    }
    if {$lOccupiedCount} {
        append lSkipSummary "\n\u8DF3\u8FC7\u5DF2\u5360\u7528\u7684\u4F4D\u53F7\uFF1A$lOccupiedCount \u4E2A\uFF08\u8BE6\u89C1\u65E5\u5FD7\uFF09"
    }
    if {$lPlanError != ""} {
        catch {$lStatus -delete}
        catch {tk_messageBox -type ok -icon error -title $lTitle \
            -message "$lPlanError\n\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002"}
        return
    }

    array set lPlannedTargets {}
    foreach lItem $lPlan {
        set lTargetKey [list [lindex $lItem 3] [string toupper [lindex $lItem 2]]]
        if {[info exists lPlannedTargets($lTargetKey)]} {
            set lPlanError "\u76EE\u6807\u4F4D\u53F7 [lindex $lItem 2] \u5728\u91CD\u6392\u8BA1\u5212\u4E2D\u91CD\u590D\u51FA\u73B0\u3002"
            break
        }
        set lPlannedTargets($lTargetKey) [lindex $lItem 0]
        if {[info exists lExistingOwners($lTargetKey)]} {
            foreach lOwner $lExistingOwners($lTargetKey) {
                if {![info exists lSelectedGroups([lindex $lOwner 0])]} {
                    set lPlanError "\u76EE\u6807\u4F4D\u53F7 [lindex $lItem 2] \u4ECD\u88AB\u91CD\u6392\u8303\u56F4\u5916\u7684\u7B2C [lindex $lOwner 1] \u9875\uFF08[lindex $lOwner 2]\uFF09\u5360\u7528\u3002"
                    break
                }
            }
        }
        if {$lPlanError != ""} {
            break
        }
    }
    if {$lPlanError != ""} {
        catch {$lStatus -delete}
        catch {tk_messageBox -type ok -icon error -title $lTitle \
            -message "$lPlanError\n\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002"}
        return
    }

    set lObjectCount 0
    foreach lItem $lPlan {
        incr lObjectCount [llength $lGroupRecords([lindex $lItem 0])]
    }
    if {$pMode == "all"} {
        set lScopeText "\u5168\u90E8\u539F\u7406\u56FE\u9875"
        set lWarningText "\u5C06\u6309\u73B0\u6709\u9875\u7801\u91CD\u6392\u5168\u90E8\u9875\u9762\u7684\u5668\u4EF6\u4F4D\u53F7\uFF0C\u9875\u7801\u548C\u603B\u9875\u6570\u4FDD\u6301\u4E0D\u53D8\u3002"
        set lScopePageCount [lindex $lStats 0]
    } else {
        set lScopeText "\u7B2C $lCurrentPageNumber \u9875\uFF08$lCurrentPageName\uFF09"
        set lWarningText "\u5C06\u91CD\u6392\u5F53\u524D\u9875\u5668\u4EF6\u4F4D\u53F7\u3002\u540C\u4E00\u5C01\u88C5\u7684\u8DE8\u9875\u5355\u5143\u4F1A\u540C\u6B65\u66F4\u65B0\u3002"
        set lScopePageCount 1
    }
    set lSkippedCount [lindex $lStats 2]
    set lConfirmation "cancel"
    catch {set lConfirmation [tk_messageBox -type okcancel -default cancel -icon warning \
        -title $lTitle \
        -message "$lWarningText\n\n\u8303\u56F4\uFF1A$lScopeText\n\u9875\u6570\uFF1A$lScopePageCount\n\u8BA1\u5212\u91CD\u6392\u4F4D\u53F7\uFF1A[llength $lPlan] \u4E2A\n\u5668\u4EF6\u5355\u5143\uFF1A$lObjectCount \u4E2A\n\u8BBE\u8BA1\u4E2D\u4E0D\u53C2\u4E0E\u7F16\u53F7\u7684\u5BF9\u8C61\uFF1A$lSkippedCount \u4E2A$lSkipSummary\n\u6392\u5E8F\uFF1A\u4ECE\u5DE6\u5230\u53F3\uFF0C\u518D\u4ECE\u4E0A\u5230\u4E0B\n\n\u8BF7\u786E\u8BA4\u5DF2\u5907\u4EFD\u8BBE\u8BA1\u3002\u662F\u5426\u7EE7\u7EED\uFF1F"]}
    if {$lConfirmation != "ok"} {
        catch {$lStatus -delete}
        puts "\u4F4D\u53F7\u91CD\u6392\u5DF2\u53D6\u6D88\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002"
        return
    }

    array set lTemporaryReferences {}
    set lTemporaryNumber 900000000
    foreach lItem $lPlan {
        set lGroupKey [lindex $lItem 0]
        set lPrefix [lindex $lItem 3]
        while {1} {
            set lTemporaryReference "${lPrefix}${lTemporaryNumber}"
            set lTemporaryKey [list $lPrefix [string toupper $lTemporaryReference]]
            incr lTemporaryNumber
            if {![info exists lExistingOwners($lTemporaryKey)] &&
                ![info exists lPlannedTargets($lTemporaryKey)]} {
                break
            }
        }
        set lTemporaryReferences($lGroupKey) $lTemporaryReference
    }

    catch {$lStatus -delete}
    set lAttempted {}
    set lFinalPhase 0
    if {[catch {
        foreach lItem $lPlan {
            set lGroupKey [lindex $lItem 0]
            lappend lAttempted $lItem
            if {![::PageAutoAnnotate::ApplyReferenceToGroup $lGroupRecords($lGroupKey) $lTemporaryReferences($lGroupKey)]} {
                error "\u5206\u914D\u4E34\u65F6\u4F4D\u53F7\u5931\u8D25\uFF0C\u539F\u4F4D\u53F7\u4E3A [lindex $lItem 1]\u3002"
            }
        }
        set lFinalPhase 1
        foreach lItem $lPlan {
            set lGroupKey [lindex $lItem 0]
            set lNewReference [lindex $lItem 2]
            if {![::PageAutoAnnotate::ApplyReferenceToGroup $lGroupRecords($lGroupKey) $lNewReference]} {
                error "\u5199\u5165\u76EE\u6807\u4F4D\u53F7 $lNewReference \u5931\u8D25\u3002"
            }
        }
        foreach lItem $lPlan {
            set lTarget [lindex $lItem 2]
            foreach lRecord $lGroupRecords([lindex $lItem 0]) {
                set lPartValue [::PageAutoAnnotate::ReadReferenceProperty [lindex $lRecord 0]]
                set lExpected [ReferenceTarget $lTarget [lindex $lRecord 7]]
                if {![lindex $lPartValue 0] || ![string equal -nocase [lindex $lPartValue 1] $lExpected]} {
                    error "[lindex $lRecord 2] \u7684\u5668\u4EF6\u5B9E\u4F8B\u4F4D\u53F7\u6821\u9A8C\u5931\u8D25\uFF0C\u9884\u671F $lExpected\uFF0C\u5B9E\u9645\u4E3A [lindex $lPartValue 1]\u3002"
                }
                set lOccurrence [lindex $lRecord 6]
                if {$lOccurrence != "" && $lOccurrence != "NULL"} {
                    set lVisibleValue [::PageAutoAnnotate::ReadReferenceProperty $lOccurrence]
                    set lExpected [ReferenceTarget $lTarget [lindex $lRecord 8]]
                    if {![lindex $lVisibleValue 0] || ![string equal -nocase [lindex $lVisibleValue 1] $lExpected]} {
                        error "[lindex $lRecord 2] \u7684\u5C42\u6B21\u5B9E\u4F8B\u4F4D\u53F7\u6821\u9A8C\u5931\u8D25\uFF0C\u9884\u671F $lExpected\uFF0C\u5B9E\u9645\u4E3A [lindex $lVisibleValue 1]\u3002"
                    }
                }
                CheckGroupMember $lRecord
            }
        }
    } lOperationError]} {
        # Free original refdes before restoration if final writes had begun.
        # Continue the restore even when one temporary write fails.
        if {$lFinalPhase} {
            foreach lItem $lAttempted {
                set lGroupKey [lindex $lItem 0]
                catch {::PageAutoAnnotate::ApplyReferenceToGroup $lGroupRecords($lGroupKey) $lTemporaryReferences($lGroupKey)}
            }
        }
        set lRestoreFailures [::PageAutoAnnotate::RestoreOriginalReferences $lAttempted lGroupRecords]
        catch {Menu "View::Zoom::Redraw"}
        catch {tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u4F4D\u53F7\u91CD\u6392\u5931\u8D25\u3002$lOperationError\n\n\u5DF2\u5C1D\u8BD5\u6062\u590D\u539F\u4F4D\u53F7\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"}
        puts "\u4F4D\u53F7\u91CD\u6392\u5931\u8D25\uFF1A$lOperationError \u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"
        return
    }

    catch {Menu "View::Zoom::Redraw"}
    catch {tk_messageBox -type ok -icon info -title $lTitle \
        -message "\u4F4D\u53F7\u91CD\u6392\u5B8C\u6210\u3002\n\n\u8303\u56F4\uFF1A$lScopeText\n\u5DF2\u91CD\u6392\u4F4D\u53F7\uFF1A[llength $lPlan] \u4E2A\n\u5668\u4EF6\u5355\u5143\uFF1A$lObjectCount \u4E2A\n\u8BBE\u8BA1\u4E2D\u4E0D\u53C2\u4E0E\u7F16\u53F7\u7684\u5BF9\u8C61\uFF1A$lSkippedCount \u4E2A$lSkipSummary\n\n\u8BF7\u68C0\u67E5\u7ED3\u679C\u540E\u4FDD\u5B58\u8BBE\u8BA1\u3002"}
    puts "\u4F4D\u53F7\u91CD\u6392\u5B8C\u6210\uFF1A$lScopeText\uFF0C\u5171 $lScopePageCount \u9875\uFF0C\u91CD\u6392 [llength $lPlan] \u4E2A\u4F4D\u53F7\uFF0C\u6D89\u53CA $lObjectCount \u4E2A\u5355\u5143\uFF0C\u8DF3\u8FC7 $lOccupiedCount \u4E2A\u5DF2\u5360\u7528\u4F4D\u53F7\u3002"
}

proc ::PageAutoAnnotate::RunCurrent {} {
    ::PageAutoAnnotate::Run current
}

proc ::PageAutoAnnotate::RunAll {} {
    ::PageAutoAnnotate::Run all
}

proc ::PageAutoAnnotate::RunPageNumbers {} {
    ::PageAutoAnnotate::Run pages
}

proc ::PageAutoAnnotate::ResetPageNumbers {} {
    set lDesign [::TitleBlockSync::GetActiveDesign]
    if {$lDesign == "NULL" || $lDesign == ""} {
        catch {tk_messageBox -type ok -icon warning -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u91CD\u7F6E\u9875\u7801\u7684\u8BBE\u8BA1\u3002"}
        return
    }

    set lPagePlan {}
    set lInvalidPages {}
    if {[catch {
        foreach lPageRecord [::QuickToolsDbo::SchematicPages $lDesign] {
            foreach {lSchematic lPage} $lPageRecord break
            set lPageName [::TitleBlockSync::GetObjectString $lPage GetName]
            if {[catch {::PageAutoAnnotate::ReadPageTitleBlocks $lPage} lTitleRecords]} {
                error "\u65E0\u6CD5\u8BFB\u53D6 $lPageName \u7684\u6807\u9898\u680F\u3002$lTitleRecords"
            }
            if {![llength $lTitleRecords]} {
                lappend lInvalidPages "$lPageName \u7F3A\u5C11\u6807\u9898\u680F\u3002"
            }
            foreach lTitleRecord $lTitleRecords {
                if {![lindex [lindex $lTitleRecord 1] 0] || ![lindex [lindex $lTitleRecord 2] 0]} {
                    lappend lInvalidPages "\u65E0\u6CD5\u8BFB\u53D6 $lPageName \u6807\u9898\u680F\u4E2D\u7684\u9875\u7801\u6216\u603B\u9875\u6570\u3002"
                    break
                }
            }
            lappend lPagePlan [list $lSchematic $lPage $lPageName 0 0 $lTitleRecords]
        }
    } lReadError]} {lappend lInvalidPages $lReadError}

    if {[llength $lInvalidPages] == 0} {
        set lPagePlan [::PageAutoAnnotate::ResolveNamedPageOrder \
            $lPagePlan lInvalidPages]
    }
    if {[llength $lPagePlan] == 0 || [llength $lInvalidPages] > 0} {
        set lDetail [join $lInvalidPages \n]
        if {$lDetail == ""} {set lDetail "\u672A\u627E\u5230\u539F\u7406\u56FE\u9875\u3002"}
        catch {tk_messageBox -type ok -icon error -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u65E0\u6CD5\u91CD\u7F6E\u9875\u7801\uFF0C\u672A\u4F5C\u4EFB\u4F55\u4FEE\u6539\u3002\n\n$lDetail"}
        return
    }

    set lPreview ""
    set lIndex 0
    foreach lPageRecord $lPagePlan {
        incr lIndex
        puts "\u9875\u7801\u91CD\u7F6E\u9884\u89C8\uFF1A\u7B2C $lIndex \u9875 \u2192 [lindex $lPageRecord 2]"
        if {$lIndex <= 8} {append lPreview "\n$lIndex. [lindex $lPageRecord 2]"}
    }
    if {$lIndex > 8} {
        append lPreview "\n\u53E6\u6709 [expr {$lIndex - 8}] \u9875\uFF0C\u5B8C\u6574\u987A\u5E8F\u89C1\u547D\u4EE4\u7A97\u53E3\u3002"
    }
    set lConfirmation "cancel"
    catch {set lConfirmation [tk_messageBox -type okcancel -default cancel -icon warning \
        -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
        -message "\u672C\u6B21\u4EC5\u91CD\u7F6E\u9875\u7801\uFF08Page Number\uFF09\u548C\u603B\u9875\u6570\uFF08Page Count\uFF09\uFF0C\u4E0D\u4FEE\u6539\u5668\u4EF6\u4F4D\u53F7\u3002\n\n\u5171 [llength $lPagePlan] \u9875\uFF0C\u65B0\u7684\u9875\u9762\u987A\u5E8F\u5982\u4E0B\u3002$lPreview\n\n\u8BF7\u786E\u8BA4\u5DF2\u5907\u4EFD\u8BBE\u8BA1\u3002\u662F\u5426\u7EE7\u7EED\uFF1F"]}
    if {$lConfirmation != "ok"} {
        puts "\u5DF2\u53D6\u6D88\u91CD\u7F6E\u9875\u7801\u3002"
        return
    }

    set lJournal {}
    if {[catch {::PageAutoAnnotate::ApplyPageNumbers $lPagePlan [llength $lPagePlan] lJournal} lError]} {
        set lRestoreFailures [::PageAutoAnnotate::RestorePageNumbers $lJournal]
        catch {Menu "View::Zoom::Redraw"}
        catch {tk_messageBox -type ok -icon error -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u91CD\u7F6E\u9875\u7801\u5931\u8D25\u3002$lError\n\n\u5DF2\u5C1D\u8BD5\u6062\u590D\u539F\u9875\u7801\u548C\u603B\u9875\u6570\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"}
        puts "\u9875\u7801\u91CD\u7F6E\u5931\u8D25\uFF1A$lError \u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"
        return
    }

    catch {Menu "View::Zoom::Redraw"}
    catch {tk_messageBox -type ok -icon info -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
        -message "\u9875\u7801\u548C\u603B\u9875\u6570\u5DF2\u66F4\u65B0\uFF0C\u5171 [llength $lPagePlan] \u9875\u3002\n\u5668\u4EF6\u4F4D\u53F7\u672A\u4FEE\u6539\u3002\n\n\u8BF7\u6838\u5BF9\u7ED3\u679C\u540E\u4FDD\u5B58\u8BBE\u8BA1\u3002"}
    puts "\u9875\u7801\u91CD\u7F6E\u5B8C\u6210\uFF0C\u5171\u66F4\u65B0 [llength $lPagePlan] \u9875\u3002"
}

# -----------------------------------------------------------------------------
# Export the selected parts' pins and connected nets to an Excel workbook.
# The schematic is read only.  A pure Tcl 8.4 writer creates the standard
# Open XML .xlsx package without Excel, WPS automation, PowerShell, or any
# external process.
# -----------------------------------------------------------------------------

namespace eval ::SelectedPinNetExport {
    if {![info exists Busy]} {variable Busy 0}
}

proc ::SelectedPinNetExport::Enabler {} {
    return [::OrCADQuickTools::HasSelectedPart]
}


proc ::SelectedPinNetExport::GetDefaultLocation {} {
    set lDirectory [pwd]
    set lBaseName "Selected_Pin_Net"

    set lDesign "NULL"
    catch {set lDesign [GetActivePMDesign]}
    if {$lDesign != "NULL" && $lDesign != ""} {
        set lDesignName [::TitleBlockSync::GetObjectString $lDesign "GetName"]
        if {$lDesignName != ""} {
            set lCandidateDirectory [file dirname $lDesignName]
            if {[file isdirectory $lCandidateDirectory]} {
                set lDirectory $lCandidateDirectory
            }
            set lCandidateBase [file rootname [file tail $lDesignName]]
            if {$lCandidateBase != ""} {
                set lBaseName "${lCandidateBase}_Selected_Pin_Net"
            }
        }
    }

    set lTimestamp [clock format [clock seconds] -format "%Y%m%d_%H%M%S"]
    return [list $lDirectory "${lBaseName}_${lTimestamp}.xlsx"]
}

proc ::SelectedPinNetExport::ChooseOutputFile {} {
    foreach {lInitialDirectory lInitialFile} [::SelectedPinNetExport::GetDefaultLocation] break

    if {[catch {package require Tk}]} {
        return [file join $lInitialDirectory $lInitialFile]
    }
    set lOutputFile [tk_getSaveFile \
        -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" \
        -initialdir $lInitialDirectory \
        -initialfile $lInitialFile \
        -defaultextension ".xlsx" \
        -filetypes [list [list "Excel \u5DE5\u4F5C\u7C3F" ".xlsx"] [list "\u6240\u6709\u6587\u4EF6" "*"]]]
    return $lOutputFile
}

proc ::SelectedPinNetExport::Run {} {
    variable Busy
    if {$Busy} {return}
    set Busy 1
    set code [catch {Execute} message]
    set Busy 0
    if {$code} {
        set logFile [::OrCADQuickTools::TempPath OrCADPinNetExport.log]
        set channel ""
        set details ""
        if {$logFile ne "" && ![catch {
            set channel [open $logFile w]
            fconfigure $channel -encoding utf-8
            puts $channel $message
            close $channel
            set channel ""
        }]} {set details "\n\n\u8BCA\u65AD\u65E5\u5FD7\uFF1A\n$logFile"}
        if {$channel ne ""} {catch {close $channel}}
        catch {tk_messageBox -type ok -icon error -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" -message "\u5BFC\u51FA\u5931\u8D25\u3002\n$message$details"}
        puts "\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868\u5BFC\u51FA\u5931\u8D25\u3002$message"
    }
}

proc ::SelectedPinNetExport::Execute {} {
    set page [GetActivePage]
    if {[::QuickToolsDbo::Null $page]} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"}
    set selection [GetSelectedObjects]
    set parts {}; set skipped 0
    array set seen {}
    foreach object $selection {
        if {[info exists seen($object)]} {continue}
        set seen($object) 1
        if {[::OrCADQuickTools::IsPlacedPart $object]} {
            lappend parts $object
        } else {
            incr skipped
        }
    }
    if {![llength $parts]} {error "\u8BF7\u81F3\u5C11\u9009\u4E2D\u4E00\u4E2A\u539F\u7406\u56FE\u5668\u4EF6\u3002"}

    set output [ChooseOutputFile]
    if {$output eq ""} {return}
    if {[GetActivePage] ne $page || [GetSelectedObjects] ne $selection} {
        error "\u9009\u62E9\u4FDD\u5B58\u4F4D\u7F6E\u65F6\uFF0C\u5F53\u524D\u9875\u9762\u6216\u9009\u4E2D\u5BF9\u8C61\u53D1\u751F\u4E86\u53D8\u5316\u3002\u8BF7\u91CD\u65B0\u5BFC\u51FA\u3002"
    }
    if {![string equal -nocase [file extension $output] .xlsx]} {append output .xlsx}

    set pageName [::QuickToolsDbo::String $page GetName]
    set rows {}; set noPins 0
    foreach part $parts {
        set reference [::PageReferenceFix::GetReference $part]
        if {$reference eq ""} {error "$pageName \u4E2D\u6709\u9009\u4E2D\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u3002"}
        set unitRows [::DesignPinNetExport::PartRows $page $pageName $part $reference]
        if {![llength $unitRows]} {incr noPins}
        foreach row $unitRows {lappend rows $row}
    }
    if {![llength $rows]} {error "\u6240\u9009\u5668\u4EF6\u5747\u6CA1\u6709\u53EF\u5BFC\u51FA\u7684\u5F15\u811A\u3002"}
    ::OrCADQuickTools::PinNetXlsx::WriteWorkbook $output $rows
    catch {tk_messageBox -type ok -icon info -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" \
        -message "\u5BFC\u51FA\u5B8C\u6210\u3002\n\n\u5668\u4EF6\u5355\u5143\uFF1A[llength $parts]\n\u5F15\u811A\uFF1A[llength $rows]\n\u6CA1\u6709\u5F15\u811A\u7684\u5355\u5143\uFF1A$noPins\n\u8DF3\u8FC7\u7684\u5176\u4ED6\u5BF9\u8C61\uFF1A$skipped\n\n\u4FDD\u5B58\u4F4D\u7F6E\uFF1A\n$output"}
    puts "\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868\u5BFC\u51FA\u5B8C\u6210\u3002\u5668\u4EF6\u5355\u5143 [llength $parts] \u4E2A\uFF0C\u5F15\u811A [llength $rows] \u4E2A\uFF0C\u65E0\u5F15\u811A\u5355\u5143 $noPins \u4E2A\uFF0C\u8DF3\u8FC7\u5176\u4ED6\u5BF9\u8C61 $skipped \u4E2A\u3002\u4FDD\u5B58\u4F4D\u7F6E\uFF1A$output"
}

# -----------------------------------------------------------------------------
# Shortcut help and clickable Accessories > Quick Tools menu.
# Capture owns the bare Alt key, so the menu and Alt+F1 provide discoverable
# access without intercepting the application's normal menu behavior.
# -----------------------------------------------------------------------------

namespace eval ::QuickToolsHelp {
    variable MenuName "\u5FEB\u6377\u5DE5\u5177"
    variable ReleaseVersion
    variable Repository "https://github.com/XiaoHang9527/orcad-capture-quick-tools"
}

proc ::QuickToolsHelp::Enabler {} {
    return 1
}

proc ::QuickToolsHelp::ShortcutItems {} {
    set items {}
    foreach definition [::OrCADQuickTools::ActionDefinitions] {
        lappend items [list [lindex $definition 1] [lindex $definition 2] [lindex $definition 4]]
    }
    return $items
}

proc ::QuickToolsHelp::ShortcutText {} {
    set lText ""
    set lItems [::QuickToolsHelp::ShortcutItems]
    foreach lItem $lItems {
        append lText "[lindex $lItem 0]    [lindex $lItem 1]\n"
    }
    set lNumberStep 0
    foreach lCommand {::PageAutoAnnotate::RunPageNumbers ::PageAutoAnnotate::RunAll} {
        foreach lItem $lItems {
            if {[lindex $lItem 2] eq $lCommand} {
                lappend lSteps "[incr lNumberStep]. [lindex $lItem 0]"
                break
            }
        }
    }
    if {$lNumberStep == 2} {
        append lText "\n\u5982\u9700\u540C\u65F6\u91CD\u7F6E\u9875\u7801\u548C\u6240\u6709\u4F4D\u53F7\uFF0C\u8BF7\u6309\u987A\u5E8F\u6267\u884C\uFF1A\n[join $lSteps \n]"
    }
    append lText "\n\n\u9F20\u6807\u6EDA\u8F6E\uFF1A\u7ED8\u56FE\u533A\u76F4\u63A5\u7F29\u653E\uFF08\u65E0\u9700 Ctrl\uFF09\n\u6309\u4F4F\u53F3\u952E\u62D6\u52A8\uFF1A\u753B\u5E03\u8DDF\u968F\u9F20\u6807\u79FB\u52A8\uFF0C\u677E\u5F00\u505C\u6B62\nAccessories > \u5FEB\u6377\u5DE5\u5177 > \u9F20\u6807\u5BFC\u822A\u5F00\u5173"
    append lText "\n\n\u5355\u51FB\u5668\u4EF6\uFF1A\u65E5\u5FD7\u663E\u793A\u53C2\u6570\u3002\nAccessories > \u5FEB\u6377\u5DE5\u5177 > \u5355\u51FB\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u5F00\u5173"
    return $lText
}

proc ::QuickToolsHelp::OpenRepository {} {
    variable Repository
    if {[catch {exec rundll32.exe url.dll,FileProtocolHandler $Repository &} message]} {
        tk_messageBox -type ok -icon error -title "\u8BBF\u95EE\u9879\u76EE" -message "\u65E0\u6CD5\u6253\u5F00\u9879\u76EE\u9875\u9762\u3002\u8BF7\u5728\u6D4F\u89C8\u5668\u4E2D\u8BBF\u95EE\u4EE5\u4E0B\u5730\u5740\u3002\n$Repository\n\n$message"
    }
}

proc ::QuickToolsHelp::BuildWindow {w version} {
    variable Repository
    set font {{Microsoft YaHei UI} 10}
    set keyFont {{Segoe UI} 10 bold}
    set pad [font measure $font "   "]
    set height [font metrics $font -linespace]
    set gap [expr {1 + $height / 14}]
    toplevel $w -background white
    wm withdraw $w
    wm title $w "OrCAD \u5FEB\u6377\u5DE5\u5177"
    # Capture can hide its Tk root. A transient of a hidden root can stay hidden.
    if {[winfo viewable .]} {wm transient $w .}

    set view $w.view
    canvas $view -background white -highlightthickness 0 -yscrollincrement $height
    set body $view.body
    frame $body -background white -padx $pad -pady $pad
    $view create window 0 0 -anchor nw -window $body
    grid columnconfigure $body 1 -weight 1
    set row 0
    foreach item [ShortcutItems] {
        set key [lindex $item 0]
        set action [lindex $item 2]
        set keys($action) $key
        label $body.key$row -text $key -font $keyFont -fg #1659a3 -bg white
        label $body.action$row -text [lindex $item 1] -font $font -fg #202936 -bg white
        grid $body.key$row -row $row -column 0 -sticky w -padx [list 0 $pad] -pady $gap
        grid $body.action$row -row $row -column 1 -sticky w
        incr row
    }
    if {[info exists keys(::PageAutoAnnotate::RunPageNumbers)] && [info exists keys(::PageAutoAnnotate::RunAll)]} {
        set order "$keys(::PageAutoAnnotate::RunPageNumbers)  \u2192  $keys(::PageAutoAnnotate::RunAll)"
        label $body.order -text "\u540C\u65F6\u91CD\u6392\u9875\u7801\u548C\u4F4D\u53F7    $order" -font $font \
            -anchor w -fg #17497c -bg #edf5ff -padx $pad -pady [expr {2*$gap}]
        grid $body.order -row $row -columnspan 2 -sticky ew -pady $pad
        incr row
    }
    foreach {gesture description} {
        \u9F20\u6807\u6EDA\u8F6E "\u76F4\u63A5\u7F29\u653E\u7ED8\u56FE\u533A\uFF08\u65E0\u9700 Ctrl\uFF09"
        \u6309\u4F4F\u53F3\u952E\u62D6\u52A8 "\u5E73\u79FB\u753B\u5E03\uFF0C\u677E\u5F00\u505C\u6B62"
        \u5355\u51FB\u5668\u4EF6 "\u5728\u65E5\u5FD7\u7A97\u53E3\u663E\u793A\u5668\u4EF6\u53C2\u6570"
    } {
        label $body.key$row -text $gesture -font $font -fg #1659a3 -bg white
        label $body.action$row -text $description -font $font -fg #202936 -bg white
        grid $body.key$row -row $row -column 0 -sticky w -padx [list 0 $pad] -pady $gap
        grid $body.action$row -row $row -column 1 -sticky w
        incr row
    }
    label $body.settings -text "Accessories > \u5FEB\u6377\u5DE5\u5177    \u53EF\u5F00\u5173\u9F20\u6807\u5BFC\u822A\u548C\u5668\u4EF6\u53C2\u6570\u9884\u89C8" \
        -font {{Microsoft YaHei UI} 9} -bg white -fg #526175
    grid $body.settings -row $row -columnspan 2 -sticky w -pady [list $gap 0]

    set bar $w.bar
    frame $bar -bg #f4f6f9 -padx $pad -pady $pad
    label $bar.link -text $Repository -bg #f4f6f9 -fg #1659a3 -cursor hand2 \
        -font {{Segoe UI} 9 underline}
    bind $bar.link <ButtonRelease-1> ::QuickToolsHelp::OpenRepository
    label $bar.version -text "\u7248\u672C $version" -bg #f4f6f9 -fg #526175 -font $font
    button $bar.visit -text "\u8BBF\u95EE\u9879\u76EE" -command ::QuickToolsHelp::OpenRepository \
        -font $font -bg #1659a3 -fg white -activebackground #124a8b -activeforeground white
    button $bar.close -text "\u5173\u95ED" -command [list destroy $w] -font $font -bg white
    foreach button [list $bar.visit $bar.close] {
        $button configure -width 10 -relief flat -pady [expr {2*$gap}] -cursor hand2
    }
    grid $bar.link -row 0 -columnspan 3 -sticky w -pady [list 0 $pad]
    grid $bar.version -row 1 -column 0 -sticky w
    grid $bar.visit -row 1 -column 1 -padx [list $pad $pad]
    grid $bar.close -row 1 -column 2
    grid columnconfigure $bar 0 -weight 1
    pack $bar -side bottom -fill x

    # Let Tk measure the actual columns and footer, including Windows DPI.
    update idletasks
    set width [winfo reqwidth $body]
    if {[winfo reqwidth $bar] > $width} {set width [winfo reqwidth $bar]}
    set contentHeight [winfo reqheight $body]
    set available [expr {[winfo screenheight $w] - [winfo reqheight $bar] - 6*$height}]
    $view configure -width $width -height [expr {$available < $contentHeight ? $available : $contentHeight}] \
        -scrollregion [list 0 0 $width $contentHeight]
    if {$contentHeight > $available} {
        scrollbar $w.scroll -command [list $view yview]
        $view configure -yscrollcommand [list $w.scroll set]
        pack $w.scroll -side right -fill y
        bind $w <MouseWheel> { .orcadQuickToolsHelp.view yview scroll [expr {%D > 0 ? -3 : 3}] units }
        bind $w <Prior> [list $view yview scroll -1 pages]
        bind $w <Next> [list $view yview scroll 1 pages]
    }
    pack $view -fill both -expand 1
    bind $w <Escape> [list destroy $w]
    bind $w <Return> {if {[winfo class %W] eq "Button"} {%W invoke}}
    wm resizable $w 0 0
    update idletasks
    set x [expr {([winfo screenwidth $w]-[winfo reqwidth $w])/2}]
    set y [expr {([winfo screenheight $w]-[winfo reqheight $w])/2}]
    if {$x < 0} {set x 0}
    if {$y < 0} {set y 0}
    wm geometry $w +$x+$y
    wm deiconify $w
    raise $w
    focus $bar.close
}

proc ::QuickToolsHelp::Show {args} {
    variable ReleaseVersion
    variable ToolsVersion
    variable Repository
    set w .orcadQuickToolsHelp
    set version "\u672A\u6253\u5305"
    if {[info exists ReleaseVersion]} {set version $ReleaseVersion}
    if {[info exists ToolsVersion]} {set version "v$ToolsVersion  \u00B7  $version"}
    if {[catch {
        if {[winfo exists $w]} {
            wm deiconify $w
            raise $w
            focus $w.bar.close
        } else {
            BuildWindow $w $version
        }
    } problem]} {
        catch {destroy $w}
        puts "\u5FEB\u6377\u5DE5\u5177\u5E2E\u52A9\u7A97\u53E3\u6253\u5F00\u5931\u8D25\uFF0C\u5DF2\u5207\u6362\u5230\u7B80\u7248\u5E2E\u52A9\u3002$problem"
        set message "[ShortcutText]\n\n\u7248\u672C $version\n$Repository"
        if {[tk_dialog $w "OrCAD \u5FEB\u6377\u5DE5\u5177" $message info 1 "\u8BBF\u95EE\u9879\u76EE" "\u5173\u95ED"] eq "0"} {
            OpenRepository
        }
    }
}

proc ::QuickToolsHelp::Invoke {pCommand args} {
    if {[llength [info commands $pCommand]] > 0} {
        uplevel #0 [list $pCommand]
    }
}

proc ::QuickToolsHelp::AddOneMenuItem {pLabel pCommand} {
    variable MenuName
    set lCallback "::QuickToolsHelp::Invoke $pCommand"
    if {[catch {AddAccessoryMenu $MenuName $pLabel $lCallback}]} {
        catch {ui::AddAccessoryMenu $MenuName $pLabel $lCallback}
    }
}

proc ::QuickToolsHelp::AddAccessoryMenus {args} {
    foreach lItem [::QuickToolsHelp::ShortcutItems] {
        ::QuickToolsHelp::AddOneMenuItem "[lindex $lItem 1]    [lindex $lItem 0]" [lindex $lItem 2]
    }
    ::QuickToolsHelp::AddOneMenuItem "\u9F20\u6807\u5BFC\u822A\u5F00\u5173\uFF08\u6EDA\u8F6E\u7F29\u653E/\u53F3\u952E\u5E73\u79FB\uFF09" "::OrCADQuickTools::ToggleWheelZoom"
    ::QuickToolsHelp::AddOneMenuItem "\u5355\u51FB\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u5F00\u5173" "::PartPreview::Toggle"
}

# =============================================================================
# BOOTSTRAP: validate all actions before changing any existing registration.
# Re-sourcing keeps the wheel controller's timers and single-instance state.
# =============================================================================
proc ::OrCADQuickTools::ValidateActions {definitions} {
    array set names {}
    array set keys {}
    foreach definition $definitions {
        if {[llength $definition] != 6} {error "\u5FEB\u6377\u64CD\u4F5C\u914D\u7F6E\u5E94\u5305\u542B 6 \u4E2A\u5B57\u6BB5\u3002\u8BF7\u68C0\u67E5 $definition\u3002"}
        foreach {name key label enabler command context} $definition break
        if {$name eq "" || $key eq "" || $label eq ""} {error "\u8BF7\u4E3A\u5FEB\u6377\u64CD\u4F5C\u586B\u5199\u540D\u79F0\u3001\u5FEB\u6377\u952E\u548C\u663E\u793A\u6587\u5B57\u3002"}
        set normalizedKey [string toupper $key]
        if {[info exists names($name)]} {error "\u5FEB\u6377\u64CD\u4F5C\u540D\u79F0\u91CD\u590D\uFF1A$name"}
        if {[info exists keys($normalizedKey)]} {error "\u5FEB\u6377\u952E\u91CD\u590D\uFF1A$key"}
        foreach callback [list $enabler $command] {
            if {![llength [info commands $callback]]} {error "\u672A\u627E\u5230\u5FEB\u6377\u64CD\u4F5C\u5BF9\u5E94\u7684\u547D\u4EE4\uFF1A$callback"}
        }
        set names($name) 1
        set keys($normalizedKey) 1
    }
}

proc ::OrCADQuickTools::RegisterActions {} {
    variable RegisteredActions
    variable MenuEventsRegistered
    set definitions [::OrCADQuickTools::ActionDefinitions]
    ::OrCADQuickTools::ValidateActions $definitions
    foreach definition $definitions {
        foreach {name key label enabler command context} $definition break
        # Capture 16.6 can leave stale accelerators after unregister/register.
        # Reload procedure bodies in place; retain the native action identity.
        set binding [list $enabler $key $command $context]
        if {[info exists RegisteredActions($name)]} {
            if {$RegisteredActions($name) ne $binding} {
                puts "\u5FEB\u6377\u64CD\u4F5C\u201C$label\u201D\u7684\u6309\u952E\u5DF2\u66F4\u6539\uFF0C\u91CD\u542F Capture \u540E\u751F\u6548\u3002"
            }
            continue
        }
        RegisterAction $name $enabler $key $command $context
        set RegisteredActions($name) $binding
    }
    # Capture menu-building events are shared; do not unregister these events.
    if {!$MenuEventsRegistered} {
        RegisterAction "_cdnCapTclAddPageCustomMenu" \
            "::QuickToolsHelp::Enabler" "" "::QuickToolsHelp::AddAccessoryMenus" ""
        RegisterAction "_cdnCapTclAddDesignCustomMenu" \
            "::QuickToolsHelp::Enabler" "" "::QuickToolsHelp::AddAccessoryMenus" ""
        set MenuEventsRegistered 1
    }
}

proc ::OrCADQuickTools::Initialize {} {
    if {[llength [info commands RegisterAction]]} {
        ::OrCADQuickTools::RegisterActions
        set shortcuts {}
        foreach item [::QuickToolsHelp::ShortcutItems] {lappend shortcuts [lindex $item 0]}
        puts "OrCAD \u5FEB\u6377\u5DE5\u5177\u5DF2\u52A0\u8F7D\uFF1A[join $shortcuts {, }]"
    }
    ::OrCADWheel::Initialize
    if {[llength [info commands ::PartPreview::Initialize]]} {
        if {[catch {::PartPreview::Initialize} message]} {puts "\u5355\u51FB\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u4E0D\u53EF\u7528\u3002$message"}
    }
}
# END MODULE: 01 CORE / ACTION REGISTRY / EDITING OPERATIONS / HELP

# ============================================================================
# BEGIN MODULE: 02 EMBEDDED XLSX WRITER (NO EXCEL DEPENDENCY)
# Development source: src/OrCADPinNetXlsx.tcl
# ============================================================================
# Pure Tcl 8.4-compatible Open XML workbook writer for Capture 16.6 and 17.4.
# No Excel, WPS automation, PowerShell, external process, or Tcl package is required.

# Legacy standalone scripts can redefine both WriteWorkbook and BuildSheet
# in ::OrCADPinNetXlsx at any point during autoload. Keep the entire writer
# private to Quick Tools, including ZIP, XML and CRC helpers.
namespace eval ::OrCADQuickTools::PinNetXlsx {}

proc ::OrCADQuickTools::PinNetXlsx::Byte {pValue} {
    set lByte [expr {$pValue & 0xff}]
    if {$lByte > 127} {
        set lByte [expr {$lByte - 256}]
    }
    return [binary format c $lByte]
}

proc ::OrCADQuickTools::PinNetXlsx::LE16 {pValue} {
    return "[::OrCADQuickTools::PinNetXlsx::Byte $pValue][::OrCADQuickTools::PinNetXlsx::Byte [expr {$pValue >> 8}]]"
}

proc ::OrCADQuickTools::PinNetXlsx::LE32 {pValue} {
    return "[::OrCADQuickTools::PinNetXlsx::Byte $pValue][::OrCADQuickTools::PinNetXlsx::Byte [expr {$pValue >> 8}]][::OrCADQuickTools::PinNetXlsx::Byte [expr {$pValue >> 16}]][::OrCADQuickTools::PinNetXlsx::Byte [expr {$pValue >> 24}]]"
}

proc ::OrCADQuickTools::PinNetXlsx::CRC32 {pData} {
    if {[llength [info commands ::zlib]]} {
        return [expr {[::zlib crc32 $pData] & 0xffffffff}]
    }
    variable CrcTable
    if {![info exists CrcTable]} {
        set lTable {}
        for {set lIndex 0} {$lIndex < 256} {incr lIndex} {
            set lEntry $lIndex
            for {set lBit 0} {$lBit < 8} {incr lBit} {
                set lEntry [expr {($lEntry >> 1) ^ (($lEntry & 1) ? 0xedb88320 : 0)}]
            }
            lappend lTable $lEntry
        }
        set CrcTable $lTable
    }
    set lCrc 0xffffffff
    set lLength [string length $pData]
    for {set lOffset 0} {$lOffset < $lLength} {incr lOffset 65536} {
        binary scan [string range $pData $lOffset [expr {$lOffset + 65535}]] c* lBytes
        foreach lByte $lBytes {
            set lCrc [expr {($lCrc >> 8) ^ [lindex $CrcTable [expr {($lCrc ^ $lByte) & 0xff}]]}]
        }
    }
    return [expr {($lCrc ^ 0xffffffff) & 0xffffffff}]
}

proc ::OrCADQuickTools::PinNetXlsx::DosDateTime {} {
    set lNow [clock seconds]
    scan [clock format $lNow -format "%Y %m %d %H %M %S"] \
        "%d %d %d %d %d %d" lYear lMonth lDay lHour lMinute lSecond
    if {$lYear < 1980} {
        set lYear 1980
    }
    set lDosDate [expr {(($lYear - 1980) << 9) | ($lMonth << 5) | $lDay}]
    set lDosTime [expr {($lHour << 11) | ($lMinute << 5) | ($lSecond / 2)}]
    return [list $lDosDate $lDosTime]
}

proc ::OrCADQuickTools::PinNetXlsx::WriteZip {pOutputFile pEntries} {
    foreach {lDosDate lDosTime} [::OrCADQuickTools::PinNetXlsx::DosDateTime] break
    set lLocalData ""
    set lCentralData ""
    set lOffset 0
    set lEntryCount 0

    foreach lEntry $pEntries {
        set lPath [lindex $lEntry 0]
        set lText [lindex $lEntry 1]
        set lNameBytes [encoding convertto utf-8 $lPath]
        set lDataBytes [encoding convertto utf-8 $lText]
        set lNameLength [string length $lNameBytes]
        set lDataLength [string length $lDataBytes]
        set lCrc [::OrCADQuickTools::PinNetXlsx::CRC32 $lDataBytes]
        set lMethod 0
        set lPayload $lDataBytes
        if {$lDataLength >= 1024 && [llength [info commands ::zlib]]} {
            set lDeflated [::zlib deflate $lDataBytes 3]
            if {[string length $lDeflated] < $lDataLength} {
                set lMethod 8
                set lPayload $lDeflated
            }
        }
        set lPayloadLength [string length $lPayload]

        set lLocalHeader ""
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE32 0x04034b50]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 20]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 0x0800]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lMethod]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lDosTime]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lDosDate]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lCrc]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lPayloadLength]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lDataLength]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lNameLength]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lLocalHeader $lNameBytes

        set lCentralHeader ""
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 0x02014b50]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 20]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 20]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0x0800]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lMethod]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lDosTime]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lDosDate]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lCrc]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lPayloadLength]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lDataLength]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lNameLength]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lOffset]
        append lCentralHeader $lNameBytes

        append lLocalData $lLocalHeader $lPayload
        append lCentralData $lCentralHeader
        incr lOffset [expr {[string length $lLocalHeader] + $lPayloadLength}]
        incr lEntryCount
    }

    set lEndRecord ""
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE32 0x06054b50]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 0]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 0]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 $lEntryCount]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 $lEntryCount]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE32 [string length $lCentralData]]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE32 $lOffset]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 0]

    set lChannel ""
    set lResult [catch {
        set lChannel [open $pOutputFile "w"]
        fconfigure $lChannel -translation binary -encoding binary
        puts -nonewline $lChannel $lLocalData
        puts -nonewline $lChannel $lCentralData
        puts -nonewline $lChannel $lEndRecord
        close $lChannel
        set lChannel ""
    } lMessage]
    if {$lChannel != ""} {
        catch {close $lChannel}
    }
    if {$lResult != 0} {
        error $lMessage
    }
}

proc ::OrCADQuickTools::PinNetXlsx::XmlEscape {pValue} {
    set lValue $pValue
    regsub -all {[\x00-\x08\x0b\x0c\x0e-\x1f]} $lValue {} lValue
    return [string map [list & &amp\; < &lt\; > &gt\; \" &quot\; ' &apos\;] $lValue]
}

proc ::OrCADQuickTools::PinNetXlsx::InlineCell {pReference pValue pStyle} {
    if {[string length $pValue] > 32767} {
        error "\u5355\u5143\u683C $pReference \u7684\u6587\u672C\u8D85\u8FC7 XLSX \u7684 32767 \u4E2A\u5B57\u7B26\u4E0A\u9650\u3002"
    }
    # Escape the leading underscore of literal SpreadsheetML escape sequences.
    # Numeric XML entities and SpreadsheetML escapes are separate layers.
    regsub -all {_(?=x[0-9A-Fa-f]{4}_)} $pValue {_x005F_} lValue
    set lValue [::OrCADQuickTools::PinNetXlsx::XmlEscape $lValue]
    return "<c r=\"$pReference\" s=\"$pStyle\" t=\"inlineStr\"><is><t xml:space=\"preserve\">$lValue</t></is></c>"
}

proc ::OrCADQuickTools::PinNetXlsx::BuildSheet {pRows {pTitle {Selected Part Pin-Net Table}}} {
    array set lGroupIndex {}
    array set lGroupRows {}
    array set lGroupInfo {}
    set lGroupCount 0

    foreach lRow $pRows {
        if {[llength $lRow] < 7 || [llength $lRow] > 8} {
            error "\u5F15\u811A\u6570\u636E\u683C\u5F0F\u9519\u8BEF\u3002\u6BCF\u884C\u9700\u8981 7 \u5217\uFF0C\u7B2C 8 \u5217\u53EF\u586B\u5199\u5668\u4EF6\u5355\u5143\u6807\u8BC6\u3002"
        }
        set lInfo [lrange $lRow 0 2]
        set lKey [list $lInfo [lindex $lRow 7]]
        if {![info exists lGroupIndex($lKey)]} {
            set lIndex $lGroupCount
            set lGroupIndex($lKey) $lIndex
            set lGroupRows($lIndex) {}
            set lGroupInfo($lIndex) $lInfo
            incr lGroupCount
        } else {
            set lIndex $lGroupIndex($lKey)
        }
        lappend lGroupRows($lIndex) $lRow
    }

    set lPinCount [llength $pRows]
    set lLastRow [expr {$lPinCount + (3 * $lGroupCount) + 2}]
    if {$lLastRow > 1048576} {error "\u5BFC\u51FA\u6570\u636E\u8D85\u8FC7 XLSX \u5DE5\u4F5C\u8868\u7684 1048576 \u884C\u4E0A\u9650\uFF0C\u8BF7\u7F29\u5C0F\u5BFC\u51FA\u8303\u56F4\u3002"}
    set lExportedAt [clock format [clock seconds] -format "%Y-%m-%d %H:%M:%S"]
    set lHeaders [list "Pin Number" "Pin Name" "Net Name" "Connection"]
    set lColumns [list A B C D]

    set lSheet {<?xml version="1.0" encoding="UTF-8" standalone="yes"?>}
    append lSheet {<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">}
    append lSheet "<dimension ref=\"A1:F$lLastRow\"/>"
    set lFrozenRows 2
    if {$lGroupCount == 1} {set lFrozenRows 5}
    set lFirstScrollRow [expr {$lFrozenRows + 1}]
    append lSheet "<sheetViews><sheetView showGridLines=\"0\" workbookViewId=\"0\"><pane ySplit=\"$lFrozenRows\" topLeftCell=\"A$lFirstScrollRow\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A$lFirstScrollRow\" sqref=\"A$lFirstScrollRow\"/></sheetView></sheetViews>"
    append lSheet {<sheetFormatPr defaultRowHeight="15"/>}
    append lSheet {<cols><col min="1" max="1" width="14" customWidth="1"/><col min="2" max="2" width="58" customWidth="1"/><col min="3" max="3" width="38" customWidth="1"/><col min="4" max="4" width="15" customWidth="1"/><col min="5" max="5" width="12" customWidth="1"/><col min="6" max="6" width="28" customWidth="1"/></cols>}
    append lSheet {<sheetData>}
    append lSheet {<row r="1" ht="24" customHeight="1">}
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell A1 $pTitle 1]
    append lSheet {</row>}
    append lSheet {<row r="2">}
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell A2 Exported 2]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell B2 $lExportedAt 5]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell C2 Parts 2]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell D2 $lGroupCount 3]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell E2 Pins 2]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell F2 $lPinCount 3]
    append lSheet {</row>}

    set lSectionRow 4
    for {set lGroup 0} {$lGroup < $lGroupCount} {incr lGroup} {
        set lInfo $lGroupInfo($lGroup)
        append lSheet "<row r=\"$lSectionRow\" ht=\"20\" customHeight=\"1\">"
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "A$lSectionRow" Page 9]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "B$lSectionRow" [lindex $lInfo 0] 10]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "C$lSectionRow" Reference 9]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "D$lSectionRow" [lindex $lInfo 1] 10]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "E$lSectionRow" Value 9]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "F$lSectionRow" [lindex $lInfo 2] 10]
        append lSheet {</row>}

        set lHeaderRow [expr {$lSectionRow + 1}]
        append lSheet "<row r=\"$lHeaderRow\" ht=\"20\" customHeight=\"1\">"
        for {set lColumn 0} {$lColumn < 4} {incr lColumn} {
            set lReference "[lindex $lColumns $lColumn]$lHeaderRow"
            append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell $lReference [lindex $lHeaders $lColumn] 4]
        }
        append lSheet {</row>}

        # Keep the selected-part order, but sort each part's pins naturally by
        # pin number (for example: 1, 2, 3, 10, 11 instead of 1, 10, 11, 2).
        set lPartRows [lsort -dictionary -index 3 $lGroupRows($lGroup)]
        for {set lRowIndex 0} {$lRowIndex < [llength $lPartRows]} {incr lRowIndex} {
            set lExcelRow [expr {$lHeaderRow + $lRowIndex + 1}]
            if {$lRowIndex % 2 == 0} {
                set lBodyStyle 6
                set lWarningStyle 8
            } else {
                set lBodyStyle 5
                set lWarningStyle 7
            }
            set lRow [lindex $lPartRows $lRowIndex]
            append lSheet "<row r=\"$lExcelRow\">"
            for {set lColumn 0} {$lColumn < 4} {incr lColumn} {
                set lValue [lindex $lRow [expr {$lColumn + 3}]]
                set lStyle $lBodyStyle
                if {$lColumn == 3 && [string equal $lValue "Unconnected"]} {
                    set lStyle $lWarningStyle
                }
                set lReference "[lindex $lColumns $lColumn]$lExcelRow"
                append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell $lReference $lValue $lStyle]
            }
            append lSheet {</row>}
        }
        set lSectionRow [expr {$lHeaderRow + [llength $lPartRows] + 2}]
    }

    append lSheet {</sheetData>}
    if {$lGroupCount == 1} {
        append lSheet "<autoFilter ref=\"A5:D$lLastRow\"/>"
    }
    append lSheet {<mergeCells count="1"><mergeCell ref="A1:F1"/></mergeCells>}
    append lSheet {<pageMargins left="0.3" right="0.3" top="0.5" bottom="0.5" header="0.2" footer="0.2"/>}
    append lSheet {</worksheet>}
    return $lSheet
}

proc ::OrCADQuickTools::PinNetXlsx::WriteWorkbook {pOutputFile pRows {pTitle {Selected Part Pin-Net Table}}} {
    if {[llength $pRows] == 0} {
        error "\u6CA1\u6709\u53EF\u5BFC\u51FA\u7684\u5F15\u811A\u6570\u636E\u3002"
    }
    set lOutputDirectory [file dirname $pOutputFile]
    if {![file isdirectory $lOutputDirectory]} {
        error "\u4FDD\u5B58\u76EE\u5F55\u4E0D\u5B58\u5728\uFF1A$lOutputDirectory"
    }
    if {[file isdirectory $pOutputFile]} {error "\u6240\u9009\u8DEF\u5F84\u662F\u6587\u4EF6\u5939\uFF0C\u8BF7\u6307\u5B9A\u6587\u4EF6\u540D\u3002\n$pOutputFile"}

    set lSheetXml [::OrCADQuickTools::PinNetXlsx::BuildSheet $pRows $pTitle]
    set lCreatedUtc [clock format [clock seconds] -gmt true -format "%Y-%m-%dT%H:%M:%SZ"]

    set lContentTypes {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/><Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/></Types>}
    set lRootRels {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/></Relationships>}
    set lWorkbook {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><bookViews><workbookView xWindow="0" yWindow="0" windowWidth="24000" windowHeight="12000"/></bookViews><sheets><sheet name="Pin Net" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>}
    set lWorkbookRels {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>}
    set lStyles {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="6"><font><sz val="10"/><name val="Arial"/><family val="2"/></font><font><b/><sz val="14"/><name val="Arial"/><family val="2"/></font><font><color rgb="FF666666"/><sz val="10"/><name val="Arial"/><family val="2"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="10"/><name val="Arial"/><family val="2"/></font><font><b/><color rgb="FFC00000"/><sz val="10"/><name val="Arial"/><family val="2"/></font><font><b/><color rgb="FF1F4E78"/><sz val="10"/><name val="Arial"/><family val="2"/></font></fonts><fills count="4"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF4472C4"/><bgColor indexed="64"/></patternFill></fill><fill><patternFill patternType="solid"><fgColor rgb="FFD9E2F3"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border><border><left style="thin"><color rgb="FFD9E2F3"/></left><right style="thin"><color rgb="FFD9E2F3"/></right><top style="thin"><color rgb="FFD9E2F3"/></top><bottom style="thin"><color rgb="FFD9E2F3"/></bottom><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="11"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="49" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf><xf numFmtId="49" fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf><xf numFmtId="49" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="0" fillId="3" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="4" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="4" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="5" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="0" fillId="3" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles><dxfs count="0"/></styleSheet>}
    set lApp {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><Application>OrCAD Quick Tools</Application><DocSecurity>0</DocSecurity><ScaleCrop>false</ScaleCrop><HeadingPairs><vt:vector size="2" baseType="variant"><vt:variant><vt:lpstr>Worksheets</vt:lpstr></vt:variant><vt:variant><vt:i4>1</vt:i4></vt:variant></vt:vector></HeadingPairs><TitlesOfParts><vt:vector size="1" baseType="lpstr"><vt:lpstr>Pin Net</vt:lpstr></vt:vector></TitlesOfParts><Company></Company><LinksUpToDate>false</LinksUpToDate><SharedDoc>false</SharedDoc><HyperlinksChanged>false</HyperlinksChanged><AppVersion>1.0</AppVersion></Properties>}
    set lCore "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:dcmitype=\"http://purl.org/dc/dcmitype/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><dc:title>Selected Part Pin-Net Table</dc:title><dc:creator>OrCAD Quick Tools</dc:creator><cp:lastModifiedBy>OrCAD Quick Tools</cp:lastModifiedBy><dcterms:created xsi:type=\"dcterms:W3CDTF\">$lCreatedUtc</dcterms:created><dcterms:modified xsi:type=\"dcterms:W3CDTF\">$lCreatedUtc</dcterms:modified></cp:coreProperties>"

    # dc:title is an OPC metadata string, not SpreadsheetML ST_Xstring.
    set lCore [string map [list {Selected Part Pin-Net Table} [::OrCADQuickTools::PinNetXlsx::XmlEscape $pTitle]] $lCore]
    set lEntries [list \
        [list {[Content_Types].xml} $lContentTypes] \
        [list {_rels/.rels} $lRootRels] \
        [list {docProps/app.xml} $lApp] \
        [list {docProps/core.xml} $lCore] \
        [list {xl/workbook.xml} $lWorkbook] \
        [list {xl/_rels/workbook.xml.rels} $lWorkbookRels] \
        [list {xl/styles.xml} $lStyles] \
        [list {xl/worksheets/sheet1.xml} $lSheetXml]]

    set lTemporaryFile "${pOutputFile}.tmp-[pid]-[clock clicks]"
    set lResult [catch {
        ::OrCADQuickTools::PinNetXlsx::WriteZip $lTemporaryFile $lEntries
        file rename -force $lTemporaryFile $pOutputFile
    } lMessage]
    if {[file exists $lTemporaryFile]} {
        catch {file delete -force $lTemporaryFile}
    }
    if {$lResult != 0} {
        error "\u65E0\u6CD5\u4FDD\u5B58\u5DE5\u4F5C\u7C3F\u3002\u8BF7\u68C0\u67E5\u6587\u4EF6\u662F\u5426\u5DF2\u5728 Excel \u4E2D\u6253\u5F00\uFF0C\u6216\u6362\u4E00\u4E2A\u53EF\u5199\u7684\u76EE\u5F55\u518D\u8BD5\u3002\n$pOutputFile\n\n$lMessage"
    }
    return $pOutputFile
}

# Preserve the old entry point for external callers on clean installations.
# Never replace an existing standalone writer or route our exports through it.
namespace eval ::OrCADPinNetXlsx {}
if {![llength [info commands ::OrCADPinNetXlsx::WriteWorkbook]]} {
    proc ::OrCADPinNetXlsx::WriteWorkbook {pOutputFile pRows {pTitle {Selected Part Pin-Net Table}}} {
        return [::OrCADQuickTools::PinNetXlsx::WriteWorkbook $pOutputFile $pRows $pTitle]
    }
}
# END MODULE: 02 EMBEDDED XLSX WRITER (NO EXCEL DEPENDENCY)

# ============================================================================
# BEGIN MODULE: 03 OFF-PAGE INPUT/OUTPUT GRAPHIC TOGGLE
# Development source: src/OrCADOffPageToggle.tcl
# ============================================================================
# OrCAD Capture 16.6 / Tcl 8.4. Native off-page graphic replacement.
# No NewOffPageConnector/DeleteOffPageConnector fallback: those can leave
# dangling editor objects in older Capture builds. Test on a saved COPY first.
namespace eval ::OffPageDirection {
    variable Busy 0
    variable LogFile ""
}

proc ::OffPageDirection::Null {o} {expr {$o eq "" || $o eq "NULL"}}
proc ::OffPageDirection::Enabler {args} {
    if {[catch {GetSelectedObjects} objects]} {return 0}
    foreach object $objects {
        if {![catch {DboBaseObject_GetObjectType $object} type] && $type == 38} {return 1}
    }
    return 0
}
proc ::OffPageDirection::Check {s stage} {
    if {![$s Succeeded]} {
        set msg [DboTclHelper_sMakeCString]
        set details ""
        catch {
            $s Message $msg
            set details [DboTclHelper_sGetConstCharPtr $msg]
        }
        ::QuickToolsDbo::FreeStrings [list $msg]
        error "$stage \u8C03\u7528\u5931\u8D25\uFF08\u9519\u8BEF\u7801 [$s Code]\uFF09\u3002$details"
    }
}
# DboState is mutable. A completed iterator leaves code 1022 (normal EOF),
# which must not be checked as the result of an unrelated property read.
# Accept 1022 ONLY for Next* returning NULL; all other failures remain fatal.
proc ::OffPageDirection::Next {iterator method} {
    return [::QuickToolsDbo::Next $iterator $method]
}
proc ::OffPageDirection::Read {o method} {
    set s [DboState]
    set code [catch {
        set value [$o $method $s]
        Check $s $method
    } message]
    catch {$s -delete}
    if {$code} {error $message}
    return $value
}
proc ::OffPageDirection::Text {o method} {
    return [::QuickToolsDbo::String $o $method]
}
proc ::OffPageDirection::PropertyValue {o name} {
    return [::QuickToolsDbo::String $o GetEffectivePropStringValue $name]
}
proc ::OffPageDirection::SetPropertyVerified {o name value} {
    if {![catch {PropertyValue $o $name} current] && $current eq $value} {return}
    set pointers {}
    set status ""
    set code [catch {
        lappend pointers [DboTclHelper_sMakeCString $name]
        lappend pointers [DboTclHelper_sMakeCString $value]
        set status [eval [linsert $pointers 0 $o SetEffectivePropStringValue]]
        if {![$status Succeeded] && [$status Code] != 1} {Check $status "SetEffectivePropStringValue $name"}
    } message]
    ::QuickToolsDbo::FreeStrings $pointers
    if {![Null $status]} {catch {$status -delete}}
    if {$code} {error $message}
    if {[PropertyValue $o $name] ne $value} {error "\u672A\u80FD\u4FDD\u7559\u5C5E\u6027 $name \u7684\u503C\u3002"}
}
proc ::OffPageDirection::XY {p} {
    list [DboTclHelper_sGetCPointX $p] [DboTclHelper_sGetCPointY $p]
}
proc ::OffPageDirection::Point {xy} {
    DboTclHelper_sMakeCPoint [lindex $xy 0] [lindex $xy 1]
}
proc ::OffPageDirection::Delta {a b} {
    list [expr {[lindex $a 0]-[lindex $b 0]}] [expr {[lindex $a 1]-[lindex $b 1]}]
}
proc ::OffPageDirection::Target {name} {
    switch -- [string toupper $name] {
        OFFPAGELEFT-L {return OFFPAGELEFT-R}
        OFFPAGELEFT-R {return OFFPAGELEFT-L}
        OFFPAGELEFT/L {return OFFPAGELEFT/R}
        OFFPAGELEFT/R {return OFFPAGELEFT/L}
        default {error "\u6682\u4E0D\u652F\u6301\u8DE8\u9875\u7B26\u53F7 $name\u3002\u8BF7\u9009\u62E9 OFFPAGELEFT-L\u3001OFFPAGELEFT-R\u3001OFFPAGELEFT/L \u6216 OFFPAGELEFT/R\u3002"}
    }
}
proc ::OffPageDirection::Log {message {summary ""}} {
    variable LogFile
    # The console gets a readable summary. Keep native details and traces in the log.
    if {$summary eq ""} {set summary $message}
    catch {puts "\u8DE8\u9875\u7B26\u53F7\uFF1A$summary"}
    if {$LogFile ne ""} {
        set f ""
        catch {
            set f [open $LogFile a]
            fconfigure $f -encoding utf-8
            puts $f $message
            close $f
            set f ""
        }
        if {$f ne ""} {catch {close $f}}
    }
}

# Work only with typed objects returned by the page iterator. Never cast
# arbitrary selections (labels, parts, wires) to off-page connector pointers.
proc ::OffPageDirection::Connectors {page} {
    set s [DboState]
    set it [$page NewOffPageConnectorsIter $s]
    Check $s NewOffPageConnectorsIter
    if {[Null $it]} {error "\u65E0\u6CD5\u8BFB\u53D6\u672C\u9875\u7684\u8DE8\u9875\u8FDE\u63A5\u7B26\u3002"}
    set result {}
    set code [catch {
        for {set o [Next $it NextOffPageConnector]} {![Null $o]} {set o [Next $it NextOffPageConnector]} {
            lappend result $o
        }
    } message]
    delete_DboPageOffPageConnectorsIter $it
    if {$code} {error $message}
    return $result
}
proc ::OffPageDirection::Pages {design} {
    set s [DboState]
    set views [$design NewViewsIter $s [::QuickToolsDbo::SchematicMode]]
    Check $s NewViewsIter
    if {[Null $views]} {error "\u65E0\u6CD5\u8BFB\u53D6\u8BBE\u8BA1\u4E2D\u7684\u539F\u7406\u56FE\u3002"}
    set result {}
    set pages NULL
    set code [catch {
        for {set v [Next $views NextView]} {![Null $v]} {set v [Next $views NextView]} {
            set sch [DboViewToDboSchematic $v]
            set pages [Read $sch NewPagesIter]
            if {[Null $pages]} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u9762\u3002"}
            for {set p [Next $pages NextPage]} {![Null $p]} {set p [Next $pages NextPage]} {lappend result $p}
            delete_DboSchematicPagesIter $pages
            set pages NULL
        }
    } message]
    if {![Null $pages]} {delete_DboSchematicPagesIter $pages}
    delete_DboLibViewsIter $views
    if {$code} {error $message}
    return $result
}
proc ::OffPageDirection::LibrarySymbol {lib name} {
    set s [DboState]
    set sym [$lib GetSymbol [DboTclHelper_sMakeCString $name] $s]
    if {![Null $sym] && [$s Succeeded]} {return $sym}
    # Cached symbol names can differ from source symbol names. Do not guess
    # their suffixes or reinterpret an opaque DboOffPageSymbol pointer.
    return NULL
}
proc ::OffPageDirection::CurrentSession {} {
    # Read the CURRENT borrowed pointer on each lookup. A pointer string is
    # not necessarily a callable Tcl object until DboSession -this wraps it.
    # Never construct a new native session, retain it globally, or delete it.
    if {![info exists ::DboSession_s_pDboSession] || [Null $::DboSession_s_pDboSession]} {
        error "\u5F53\u524D Capture \u4F1A\u8BDD\u4E0D\u53EF\u7528\u3002\u8BF7\u4FDD\u5B58\u5DE5\u4F5C\u5E76\u91CD\u542F Capture \u540E\u518D\u8BD5\u3002"
    }
    set session $::DboSession_s_pDboSession
    if {[namespace which -command $session] eq ""} {
        if {![llength [info commands DboSession]]} {
            error "\u65E0\u6CD5\u521D\u59CB\u5316 Capture \u4F1A\u8BDD\uFF0C\u7F3A\u5C11 DboSession \u63A5\u53E3\u3002\u8BF7\u91CD\u542F Capture \u540E\u518D\u8BD5\u3002"
        }
        if {[catch {DboSession -this $session} why]} {
            error "Capture \u4F1A\u8BDD\u521D\u59CB\u5316\u5931\u8D25\uFF0C\u672A\u66FF\u6362\u4EFB\u4F55\u8DE8\u9875\u7B26\u53F7\u3002\n$why"
        }
        if {[namespace which -command $session] eq ""} {
            error "\u521D\u59CB\u5316\u540E\u4ECD\u65E0\u6CD5\u4F7F\u7528 Capture \u4F1A\u8BDD\u3002\u8BF7\u4FDD\u5B58\u5DE5\u4F5C\u5E76\u91CD\u542F Capture \u540E\u518D\u8BD5\u3002"
        }
        Log "Initialized current Capture session wrapper: $session" "\u5DF2\u521D\u59CB\u5316 Capture \u4F1A\u8BDD\uFF08$session\uFF09\u3002"
    }
    return $session
}
proc ::OffPageDirection::Resolve {design pages source target} {
    # Reuse the design's actual symbol definitions, including old library
    # paths that no longer exist on this computer.
    foreach page $pages {
        foreach o [Connectors $page] {
            if {[string equal -nocase [Text $o GetSourceSymbolName] $target] &&
                [string equal -nocase [string map {\\ /} [Text $o GetSourceLibName]] [string map {\\ /} $source]]} {
                set s [DboState]
                set sym [$o GetSymbol $s]
                Check $s GetSymbol
                if {![Null $sym]} {return $sym}
            }
        }
    }
    # Do not substitute a stock symbol for a slash-named custom library part.
    set paths [list $source]
    if {[string match OFFPAGELEFT-* $target]} {
        lappend paths [file join [file dirname [info nameofexecutable]] library capsym.olb]
    }
    set session ""
    foreach path $paths {
        if {$path eq "" || ![file isfile $path]} {continue}
        if {$session eq ""} {set session [CurrentSession]}
        set s [DboState]
        if {[catch {$session GetLib [DboTclHelper_sMakeCString $path] $s} lib]} {
            # Never retry an uncertain native call or silently substitute a
            # different session. All resolution remains before the first write.
            error "\u5F53\u524D Capture \u4F1A\u8BDD\u65E0\u6CD5\u8BFB\u53D6\u7B26\u53F7\u5E93 $path\u3002\n$lib"
        }
        if {[Null $lib] || ![$s Succeeded]} {continue}
        set sym [LibrarySymbol $lib $target]
        if {![Null $sym]} {return $sym}
    }
    error "\u5728\u5F53\u524D\u8BBE\u8BA1\u53CA\u6E90\u5E93 $source \u4E2D\u5747\u672A\u627E\u5230\u914D\u5BF9\u7B26\u53F7 $target\u3002\u8BF7\u5148\u4ECE\u540C\u4E00\u7B26\u53F7\u5E93\u653E\u7F6E\u4E00\u4E2A $target\uFF0C\u518D\u91CD\u8BD5\u3002"
}

proc ::OffPageDirection::Basis {o} {
    set zero [XY [$o GetOffsetGraphicPoint [Point {0 0}]]]
    set x [XY [$o GetOffsetGraphicPoint [Point {10 0}]]]
    set y [XY [$o GetOffsetGraphicPoint [Point {0 10}]]]
    return [list [Delta $x $zero] [Delta $y $zero]]
}
proc ::OffPageDirection::Reflected {basis} {
    list [Delta {0 0} [lindex $basis 0]] [lindex $basis 1]
}
proc ::OffPageDirection::WireId {o} {
    set s [DboState]
    set wire [$o GetWire $s]
    Check $s GetWire
    if {[Null $wire]} {return ""}
    set id [$wire GetId $s]
    Check $s "GetId\uFF08\u6240\u8FDE\u5BFC\u7EBF\uFF09"
    return $id
}
proc ::OffPageDirection::Snapshot {o} {
    array set r {}
    set r(name) [Text $o GetName]
    set r(source) [Text $o GetSourceSymbolName]
    set r(library) [Text $o GetSourceLibName]
    set r(symbol) [Read $o GetSymbol]
    set r(location) [XY [Read $o GetLocation]]
    set r(hotspot) [XY [Read $o GetOffsetHotSpot]]
    set r(rotation) [Read $o GetRotation]
    set r(mirror) [MirrorFlag [Read $o GetMirror]]
    set r(color) [Read $o GetColor]
    set r(basis) [Basis $o]
    set r(wire) [WireId $o]
    set r(users) {}
    set it [Read $o NewUserPropsIter]
    if {![Null $it]} {
        set code [catch {
            for {set prop [Next $it NextUserProp]} {![Null $prop]} {set prop [Next $it NextUserProp]} {
                lappend r(users) [list [Text $prop GetName] [Text $prop GetStringValue]]
            }
        } message]
        delete_DboUserPropsIter $it
        if {$code} {error $message}
    }
    set r(display) {}
    set r(displayValues) {}
    set it [Read $o NewDisplayPropsIter]
    if {![Null $it]} {
        set code [catch {
            for {set prop [Next $it NextProp]} {![Null $prop]} {set prop [Next $it NextProp]} {
                set name [Text $prop GetName]
                # IREF may not be in NewUserPropsIter. Preserve its underlying
                # value, not a formatted label copied into an unrelated field.
                # An unreadable value aborts here, before any replacement.
                if {[string equal -nocase $name IREF]} {
                    lappend r(displayValues) [list $name [PropertyValue $o $name]]
                }
                set font [DboTclHelper_sMakeLOGFONT]
                Check [$prop GetFont $::DboLib_DEFAULT_FONT_PROPERTY $font] GetFont
                lappend r(display) [list $name [XY [Read $prop GetLocation]] \
                    [Read $prop GetRotation] [Read $prop GetColor] [Read $prop GetDisplayType] $font]
            }
        } message]
        delete_DboDisplayPropsIter $it
        if {$code} {error $message}
    }
    return [array get r]
}
proc ::OffPageDirection::MirrorFlag {value} {
    if {![string is boolean -strict $value]} {error "\u65E0\u6CD5\u8BC6\u522B\u955C\u50CF\u6807\u5FD7 $value\u3002"}
    return [expr {$value ? 1 : 0}]
}

proc ::OffPageDirection::SetVerified {o setter getter value {kind scalar}} {
    if {$kind eq "text"} {
        set before [Text $o $getter]
    } elseif {$kind eq "point"} {
        set before [XY [Read $o $getter]]
        set argument [Point $value]
    } else {
        set before [Read $o $getter]
        set argument $value
    }
    if {$getter eq "GetMirror"} {set before [MirrorFlag $before]}
    # Capture can return code 1 for a setter. Avoid no-op writes altogether;
    # never assume that code 1 by itself means success.
    if {$before eq $value} {return}
    if {$kind eq "text"} {
        set argument [DboTclHelper_sMakeCString $value]
    }
    set code [catch {$o $setter $argument} result]
    if {$kind eq "text"} {::QuickToolsDbo::FreeStrings [list $argument]}
    if {$code} {error $result}
    if {$kind eq "text"} {
        set after [Text $o $getter]
    } elseif {$kind eq "point"} {
        set after [XY [Read $o $getter]]
    } else {set after [Read $o $getter]}
    if {$getter eq "GetMirror"} {set after [MirrorFlag $after]}
    if {![$result Succeeded] && [$result Code] != 1} {Check $result $setter}
    if {$after ne $value} {error "$setter \u5199\u5165\u540E\u6821\u9A8C\u5931\u8D25\uFF0C\u9884\u671F $value\uFF0C\u5B9E\u9645\u4E3A $after\uFF0C\u8FD4\u56DE\u7801\u4E3A [$result Code]\u3002"}
    if {![$result Succeeded]} {
        set statusCode [$result Code]
        Log "$setter code=$statusCode, verified actual value=$after" "$setter \u8FD4\u56DE\u7801\u4E3A $statusCode\uFF0C\u5DF2\u6838\u5BF9\u5B9E\u9645\u503C $after\u3002"
    }
}
proc ::OffPageDirection::Orient {o basis snapshot} {
    array set r $snapshot
    SetVerified $o SetRotation GetRotation $r(rotation)
    SetVerified $o SetMirror GetMirror $r(mirror)
    if {[Basis $o] eq $basis} {return}
    # Toggle the local reflection first. If Capture mirrors the other local
    # axis, one half-turn completes the desired reflection. No 8-state trial
    # loop on live objects. The final basis MUST match the requested basis.
    SetVerified $o SetMirror GetMirror [expr {!$r(mirror)}]
    set actual [Basis $o]
    if {$actual eq $basis} {return}
    set opposite [list [Delta {0 0} [lindex $basis 0]] [Delta {0 0} [lindex $basis 1]]]
    if {$actual ne $opposite} {error "\u4E0D\u652F\u6301\u5F53\u524D\u7684\u955C\u50CF\u53D8\u6362\uFF0C\u5DF2\u505C\u6B62\u5207\u6362\u3002"}
    set rotations [list $::DboValue_NOROTATION $::DboValue_NINETY $::DboValue_ONEEIGHTY $::DboValue_TWOSEVENTY]
    set index [lsearch -exact $rotations $r(rotation)]
    if {$index < 0} {error "\u65E0\u6CD5\u8BC6\u522B\u539F\u65CB\u8F6C\u89D2\u5EA6 $r(rotation)\u3002"}
    SetVerified $o SetRotation GetRotation [lindex $rotations [expr {($index+2)%4}]]
    if {[Basis $o] ne $basis} {error "\u5F53\u524D\u65B9\u5411\u4E0B\u65E0\u6CD5\u4FDD\u6301\u8FDE\u63A5\u7B26\u7684\u63A5\u7EBF\u4FA7\u4E0D\u53D8\u3002"}
}
proc ::OffPageDirection::RestoreProperties {o snapshot} {
    array set r $snapshot
    SetVerified $o SetName GetName $r(name) text
    SetVerified $o SetColor GetColor $r(color)
    foreach pair $r(users) {
        SetPropertyVerified $o [lindex $pair 0] [lindex $pair 1]
    }
    if {[info exists r(displayValues)]} {
        foreach pair $r(displayValues) {SetPropertyVerified $o [lindex $pair 0] [lindex $pair 1]}
    }
    set failures {}
    foreach item $r(display) {
        foreach {name xy rot color type font} $item break
        # Process every saved display property, including during recovery.
        # Do not let a failure on IREF prevent restoring the Name label.
        if {[catch {RestoreDisplay $o $item} why]} {lappend failures "$name\uFF1A$why"}
    }
    if {[llength $failures]} {error "\u663E\u793A\u5C5E\u6027\u6062\u590D\u5931\u8D25\u3002\n[join $failures "\n"]"}
}
proc ::OffPageDirection::RestoreDisplay {o item} {
        foreach {name xy rot color type font} $item break
        set s [DboState]
        set p [$o GetDisplayProp [DboTclHelper_sMakeCString $name] $s]
        set created 0
        if {[Null $p]} {
            # GetDisplayProp may leave a not-found status. Use a new DboState
            # for creation. No pointers owned by the deleted instance are used.
            set createStatus [DboState]
            set p [$o NewDisplayProp $createStatus [DboTclHelper_sMakeCString $name] [Point $xy] $rot $font $color]
            if {[Null $p]} {error "\u65E0\u6CD5\u91CD\u5EFA\u7F3A\u5931\u7684\u663E\u793A\u5C5E\u6027 $name\u3002"}
            Check $createStatus "NewDisplayProp $name"
            set lookupStatus [DboState]
            set retained [$o GetDisplayProp [DboTclHelper_sMakeCString $name] $lookupStatus]
            Check $lookupStatus "GetDisplayProp\uFF08\u91CD\u5EFA\u540E\u56DE\u8BFB $name\uFF09"
            if {[Null $retained]} {error "Capture \u672A\u4FDD\u7559\u91CD\u5EFA\u7684\u663E\u793A\u5C5E\u6027 $name\u3002"}
            set p $retained
            set created 1
            Log "Recreated display property: $name" "\u5DF2\u91CD\u5EFA\u663E\u793A\u5C5E\u6027 $name\u3002"
        } else {Check $s "GetDisplayProp $name"}
        SetVerified $p SetLocation GetLocation $xy point
        SetVerified $p SetRotation GetRotation $rot
        SetVerified $p SetColor GetColor $color
        SetVerified $p SetDisplayType GetDisplayType $type
        # NewDisplayProp already received the saved font.
        if {!$created} {Check [$p SetFont $font] SetDisplayFont}
}
proc ::OffPageDirection::Verify {o snapshot expected basis} {
    array set r $snapshot
    set s [DboState]
    if {[Text $o GetName] ne $r(name)} {error "\u66FF\u6362\u540E\u7F51\u7EDC\u540D\u79F0\u53D1\u751F\u53D8\u5316\u3002"}
    if {![string equal -nocase [Text $o GetSourceSymbolName] $expected]} {error "Capture \u672A\u4FDD\u7559\u76EE\u6807\u7B26\u53F7 $expected\u3002"}
    if {[XY [Read $o GetOffsetHotSpot]] ne $r(hotspot)} {error "\u8FDE\u63A5\u70B9\u4F4D\u7F6E\u53D1\u751F\u53D8\u5316\u3002"}
    if {[Basis $o] ne $basis} {error "\u7B26\u53F7\u65B9\u5411\u672A\u6309\u9884\u671F\u5207\u6362\u3002"}
    if {[Read $o GetColor] ne $r(color)} {error "\u8FDE\u63A5\u7B26\u989C\u8272\u53D1\u751F\u53D8\u5316\u3002"}
    if {[string equal -nocase $expected $r(source)] &&
        ([Read $o GetRotation] ne $r(rotation) || [MirrorFlag [Read $o GetMirror]] ne $r(mirror))} {
        error "\u539F\u8FDE\u63A5\u7B26\u7684\u65CB\u8F6C\u89D2\u5EA6\u6216\u955C\u50CF\u72B6\u6001\u53D1\u751F\u53D8\u5316\u3002"
    }
    if {[WireId $o] ne $r(wire)} {error "\u8FDE\u63A5\u7B26\u6240\u8FDE\u7684\u5BFC\u7EBF\u53D1\u751F\u53D8\u5316\u3002"}
    foreach pair $r(users) {
        if {[PropertyValue $o [lindex $pair 0]] ne [lindex $pair 1]} {error "\u672A\u80FD\u4FDD\u7559\u81EA\u5B9A\u4E49\u5C5E\u6027 [lindex $pair 0]\u3002"}
    }
    if {[info exists r(displayValues)]} {
        foreach pair $r(displayValues) {
            if {[PropertyValue $o [lindex $pair 0]] ne [lindex $pair 1]} {error "\u663E\u793A\u5C5E\u6027 [lindex $pair 0] \u7684\u539F\u59CB\u503C\u53D1\u751F\u53D8\u5316\u3002"}
        }
    }
    foreach item $r(display) {
        foreach {name xy rot color type font} $item break
        set p [$o GetDisplayProp [DboTclHelper_sMakeCString $name] $s]
        if {[Null $p]} {error "\u7F3A\u5C11\u663E\u793A\u5C5E\u6027 $name\u3002"}
        if {[XY [$p GetLocation $s]] ne $xy || [$p GetRotation $s] != $rot ||
            [$p GetColor $s] != $color || [$p GetDisplayType $s] != $type} {
            error "\u663E\u793A\u5C5E\u6027 $name \u53D1\u751F\u53D8\u5316\u3002"
        }
        VerifyDisplayFont $p $font $name
    }
}

proc ::OffPageDirection::VerifyDisplayFont {property savedFont name} {
    set actualFont ""
    set code [catch {
        set lib [$property GetContainingLib]
        if {[Null $lib]} {error "\u65E0\u6CD5\u8BFB\u53D6\u5B57\u4F53\u5E93\u3002"}
        set expected [$lib GetFontId $savedFont]
        set actualFont [DboTclHelper_sMakeLOGFONT]
        Check [$property GetFont $::DboLib_DEFAULT_FONT_PROPERTY $actualFont] "GetFont ($name)"
        set actual [$lib GetFontId $actualFont]
        if {![string is integer -strict $expected] || $expected < 0 ||
            ![string is integer -strict $actual] || $actual < 0} {error "\u65E0\u6CD5\u8BFB\u53D6\u5B57\u4F53 ID\u3002"}
    } message]
    if {$actualFont ne "" && [llength [info commands DboTclHelper_sDeleteLOGFONT]]} {
        catch {DboTclHelper_sDeleteLOGFONT $actualFont}
    }
    if {$code} {
        Log "Display font verification unavailable for $name: $message" "\u65E0\u6CD5\u6838\u5B9E $name \u7684\u663E\u793A\u5B57\u4F53\u3002$message"
    } elseif {$expected != $actual} {
        error "$name \u7684\u663E\u793A\u5B57\u4F53\u53D1\u751F\u53D8\u5316\uFF0C\u9884\u671F\u5B57\u4F53 ID \u4E3A $expected\uFF0C\u5B9E\u9645\u4E3A $actual\u3002"
    }
}
proc ::OffPageDirection::Replace {page object snapshot symbol name basis currentIdVar} {
    upvar 1 $currentIdVar currentId
    array set r $snapshot
    set s [DboState]
    Log "Replacing id=$currentId name=$r(name) $r(source) -> $name" "\u6B63\u5728\u5207\u6362 $r(name) \u7684\u65B9\u5411\uFF08$r(source) \u2192 $name\uFF09\u3002"
    # Native replacement owns the original object's lifetime. Never dereference
    # 'object' again after this call, even when Capture returns an error status.
    set fresh [$page ReplaceGraphicInst $object $symbol [DboTclHelper_sMakeCString $r(name)] $s]
    if {[Null $fresh]} {error "\u66FF\u6362\u7B26\u53F7\u5931\u8D25\uFF0CReplaceGraphicInst \u8FD4\u56DE NULL\u3002"}
    if {[$fresh GetObjectType] != 38} {error "\u66FF\u6362\u540E\u8FD4\u56DE\u7684\u5BF9\u8C61\u4E0D\u662F\u8DE8\u9875\u8FDE\u63A5\u7B26\u3002"}
    set ns [DboGraphicInstanceToDboNetSymbolInstance $fresh]
    set o [DboNetSymbolInstanceToDboOffPageConnector $ns]
    set idStatus [DboState]
    set currentId [$o GetId $idStatus]
    # Restore/check the net name BEFORE orientation, location or style. The
    # native packageName argument is the instance name, not the library name.
    SetVerified $o SetName GetName $r(name) text
    Check $s ReplaceGraphicInst
    Orient $o $basis $snapshot
    set hot [XY [$o GetOffsetHotSpot $idStatus]]
    set loc [XY [$o GetLocation $idStatus]]
    set shift [Delta $r(hotspot) $hot]
    set position [list [expr {[lindex $loc 0]+[lindex $shift 0]}] [expr {[lindex $loc 1]+[lindex $shift 1]}]]
    SetVerified $o SetLocation GetLocation $position point
    RestoreProperties $o $snapshot
    DboTclHelper_sEvalPage $page
    Verify $o $snapshot $name $basis
    Log "Verified id=$currentId name=$r(name) hotspot=$r(hotspot) symbol=$name" "\u5DF2\u6821\u9A8C $r(name) \u7684\u7B26\u53F7 $name \u548C\u8FDE\u63A5\u70B9 $r(hotspot)\uFF08ID $currentId\uFF09\u3002"
    return $o
}

# Recovery is intentionally separate from forward replacement: never call
# Orient while rolling back. Attempt independent saved fields even if one
# fails, particularly the net name. Do not stop recovery at a style error.
proc ::OffPageDirection::RestoreOriginal {page o saved idVar} {
    upvar 1 $idVar id
    array set r $saved
    set failures {}
    if {[catch {SetVerified $o SetName GetName $r(name) text} why]} {lappend failures "\u7F51\u7EDC\u540D\u79F0\uFF1A$why"}
    if {![string equal -nocase [Text $o GetSourceSymbolName] $r(source)]} {
        set s [DboState]
        set fresh [$page ReplaceGraphicInst $o $r(symbol) [DboTclHelper_sMakeCString $r(name)] $s]
        # Old o is invalid from this point. Never try it after a native failure.
        if {[Null $fresh]} {error "\u6062\u590D\u539F\u7B26\u53F7\u65F6 ReplaceGraphicInst \u8FD4\u56DE NULL\uFF0C\u65E0\u6CD5\u5B89\u5168\u5730\u7EE7\u7EED\u4F7F\u7528\u539F\u5BF9\u8C61\u3002"}
        if {[$fresh GetObjectType] != 38} {error "\u6062\u590D\u65F6\u8FD4\u56DE\u7684\u5BF9\u8C61\u4E0D\u662F\u8DE8\u9875\u8FDE\u63A5\u7B26\u3002"}
        set o [DboNetSymbolInstanceToDboOffPageConnector [DboGraphicInstanceToDboNetSymbolInstance $fresh]]
        set id [Read $o GetId]
        if {[catch {Check $s "ReplaceGraphicInst\uFF08\u6062\u590D\u539F\u7B26\u53F7\uFF09"} why]} {lappend failures $why}
    }
    foreach action [list \
        [list SetVerified $o SetName GetName $r(name) text] \
        [list SetVerified $o SetRotation GetRotation $r(rotation)] \
        [list SetVerified $o SetMirror GetMirror $r(mirror)] \
        [list SetVerified $o SetLocation GetLocation $r(location) point] \
        [list RestoreProperties $o $saved]] {
        if {[catch {eval $action} why]} {lappend failures $why}
    }
    if {[catch {DboTclHelper_sEvalPage $page} why]} {lappend failures $why}
    if {[catch {Verify $o $saved $r(source) $r(basis)} why]} {lappend failures $why}
    if {[llength $failures]} {error "\u6062\u590D\u65F6\u51FA\u73B0\u9519\u8BEF\u3002\n[join $failures "\n"]"}
    Log "RESTORED id=$id name=$r(name) symbol=$r(source) rotation=$r(rotation) mirror=$r(mirror) location=$r(location)" "\u5DF2\u6062\u590D $r(name) \u7684\u539F\u7B26\u53F7 $r(source)\uFF08ID $id\uFF09\u3002"
}

proc ::OffPageDirection::Execute {} {
    set page [GetActivePage]
    if {[Null $page]} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"}
    array set selected {}
    set s [DboState]
    foreach o [GetSelectedObjects] {
        if {[DboBaseObject_GetObjectType $o] == 38} {set selected([$o GetId $s]) 1}
    }
    if {![array size selected]} {error "\u8BF7\u9009\u4E2D\u8DE8\u9875\u7B26\u53F7\u672C\u4F53\uFF0C\u518D\u6309 Alt+F5\u3002\u4EC5\u9009\u4E2D\u7F51\u7EDC\u540D\u79F0\u65F6\u65E0\u6CD5\u5207\u6362\u65B9\u5411\u3002"}
    set design [$page GetContainingLib]
    set pages [Pages $design]
    set plan {}
    set skipped 0
    array set symbols {}
    foreach o [Connectors $page] {
        set id [$o GetId $s]
        if {![info exists selected($id)]} {continue}
        if {[string equal -nocase [Text $o GetSourceSymbolName] O-L-I]} {incr skipped; continue}
        if {[$o IsObjLocked]} {error "\u6240\u9009\u8DE8\u9875\u8FDE\u63A5\u7B26\u5DF2\u9501\u5B9A\uFF08ID $id\uFF09\u3002"}
        array set r [Snapshot $o]
        Log "SNAPSHOT id=$id name=[list $r(name)] source=$r(source) rotation=$r(rotation) mirror=$r(mirror) location=$r(location) hotspot=$r(hotspot)" "\u5DF2\u8BB0\u5F55 $r(name) \u7684\u539F\u59CB\u72B6\u6001\uFF08ID $id\uFF0C\u7B26\u53F7 $r(source)\uFF09\u3002"
        set target [Target $r(source)]
        set key [list $r(library) $target]
        if {![info exists symbols($key)]} {set symbols($key) [Resolve $design $pages $r(library) $target]}
        set symbol $symbols($key)
        lappend plan [list $id [array get r] $symbol $target]
    }
    if {[llength $plan] + $skipped != [array size selected]} {error "\u8BF7\u4EC5\u9009\u62E9\u5F53\u524D\u9875\u4E0A\u7684\u8DE8\u9875\u8FDE\u63A5\u7B26\u3002"}
    if {$skipped} {Log "Skipped $skipped O-L-I connector(s)" "\u5DF2\u8DF3\u8FC7 $skipped \u4E2A O-L-I \u8FDE\u63A5\u7B26\u3002"}
    if {![llength $plan]} {return}
    # The user explicitly requested direct execution, including the first use.
    # Backup/usage guidance is in Alt+F1; validation and recovery stay enabled.
    # All lookups and snapshots completed before the first write. Clear editor
    # selection before replacement to avoid dangling selected-object pointers.
    UnSelectAll
    set journal {}
    set changed 0
    set currentId ""
    set inFlight 0
    set code [catch {
        foreach item $plan {
            set inFlight 0
            foreach {currentId snapshot symbol target} $item break
            array set r $snapshot
            set o [$page GetOffPageConnectorFromID $currentId]
            if {[Null $o]} {error "\u66FF\u6362\u524D\u5DF2\u627E\u4E0D\u5230\u6240\u9009\u8FDE\u63A5\u7B26\uFF08ID $currentId\uFF09\u3002"}
            lappend journal [list $currentId $snapshot]
            set inFlight 1
            Replace $page $o $snapshot $symbol $target [Reflected $r(basis)] currentId
            set journal [lreplace $journal end end [list $currentId $snapshot]]
            set inFlight 0
            incr changed
        }
        Check [$page MarkModified] MarkModified
        DboTclHelper_sEvalPage $page
    } message]
    if {$code} {
        set details $::errorInfo
        # The failing native call may already have returned a new object ID.
        if {$inFlight} {set journal [lreplace $journal end end [list $currentId $snapshot]]}
        set failures {}
        for {set i [expr {[llength $journal]-1}]} {$i >= 0} {incr i -1} {
            foreach {id saved} [lindex $journal $i] break
            array set old $saved
            if {[catch {
                set o [$page GetOffPageConnectorFromID $id]
                if {[Null $o]} {error "\u627E\u4E0D\u5230\u66FF\u6362\u540E\u7684\u8FDE\u63A5\u7B26\uFF08ID $id\uFF09\u3002"}
                if {[catch {Verify $o $saved $old(source) $old(basis)}]} {
                    RestoreOriginal $page $o $saved id
                }
            } why]} {lappend failures "$old(name)\uFF1A$why"}
        }
        catch {DboTclHelper_sEvalPage $page}
        catch {Menu "View::Zoom::Redraw"}
        catch {Log "FAILED: $details" "\u5207\u6362\u5931\u8D25\u3002$message"}
        if {[llength $failures]} {
            Log "RESTORE FAILURES: $failures" "\u539F\u7B26\u53F7\u672A\u80FD\u5168\u90E8\u6062\u590D\uFF0C\u8BF7\u52FF\u4FDD\u5B58\u3002"
            error "\u6062\u590D\u539F\u7B26\u53F7\u5931\u8D25\uFF01\u8BF7\u52FF\u4FDD\u5B58\u5F53\u524D\u8BBE\u8BA1\u3002\u8BF7\u5173\u95ED\u8BBE\u8BA1\u540E\u91CD\u65B0\u6253\u5F00\u5907\u4EFD\u3002\n\n$message\n[join $failures "\n"]"
        }
        error "$message\n\n\u5DF2\u6062\u590D\u5904\u7406\u8FC7\u7684\u8FDE\u63A5\u7B26\uFF0C\u672C\u6B21\u5207\u6362\u672A\u5B8C\u6210\u3002"
    }
    catch {Menu "View::Zoom::Redraw"}
    Log "SUCCESS: changed=$changed; names, connection points and wire IDs verified" "\u5DF2\u5207\u6362 $changed \u4E2A\u8DE8\u9875\u7B26\u53F7\uFF0C\u5DF2\u6838\u5BF9\u7F51\u7EDC\u540D\u79F0\u3001\u8FDE\u63A5\u70B9\u548C\u5BFC\u7EBF ID\u3002"
}
proc ::OffPageDirection::Run {} {
    variable Busy
    variable LogFile
    if {$Busy} {return}
    set Busy 1
    set code [catch {
        set LogFile [::OrCADQuickTools::TempPath OrCADOffPageToggle.log]
        Log "--- [clock format [clock seconds]] version=0.2.5 ---" "\u5F00\u59CB\u68C0\u67E5\u6240\u9009\u7B26\u53F7\u3002"
        Execute
    } message]
    set Busy 0
    if {$code} {
        catch {Log "ERROR: $message\n$::errorInfo" "$message"}
        tk_messageBox -type ok -icon error -title "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411 - Alt+F5" \
            -message "\u8DE8\u9875\u7B26\u53F7\u65B9\u5411\u5207\u6362\u672A\u5B8C\u6210\u3002\n$message\n\n\u8BCA\u65AD\u65E5\u5FD7\n$LogFile"
    }
}
# END MODULE: 03 OFF-PAGE INPUT/OUTPUT GRAPHIC TOGGLE

# ============================================================================
# BEGIN MODULE: 04 MOUSE NAVIGATION CONTROLLER
# Development source: src/OrCADWheelZoom.tcl
# ============================================================================
# Tcl 8.4 compatible; optional companion for OrCADWheelZoom.exe.
# Native view identity is checked here, never inferred from page/title text.
namespace eval ::OrCADWheel {
    variable Directory [file dirname [info script]]
    if {![info exists Enabled]} { variable Enabled 0 }
    if {![info exists Timer]} { variable Timer "" }
    if {![info exists CheckTimer]} {variable CheckTimer ""}
    if {![info exists Running]} {variable Running 0}
    foreach {name initial} {WriteFailures 0 HealthFailures 0 Recovering 0 Recoveries 0 RecoveryWindow 0 NextRecovery 0 StopChannel {} StartNotify 0} {
        if {![info exists $name]} {variable $name $initial}
    }
    unset name initial
    if {![info exists StateFile]} {variable StateFile ""}
    variable LogFile [::OrCADQuickTools::TempPath OrCADWheelZoom-[pid].log]
    variable ControllerLogFile [::OrCADQuickTools::TempPath OrCADWheelZoom-[pid]-controller.log]
    variable Preference [::OrCADQuickTools::PreferencePath wheel-zoom.enabled]
}

proc ::OrCADWheel::Log {message} {
    variable ControllerLogFile
    set f ""
    catch {
        set f [open $ControllerLogFile a]
        fconfigure $f -encoding utf-8
        puts $f "[clock format [clock seconds] -format {%Y-%m-%dT%H:%M:%S}] $message"
        close $f
        set f ""
    }
    if {$f ne ""} {catch {close $f}}
}

# Enabled is the user's intent. Transient runtime faults must not silently turn
# it off. Recovery is single-instance and limited to three attempts per minute.
proc ::OrCADWheel::Recover {reason} {
    variable Enabled; variable Running; variable Recovering
    variable Recoveries; variable RecoveryWindow; variable NextRecovery
    variable CheckTimer; variable HealthFailures; variable StopChannel
    if {!$Enabled || $CheckTimer ne "" || $StopChannel ne ""} {return}
    set now [clock seconds]
    if {$now < $NextRecovery} {return}
    if {$now - $RecoveryWindow >= 60} {set RecoveryWindow $now; set Recoveries 0}
    if {$Recoveries >= 3} {
        set NextRecovery [expr {$RecoveryWindow + 60}]
        Log "\u5DF2\u8FBE\u5230\u6BCF\u5206\u949F\u91CD\u8BD5\u4E0A\u9650\uFF0C\u4E0B\u6B21\u6062\u590D\u65F6\u95F4\u6233\u4E3A $NextRecovery\u3002\u539F\u56E0\uFF1A$reason"
        return
    }
    incr Recoveries
    set NextRecovery [expr {$now + 10}]
    set Running 0; set Recovering 1; set HealthFailures 0
    Log "\u7B2C $Recoveries \u6B21\u5C1D\u8BD5\u6062\u590D\u9F20\u6807\u5BFC\u822A\u3002\u539F\u56E0\uFF1A$reason"
    if {[catch {RequestStop} err]} {
        set Recovering 0
        Log "\u65E0\u6CD5\u8BF7\u6C42\u505C\u6B62\u8F85\u52A9\u7A0B\u5E8F\uFF0C\u5C06\u7EE7\u7EED\u91CD\u8BD5\u3002$err"
    }
}

# The worker waits for the native mutex. Capture reads its result only after
# pipe EOF, so a stuck helper never blocks the Capture event loop.
proc ::OrCADWheel::RequestStop {} {
    variable Directory; variable StopChannel; variable StateFile
    if {$StopChannel ne ""} {return}
    if {$StateFile ne ""} {catch {WriteText $StateFile 0}}
    set helper [file join $Directory OrCADWheelZoom.exe]
    set channel [open [linsert [list $helper --stop [pid]] 0 |] r]
    fconfigure $channel -blocking 0
    fileevent $channel readable [list ::OrCADWheel::ReadStopResult $channel]
    set StopChannel $channel
}

proc ::OrCADWheel::ReadStopResult {channel} {
    catch {read $channel}
    if {![eof $channel]} {return}
    fileevent $channel readable {}
    # This worker emits no stdout and only closes the pipe on process exit.
    # Blocking close at EOF gives Tcl the actual child exit status.
    fconfigure $channel -blocking 1
    set failed [catch {close $channel} message]
    StopFinished $failed $message
}

proc ::OrCADWheel::StopFinished {failed message} {
    variable StopChannel; variable StateFile; variable Enabled
    variable Recovering; variable StartNotify
    set StopChannel ""
    if {$failed} {
        set Recovering 0
        Log "\u672A\u80FD\u786E\u8BA4\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u9000\u51FA\u3002$message"
        catch {puts "\u672A\u80FD\u786E\u8BA4\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u9000\u51FA\u3002$message"}
        if {!$Enabled || $StartNotify} {
            catch {tk_messageBox -type ok -icon warning -title "\u9F20\u6807\u5BFC\u822A" \
                -message "\u672A\u80FD\u786E\u8BA4\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u9000\u51FA\u3002\n$message"}
        }
        return
    }
    if {$StateFile ne ""} {
        catch {file delete -- $StateFile "$StateFile.status"}
        set StateFile ""
    }
    if {$Enabled} {
        if {[catch {StartHelper $StartNotify} message]} {
            if {$Recovering} {
                set Recovering 0
                Log "\u65E0\u6CD5\u91CD\u65B0\u542F\u52A8\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u3002$message"
            } else {Fail $message $StartNotify}
        }
    } else {
        catch {puts "\u9F20\u6807\u5BFC\u822A\u5DF2\u5173\u95ED\u3002"}
    }
}

proc ::OrCADWheel::ReadText {path} {
    set f [open $path r]
    if {[catch {fconfigure $f -encoding utf-8; set result [read $f]; close $f} err]} {catch {close $f}; error $err}
    return [string trim $result]
}

proc ::OrCADWheel::WriteText {path text} {
    set f [open $path w]
    if {[catch {fconfigure $f -encoding utf-8; puts $f $text; close $f} err]} {catch {close $f}; error $err}
}

proc ::OrCADWheel::Remember {value} {
    variable Preference
    if {$Preference eq ""} {error "\u6CA1\u6709\u53EF\u5199\u76EE\u5F55\uFF0C\u65E0\u6CD5\u4FDD\u5B58\u9F20\u6807\u5BFC\u822A\u8BBE\u7F6E\u3002"}
    file mkdir [file dirname $Preference]
    ::OrCADWheel::WriteText $Preference $value
}

proc ::OrCADWheel::Fail {message notify} {
    variable LogFile; variable ControllerLogFile
    Log "\u9F20\u6807\u5BFC\u822A\u542F\u52A8\u5931\u8D25\u3002$message"
    catch {::OrCADWheel::Disable}
    puts "\u9F20\u6807\u5BFC\u822A\u672A\u542F\u52A8\u3002$message\n\u65E5\u5FD7\uFF1A$LogFile"
    if {$notify} {
        catch {tk_messageBox -icon error -type ok -title "\u9F20\u6807\u5BFC\u822A" \
            -message "\u9F20\u6807\u5BFC\u822A\u542F\u52A8\u5931\u8D25\u3002\n$message\n\n\u8BCA\u65AD\u65E5\u5FD7\uFF1A\n$ControllerLogFile\n$LogFile"}
    }
}

proc ::OrCADWheel::CheckStarted {attempt notify} {
    variable Enabled
    variable Running
    variable CheckTimer
    variable StateFile
    variable Recovering
    variable HealthFailures
    set CheckTimer ""
    if {!$Enabled} {return}
    set status ""
    catch {
        if {[clock seconds] - [file mtime "$StateFile.status"] <= 5} {
            set status [ReadText "$StateFile.status"]
        }
    }
    if {[string match "running*" $status]} {
        if {$Recovering} {Log "\u9F20\u6807\u5BFC\u822A\u5DF2\u6062\u590D\u8FD0\u884C\u3002"}
        set Recovering 0; set HealthFailures 0
        set Running 1
        puts "\u9F20\u6807\u5BFC\u822A\u5DF2\u5F00\u542F\u3002\u6EDA\u8F6E\u7F29\u653E\uFF0C\u6309\u4F4F\u53F3\u952E\u62D6\u52A8\u753B\u5E03\u3002"
        if {$notify} {
            if {[catch {Remember 1} message]} {Log "\u65E0\u6CD5\u4FDD\u5B58\u9F20\u6807\u5BFC\u822A\u8BBE\u7F6E\u3002$message"}
        }
        set ::OrCADWheel::StartNotify 0
        return
    }
    if {[string match "error:*" $status] || $status == "stopped" || $attempt >= 25} {
        if {$status == "" || $status == "starting"} {set status "\u8F85\u52A9\u7A0B\u5E8F\u542F\u52A8\u8D85\u65F6\u3002"}
        if {$status == "stopped"} {set status "\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u505C\u6B62\uFF08stopped\uFF09\u3002"}
        if {$Recovering} {
            set Recovering 0; set Running 0
            Log "\u6062\u590D\u9F20\u6807\u5BFC\u822A\u5931\u8D25\uFF0C\u7A0D\u540E\u91CD\u8BD5\u3002$status"
            return
        }
        ::OrCADWheel::Fail $status $notify
        return
    }
    set CheckTimer [after 200 [list ::OrCADWheel::CheckStarted [expr {$attempt+1}] $notify]]
}

proc ::OrCADWheel::Heartbeat {} {
    variable Enabled
    variable Timer
    variable StateFile
    variable Running
    variable WriteFailures
    variable HealthFailures
    variable CheckTimer
    variable StopChannel
    set Timer ""
    if {!$Enabled} {return}
    if {$StopChannel ne "" || $StateFile eq ""} {
        if {$StopChannel eq ""} {Recover "\u8F85\u52A9\u7A0B\u5E8F\u672A\u8FD0\u884C\u3002"}
        set Timer [after 400 ::OrCADWheel::Heartbeat]
        return
    }
    set active 0
    catch {set active [expr {[IsSchematicViewActive] == 1}]}
    if {[catch {
        # Fresh controller state enables hover routing. Native window class and
        # active MDI page determine scope even when an edit field owns focus.
        ::OrCADWheel::WriteText $StateFile "hover $active"
    } err]} {
        incr WriteFailures
        if {$WriteFailures == 1 || $WriteFailures % 25 == 0} {
            Log "\u5199\u5165\u9F20\u6807\u5BFC\u822A\u72B6\u6001\u5931\u8D25 $WriteFailures \u6B21\uFF0C\u5C06\u7EE7\u7EED\u91CD\u8BD5\u3002$err"
        }
        set Timer [after 400 ::OrCADWheel::Heartbeat]
        return
    }
    if {$WriteFailures > 0} {Log "\u8FDE\u7EED\u5931\u8D25 $WriteFailures \u6B21\u540E\uFF0C\u72B6\u6001\u5199\u5165\u5DF2\u6062\u590D\u3002"; set WriteFailures 0}
    if {$Running && [catch {
        if {[clock seconds] - [file mtime "$StateFile.status"] > 5} {error "\u8F85\u52A9\u7A0B\u5E8F\u5FC3\u8DF3\u8D85\u65F6\u3002"}
        set status ""
        set status [::OrCADWheel::ReadText "$StateFile.status"]
        # An empty read may overlap the helper's small status write.
        if {$status == "stopped" || [string match "error:*" $status]} {error "\u8F85\u52A9\u7A0B\u5E8F\u672A\u8FD0\u884C\u3002\u72B6\u6001\uFF1A$status"}
    } err]} {
        incr HealthFailures
        if {$HealthFailures == 1} {Log "\u8F85\u52A9\u7A0B\u5E8F\u72B6\u6001\u5F02\u5E38\uFF0C\u6B63\u5728\u590D\u67E5\u3002$err"}
        if {$HealthFailures >= 3} {::OrCADWheel::Recover $err}
    } else {
        set HealthFailures 0
    }
    if {!$Running && $CheckTimer eq ""} {::OrCADWheel::Recover "\u8F85\u52A9\u7A0B\u5E8F\u672A\u8FD0\u884C\u3002"}
    set Timer [after 400 ::OrCADWheel::Heartbeat]
}

proc ::OrCADWheel::Enable {{notify 0}} {
    variable Directory; variable Enabled; variable Running; variable Timer
    variable StateFile; variable StopChannel; variable StartNotify
    variable Recovering; variable Recoveries; variable NextRecovery
    variable WriteFailures; variable HealthFailures
    if {$Enabled} {return}
    set Recovering 0; set Recoveries 0; set NextRecovery 0
    set WriteFailures 0; set HealthFailures 0
    Log "\u8BF7\u6C42\u5F00\u542F\u9F20\u6807\u5BFC\u822A\u3002notify=$notify"
    set helper [file join $Directory OrCADWheelZoom.exe]
    if {![file exists $helper]} {error "\u627E\u4E0D\u5230 OrCADWheelZoom.exe\u3002\u8BF7\u5C06\u5B83\u548C OrCADQuickTools.tcl \u653E\u5728\u540C\u4E00\u76EE\u5F55\u3002"}
    set Enabled 1
    set Running 0
    set StartNotify $notify
    if {[catch {
        if {$StopChannel eq ""} {
            if {$StateFile eq ""} {StartHelper $notify} else {RequestStop}
        }
    } err]} {
        catch {::OrCADWheel::Disable}
        error $err
    }
    if {$Timer eq ""} {set Timer [after 400 ::OrCADWheel::Heartbeat]}
}

proc ::OrCADWheel::StartHelper {notify} {
    variable Directory; variable StateFile; variable CheckTimer
    set path [::OrCADQuickTools::TempPath OrCADWheelZoom-[pid]-[clock clicks].state]
    if {$path eq ""} {error "\u627E\u4E0D\u5230\u53EF\u4F9B\u9F20\u6807\u5BFC\u822A\u5199\u5165\u7684\u4E34\u65F6\u76EE\u5F55\u3002"}
    set StateFile $path
    set active 0
    catch {set active [expr {[IsSchematicViewActive] == 1}]}
    WriteText $StateFile "hover $active"
    WriteText "$StateFile.status" starting
    exec [file join $Directory OrCADWheelZoom.exe] --run [pid] $StateFile &
    set CheckTimer [after 200 [list ::OrCADWheel::CheckStarted 0 $notify]]
}

proc ::OrCADWheel::Disable {} {
    variable Enabled
    variable Timer
    variable StateFile
    variable Running
    variable CheckTimer
    variable Recovering
    Log "\u8BF7\u6C42\u5173\u95ED\u9F20\u6807\u5BFC\u822A\u3002enabled=$Enabled running=$Running"
    set Enabled 0
    set Running 0
    set Recovering 0
    if {$Timer != ""} {after cancel $Timer; set Timer ""}
    if {$CheckTimer != ""} {after cancel $CheckTimer; set CheckTimer ""}
    if {$StateFile ne ""} {RequestStop}
}

proc ::OrCADWheel::Toggle {} {
    variable Enabled
    Log "\u901A\u8FC7\u83DC\u5355\u5207\u6362\u9F20\u6807\u5BFC\u822A\u3002enabled=$Enabled"
    if {[catch {
        if {$Enabled} {
            set failed [catch {::OrCADWheel::Remember 0} preferenceError]
            ::OrCADWheel::Disable
            if {$failed} {error $preferenceError}
        } else {::OrCADWheel::Enable 1}
    } err]} {
        tk_messageBox -icon error -type ok -title "\u9F20\u6807\u5BFC\u822A" -message "\u5207\u6362\u9F20\u6807\u5BFC\u822A\u65F6\u53D1\u751F\u9519\u8BEF\u3002\n$err"
        return
    }
    # Successful enable/disable is quiet; usage is available in Alt+F1.
}

proc ::OrCADWheel::AutoStart {} {
    variable Preference
    if {[file exists $Preference]} {
        if {[catch {set value [::OrCADWheel::ReadText $Preference]}]} {return}
        if {$value == "0"} {return}
    }
    if {[catch {::OrCADWheel::Enable} err]} {::OrCADWheel::Fail $err 0}
}

# Called by the merged entry only after every module has been defined.
# Only in Capture. No Windows startup task, no design modifications.
proc ::OrCADWheel::Initialize {} {
    if {[llength [info commands IsSchematicViewActive]] && ![info exists ::OrCADWheel::Initialized]} {
        set ::OrCADWheel::Initialized 1
        after idle ::OrCADWheel::AutoStart
    }
}
# END MODULE: 04 MOUSE NAVIGATION CONTROLLER

# ============================================================================
# BEGIN MODULE: 05 READ-ONLY PART CLICK PREVIEW / CONFIGURABLE FIELDS
# Development source: src/OrCADPartPreview.tcl
# ============================================================================
# Read-only part preview, Tcl 8.4. No polling, EXE, design writes or global
# pointer cleanup. Triggered by Capture's native OnLButtonUp completion event.
namespace eval ::PartPreview {
    foreach {name value} {Enabled 1 Initialized 0 Registered 0 Pending {} Busy 0 LastSignature {} LastError {}} {
        if {![info exists $name]} {variable $name $value}
    }
    unset name value
    variable Preference [::OrCADQuickTools::PreferencePath part-preview.enabled]
}

# Extension point: label, effective-property aliases (in priority order),
# optional native string getter. Add organization-specific keys only locally.
proc ::PartPreview::Fields {} {
    return [list \
        [list "\u4F4D\u53F7" {Reference {Part Reference}} GetReference] \
        [list Value {Value} GetPartValue] \
        [list "\u5C01\u88C5" {{PCB Footprint} {PCB FOOTPRINT} Footprint} {}] \
        [list "\u63CF\u8FF0" {Description DESCRIPTION} {}] \
        [list "\u7269\u6599\u7F16\u7801" {{Part Number} Part_Number} {}] \
        [list "\u5382\u5BB6" {Manufacturer ManuFacturer MANUFACTURER MFR} {}] \
        [list "\u5382\u5BB6\u578B\u53F7" [list {Manufacturer P/N} {ManuFacturer P/N} MPN \
            {Manufacturer Part Number} MANUFACTURER_PART_NUMBER {MANUFACTURER P/N} \
            {Mfr Part Number} Manufacturer_P/N "\u5382\u5BB6\u578B\u53F7" "\u5382\u5546\u578B\u53F7" \
            "\u5236\u9020\u5546\u6599\u53F7" "\u5382\u5BB6\u6599\u53F7"] {}]]
}

proc ::PartPreview::FreeString {pointer} {
    if {$pointer ne "" && [llength [info commands DboTclHelper_sDeleteCString]]} {
        catch {DboTclHelper_sDeleteCString $pointer}
    }
}

proc ::PartPreview::ReadString {object property {getter {}}} {
    set name ""; set value ""; set status ""; set text ""
    set code [catch {
        set value [DboTclHelper_sMakeCString]
        if {$getter eq ""} {
            set name [DboTclHelper_sMakeCString $property]
            set status [$object GetEffectivePropStringValue $name $value]
        } else {
            set status [$object $getter $value]
        }
        # Some string getters return void; effective-property reads return a
        # DboState. Failed states must not expose a partially filled buffer.
        set okay 1
        if {$status ne "" && $status ne "NULL"} {
            if {![catch {$status OK} result]} {set okay $result}
        }
        if {$okay} {set text [DboTclHelper_sGetConstCharPtr $value]}
    } message]
    FreeString $name
    FreeString $value
    if {$status ne "" && $status ne "NULL"} {catch {$status -delete}}
    if {$code} {return ""}
    return [string trim $text]
}

proc ::PartPreview::Clean {text} {
    set text [string map [list "\r" " " "\n" " " "\t" " "] $text]
    regsub -all {[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]} $text {} text
    if {[string length $text] > 1000} {set text "[string range $text 0 999]..."}
    return $text
}

proc ::PartPreview::Identity {} {
    if {![IsSchematicViewActive]} {return {}}
    set objects [GetSelectedObjects]
    if {[llength $objects] != 1} {return {}}
    set object [lindex $objects 0]
    set placed 13
    if {[info exists ::DboBaseObject_PLACED_INSTANCE]} {set placed $::DboBaseObject_PLACED_INSTANCE}
    if {[DboBaseObject_GetObjectType $object] != $placed} {return {}}
    set page [GetActivePage]
    if {$page eq "" || $page eq "NULL"} {return {}}
    set state [DboState]
    set code [catch {
        set id [$object GetId $state]
        if {![$state OK]} {error "\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5668\u4EF6\u7684 ID\u3002"}
    } message]
    catch {$state -delete}
    if {$code} {error $message}
    return [list $page $object $id]
}

proc ::PartPreview::Emit {message} {
    ::OrCADQuickTools::Log $message
}

proc ::PartPreview::Display {} {
    variable LastSignature
    set identity [Identity]
    if {![llength $identity]} {set LastSignature ""; return}
    set object [lindex $identity 1]
    set lines {}
    foreach field [Fields] {
        foreach {label aliases getter} $field break
        set value ""
        foreach alias $aliases {
            set value [ReadString $object $alias]
            if {$value ne ""} {break}
        }
        if {$value eq "" && $getter ne ""} {set value [ReadString $object {} $getter]}
        if {$value ne ""} {lappend lines "$label\uFF1A[Clean $value]"}
    }
    if {![llength $lines]} {return}
    # Re-read selection rather than retaining a database pointer across idle
    # callbacks. Refuse output if a nested editor operation changed the target.
    if {[Identity] ne $identity} {return}
    set signature [list $identity $lines]
    if {$signature eq $LastSignature} {return}
    set message "----- \u5668\u4EF6\u53C2\u6570 -----\n[join $lines \n]\n--------------------"
    Emit $message
    set LastSignature $signature
}

proc ::PartPreview::Flush {} {
    variable Pending; variable Busy; variable Enabled; variable LastError
    set Pending ""
    if {!$Enabled || $Busy} {return}
    set Busy 1
    set code [catch {Display} message]
    set Busy 0
    if {$code} {
        if {$message ne $LastError} {catch {puts "\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u5931\u8D25\u3002$message"}; set LastError $message}
    } else {set LastError ""}
}

proc ::PartPreview::NeedsCallback {command args} {
    variable Enabled; variable Busy
    return [expr {$Enabled && !$Busy && $command eq "OnLButtonUp"}]
}

proc ::PartPreview::OnCommand {command args} {
    variable Pending
    if {![NeedsCallback $command]} {return}
    # Do not read DB objects inside Capture's mouse handler. Collapse a burst
    # of callbacks into one current-selection read after the command completes.
    if {$Pending ne ""} {after cancel $Pending}
    set Pending [after idle ::PartPreview::Flush]
}

proc ::PartPreview::Toggle {} {
    variable Enabled; variable Preference; variable Pending; variable LastSignature
    set Enabled [expr {!$Enabled}]
    if {$Pending ne ""} {after cancel $Pending; set Pending ""}
    set LastSignature ""
    if {$Preference eq ""} {
        puts "\u627E\u4E0D\u5230\u53EF\u5199\u76EE\u5F55\uFF0C\u65E0\u6CD5\u4FDD\u5B58\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u8BBE\u7F6E\u3002"
        return
    }
    set f ""; set staging "$Preference.[pid]-[clock clicks].tmp"
    if {[catch {
        file mkdir [file dirname $Preference]
        set f [open $staging {WRONLY CREAT EXCL}]
        puts -nonewline $f $Enabled
        close $f; set f ""
        file rename -force $staging $Preference
    } message]} {
        if {$f ne ""} {catch {close $f}}
        catch {file delete $staging}
        puts "\u65E0\u6CD5\u4FDD\u5B58\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u8BBE\u7F6E\u3002$message"
    }
    if {$Enabled} {puts "\u5668\u4EF6\u53C2\u6570\u9884\u89C8\uFF1A\u5DF2\u5F00\u542F"} \
    else {puts "\u5668\u4EF6\u53C2\u6570\u9884\u89C8\uFF1A\u5DF2\u5173\u95ED"}
}

proc ::PartPreview::Initialize {} {
    variable Registered; variable Initialized; variable Preference; variable Enabled
    if {![llength [info commands RegisterAction]]} {return}
    if {!$Initialized} {
        set Initialized 1
        set f ""
        catch {
            if {[file exists $Preference]} {
                set f [open $Preference r]; set saved [string trim [read $f 16]]
                close $f; set f ""
                if {$saved eq "0" || $saved eq "1"} {set Enabled $saved}
            }
        }
        if {$f ne ""} {catch {close $f}}
    }
    if {!$Registered} {
        RegisterAction "_cdnOrSchViewCmdComplete" "::PartPreview::NeedsCallback" "" "::PartPreview::OnCommand" ""
        set Registered 1
    }
}
# END MODULE: 05 READ-ONLY PART CLICK PREVIEW / CONFIGURABLE FIELDS

# ============================================================================
# BEGIN MODULE: 06 ALL-DESIGN PIN-NET EXPORT
# Development source: src/OrCADDesignPinNetExport.tcl
# ============================================================================
# Tcl 8.4: read every schematic page of the current DSN. No selection changes,
# annotation, netlist regeneration, Excel automation or external processes.
namespace eval ::DesignPinNetExport {
    if {![info exists Busy]} {variable Busy 0}
    variable Title "\u5BFC\u51FA\u5168\u8BBE\u8BA1\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868"
}

proc ::DesignPinNetExport::Null {object} {expr {$object eq "" || $object eq "NULL"}}
proc ::DesignPinNetExport::Design {} {
    # Prefer the visible page's owner over a stale Project Manager selection.
    if {![catch {IsSchematicViewActive} active] && $active} {
        set page [GetActivePage]
        if {![Null $page]} {
            set lib [$page GetContainingLib]
            if {[llength [info commands DboLibToDboDesign]]} {return [DboLibToDboDesign $lib]}
            return $lib
        }
    }
    set design [GetActivePMDesign]
    if {[Null $design]} {error "\u8BF7\u5148\u9009\u62E9\u8BBE\u8BA1\u6587\u4EF6\uFF08.dsn\uFF09\u6216\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"}
    return $design
}
proc ::DesignPinNetExport::Enabler {args} {
    variable Busy
    return [expr {!$Busy && ![catch {Design} design] && ![Null $design]}]
}
proc ::DesignPinNetExport::NetName {pin} {
    set failures {}
    foreach method {GetNet GetWire} {
        set state [DboState]
        set code [catch {
            set object [$pin $method $state]
            if {[Null $object]} {
                # Capture's orSMIDB_DLL.xml: 1021 = Object Not Found;
                # 1043 = not connected to any Net. Either can accompany a
                # NULL lookup for an unconnected pin. Still check GetWire:
                # absence in GetNet alone does NOT prove disconnection.
                # Accept these codes only for NULL network/wire lookups,
                # never for a returned object, iterator or property read.
                if {![$state Succeeded] && [$state Code]!=1021 && [$state Code]!=1043} {::QuickToolsDbo::Check $state $method}
                set name ""
            } else {
                ::QuickToolsDbo::Check $state $method
                set name [::QuickToolsDbo::String $object GetNetName]
                if {$name eq ""} {error "$method \u8FD4\u56DE\u7684\u8FDE\u63A5\u6CA1\u6709\u7F51\u7EDC\u540D\u3002"}
            }
        } message]
        catch {$state -delete}
        if {$code} {lappend failures $message} elseif {$name ne ""} {return $name}
    }
    if {[llength $failures]} {error "\u65E0\u6CD5\u786E\u5B9A\u5F15\u811A\u7F51\u7EDC\u3002\n[join $failures \n]"}
    return ""
}
proc ::DesignPinNetExport::PartRows {page pageName part reference} {
    set rows {}
    if {[catch {
        set value [::QuickToolsDbo::String $part GetPartValue]
        set pins [::QuickToolsDbo::Objects $part NewPinsIter NextPin delete_DboPartInstPinsIter]
        foreach pin $pins {
            set number [::QuickToolsDbo::String $pin GetPinNumber]
            if {$number eq ""} {error "\u65E0\u6CD5\u8BFB\u53D6\u5F15\u811A\u53F7\u3002"}
            set name [::QuickToolsDbo::String $pin GetPinName]
            if {[catch {NetName $pin} net]} {error "\u5F15\u811A $number\uFF1A$net"}
            set connection Connected
            if {$net eq ""} {set connection Unconnected}
            lappend rows [list $pageName $reference $value $number $name $net $connection [list $page $part]]
        }
    } message]} {error "$pageName / $reference\uFF1A$message"}
    return $rows
}

proc ::DesignPinNetExport::Collect {design statsName} {
    upvar 1 $statsName stats
    array set stats {pages 0 parts 0 pins 0 noPins 0 skipped 0}
    if {[catch {$design DesignHasReusedSchematics} reused]} {
        error "\u65E0\u6CD5\u68C0\u67E5\u8BBE\u8BA1\u4E2D\u662F\u5426\u5B58\u5728\u5C42\u6B21\u590D\u7528\u3002\u4E3A\u907F\u514D\u9057\u6F0F\u5668\u4EF6\uFF0C\u5DF2\u505C\u6B62\u5BFC\u51FA\u3002\n$reused"
    }
    if {$reused} {
        error "\u8BBE\u8BA1\u4E2D\u5B58\u5728\u590D\u7528\u7684\u5C42\u6B21\u539F\u7406\u56FE\u3002\u5F53\u524D\u4E0D\u652F\u6301\u6309\u5C42\u6B21\u5B9E\u4F8B\u5C55\u5E73\u5BFC\u51FA\uFF0C\u4E3A\u907F\u514D\u9057\u6F0F\u4F4D\u53F7\u6216\u7F51\u7EDC\uFF0C\u672A\u751F\u6210\u5DE5\u4F5C\u7C3F\u3002"
    }
    set pages {}
    array set schematicNames {}
    foreach record [::QuickToolsDbo::SchematicPages $design] {
        foreach {schematic page} $record break
        if {![info exists schematicNames($schematic)]} {
            set schematicNames($schematic) [::QuickToolsDbo::String $schematic GetName]
        }
        set pageName [::QuickToolsDbo::String $page GetName]
        lappend pages [list "$schematicNames($schematic) / $pageName" $page]
    }
    set rows {}; array set seenPages {}
    foreach pageRecord [lsort -dictionary -index 0 $pages] {
        foreach {pageName page} $pageRecord break
        if {[info exists seenPages($page)]} {continue}
        set seenPages($page) 1; incr stats(pages)
        set parts {}
        foreach part [::QuickToolsDbo::Objects $page NewPartInstsIter NextPartInst delete_DboPagePartInstsIter] {
            set placed 13
            if {[info exists ::DboBaseObject_PLACED_INSTANCE]} {set placed $::DboBaseObject_PLACED_INSTANCE}
            if {[DboBaseObject_GetObjectType $part]!=$placed} {incr stats(skipped); continue}
            # Effective Reference first, matching current quick-tool behavior.
            set reference [::PageReferenceFix::GetReference $part]
            if {$reference eq ""} {error "$pageName \u4E2D\u6709\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\uFF0C\u5DF2\u505C\u6B62\u5BFC\u51FA\u3002"}
            lappend parts [list $reference $part]
        }
        foreach partRecord [lsort -dictionary -index 0 $parts] {
            foreach {reference part} $partRecord break
            incr stats(parts)
            set unitRows [PartRows $page $pageName $part $reference]
            if {![llength $unitRows]} {incr stats(noPins)}
            incr stats(pins) [llength $unitRows]
            foreach row $unitRows {lappend rows $row}
        }
        puts "\u5168\u8BBE\u8BA1\u5F15\u811A-\u7F51\u7EDC\u8868\uFF1A\u5DF2\u8BFB\u53D6 $stats(pages) \u9875\u3001$stats(parts) \u4E2A\u5668\u4EF6\u5355\u5143\u3001$stats(pins) \u4E2A\u5F15\u811A\u3002"
    }
    return $rows
}
proc ::DesignPinNetExport::ChooseFile {design} {
    variable Title
    set directory [pwd]; set base Design
    if {![catch {::QuickToolsDbo::String $design GetName} name] && $name ne ""} {
        if {[file isdirectory [file dirname $name]]} {set directory [file dirname $name]}
        set base [file rootname [file tail $name]]
    }
    set initial "${base}_All_Part_Pin_Net_[clock format [clock seconds] -format %Y%m%d_%H%M%S].xlsx"
    package require Tk
    return [tk_getSaveFile -title $Title -initialdir $directory -initialfile $initial \
        -defaultextension .xlsx -filetypes [list [list "Excel \u5DE5\u4F5C\u7C3F" .xlsx] [list "\u6240\u6709\u6587\u4EF6" *]]]
}
proc ::DesignPinNetExport::Run {args} {
    variable Busy
    variable Title
    if {$Busy} {return}
    set Busy 1; set output ""
    set code [catch {
        set design [Design]
        if {[Null $design]} {error "\u8BF7\u5148\u9009\u62E9\u8BBE\u8BA1\u6587\u4EF6\uFF08.dsn\uFF09\u6216\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"}
        set output [ChooseFile $design]
        if {$output ne ""} {
            if {![string equal -nocase [file extension $output] .xlsx]} {append output .xlsx}
            puts "\u5168\u8BBE\u8BA1\u5F15\u811A-\u7F51\u7EDC\u8868\uFF1A\u6B63\u5728\u8BFB\u53D6\u5F53\u524D\u8BBE\u8BA1\u7684\u5168\u90E8\u539F\u7406\u56FE\u9875\uFF0C\u4E0D\u4F1A\u4FEE\u6539\u8BBE\u8BA1\u3002"
            set rows [Collect $design stats]
            if {![llength $rows]} {error "\u5F53\u524D\u8BBE\u8BA1\u4E2D\u672A\u627E\u5230\u5668\u4EF6\u5F15\u811A\uFF0C\u672A\u751F\u6210\u5DE5\u4F5C\u7C3F\u3002"}
            ::OrCADQuickTools::PinNetXlsx::WriteWorkbook $output $rows "All Design Parts Pin-Net Table"
        }
    } message]
    set Busy 0
    if {$code} {
        puts "\u5168\u8BBE\u8BA1\u5F15\u811A-\u7F51\u7EDC\u8868\u5BFC\u51FA\u5931\u8D25\uFF1A$message"
        catch {tk_messageBox -type ok -icon error -title $Title -message "\u5BFC\u51FA\u5931\u8D25\u3002\n\n$message"}
    } elseif {$output eq ""} {
        puts "\u5DF2\u53D6\u6D88\u5BFC\u51FA\u5168\u8BBE\u8BA1\u5F15\u811A-\u7F51\u7EDC\u8868\u3002"
    } else {
        puts "\u5168\u8BBE\u8BA1\u5F15\u811A-\u7F51\u7EDC\u8868\u5BFC\u51FA\u5B8C\u6210\uFF1A\u5171 $stats(pages) \u9875\u3001$stats(parts) \u4E2A\u5668\u4EF6\u5355\u5143\u3001$stats(pins) \u4E2A\u5F15\u811A\u3002\u65E0\u5F15\u811A\u5355\u5143 $stats(noPins) \u4E2A\uFF0C\u8DF3\u8FC7\u5176\u4ED6\u5BF9\u8C61 $stats(skipped) \u4E2A\u3002\u6587\u4EF6\uFF1A$output"
        catch {tk_messageBox -type ok -icon info -title $Title \
            -message "\u5BFC\u51FA\u5B8C\u6210\u3002\n\n\u9875\u6570\uFF1A$stats(pages)\n\u5668\u4EF6\u5355\u5143\uFF1A$stats(parts)\n\u5F15\u811A\u6570\uFF1A$stats(pins)\n\u65E0\u5F15\u811A\u7684\u5355\u5143\uFF08\u672A\u5199\u5165\u8868\u683C\uFF09\uFF1A$stats(noPins)\n\u8DF3\u8FC7\u7684\u5176\u4ED6\u5BF9\u8C61\uFF1A$stats(skipped)\n\n\u6587\u4EF6\uFF1A$output"}
    }
}
# END MODULE: 06 ALL-DESIGN PIN-NET EXPORT

# ============================================================================
# BEGIN MODULE: 07 SCHEMATIC NET NAVIGATOR
# Development source: src/OrCADNetNavigator.tcl
# ============================================================================
# Tcl 8.4. Follow DboSchematicNet membership, never a design-wide name match.
namespace eval ::NetNavigator {
    variable window .orcadNetNavigator
    variable owned 0
    variable current
    variable results
    variable filter all
    variable lastGeometry ""
    variable currentArea ""
    variable index
}

proc ::NetNavigator::PageNumber {page} {
    set state [DboState]
    set failed [catch {::PageReferenceFix::GetCurrentPageNumber $page $state} number]
    catch {$state -delete}
    if {$failed || $number == 0} {return "-"}
    return $number
}

# Keep only printable fields, object IDs and identity strings between UI events.
# Row: sheet number, page name, reference/type, pin number, label, target ID, filter group.
proc ::NetNavigator::Rows {net} {
    set page [$net GetOwner]
    set pageName [::QuickToolsDbo::String $page GetName]
    set number [PageNumber $page]
    set rows {}
    foreach pin [::QuickToolsDbo::Objects $net NewPortInstsIter NextPortInst delete_DboNetPortInstsIter] {
        set part [$pin GetOwner]
        set ref [::PageReferenceFix::GetReference $part]
        if {$ref eq ""} {set ref "\u672A\u6807\u6CE8"}
        set pinNo [::QuickToolsDbo::String $pin GetPinNumber]
        set pinName [::QuickToolsDbo::String $pin GetPinName]
        lappend rows [list $number $pageName $ref $pinNo $pinName [::QuickToolsDbo::Read $part GetId] pins]
    }
    set connectors [::QuickToolsDbo::Objects $net NewOffPageConnectorsIter NextOffPageConnector delete_DboNetOffPageConnectorsIter]
    foreach connector $connectors {
        set name [::QuickToolsDbo::String $connector GetName]
        lappend rows [list $number $pageName "\u8DE8\u9875\u7B26" "-" $name [::QuickToolsDbo::Read $connector GetId] network]
    }
    if {![llength $connectors]} {
        # A local net has no off-page symbol. Offer one wire on that sheet.
        set wires [::QuickToolsDbo::Objects $net NewWiresIter NextWire delete_DboNetWiresIter]
        if {[llength $wires]} {
            set id [::QuickToolsDbo::Read [lindex $wires 0] GetId]
            lappend rows [list $number $pageName "\u5BFC\u7EBF" "-" [::QuickToolsDbo::String $net GetNetName] $id network]
        }
    }
    return $rows
}

proc ::NetNavigator::Query {wire} {
    set source [::QuickToolsDbo::Read $wire GetNet]
    if {[::QuickToolsDbo::Null $source]} {error "\u6240\u9009\u5BFC\u7EBF\u6CA1\u6709\u53EF\u8BFB\u53D6\u7684\u7F51\u7EDC\u3002"}
    set group [$source GetSchematicNet]
    if {[::QuickToolsDbo::Null $group]} {error "\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BFC\u7EBF\u7684\u539F\u7406\u56FE\u7F51\u7EDC\u3002"}
    set name [::QuickToolsDbo::String $source GetNetName]
    set page [$source GetOwner]
    set schematic [::QuickToolsDbo::String [$page GetOwner] GetName]
    set pageName [::QuickToolsDbo::String $page GetName]
    set wireId [::QuickToolsDbo::Read $wire GetId]
    set origin [list [$page GetContainingLib] $schematic $pageName $wireId $name]
    set rows {}
    foreach net [::QuickToolsDbo::Objects $group NewNetsIter NextNet delete_DboSchematicNetNetsIter] {
        foreach row [Rows $net] {lappend rows $row}
    }
    if {![llength $rows]} {error "\u5F53\u524D\u539F\u7406\u56FE\u4E2D\u672A\u627E\u5230\u53EF\u5B9A\u4F4D\u7684\u8FDE\u63A5\u70B9\u3002"}
    # Stable dictionary sort: page number, page name, R2 before R10, pin 2 before 10.
    foreach field {3 2 1 0} {set rows [lsort -dictionary -index $field $rows]}
    return [list $origin $rows]
}

proc ::NetNavigator::Resolve {origin row} {
    foreach {lib schematic sourceName wireId name} $origin break
    set active [GetActivePage]
    if {[::QuickToolsDbo::Null $active] || [$active GetContainingLib] ne $lib} {
        error "\u8BF7\u8FD4\u56DE\u539F\u8BBE\u8BA1\uFF0C\u6216\u91CD\u65B0\u9009\u62E9\u5BFC\u7EBF\u6253\u5F00\u7F51\u7EDC\u5BFC\u822A\u3002"
    }
    # Tk can have focus while Project Manager points to another open design.
    set design [$active GetContainingLib]
    if {[llength [info commands DboLibToDboDesign]]} {set design [DboLibToDboDesign $design]}
    set source ""
    foreach pair [::QuickToolsDbo::SchematicPages $design] {
        foreach {sch page} $pair break
        if {[::QuickToolsDbo::String $page GetName] eq $sourceName &&
            [::QuickToolsDbo::String $sch GetName] eq $schematic} {
            set source $page
            break
        }
    }
    if {$source eq ""} {error "\u539F\u9875\u9762\u5DF2\u66F4\u6539\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u5BFC\u7EBF\u3002"}
    set state [DboState]
    set failed [catch {
        set wire [$source GetWire $wireId $state]
        ::QuickToolsDbo::Check $state GetWire
    } reason]
    catch {$state -delete}
    if {$failed || [::QuickToolsDbo::Null $wire]} {error "\u539F\u5BFC\u7EBF\u5DF2\u66F4\u6539\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u5BFC\u7EBF\u3002"}
    foreach {latest rows} [Query $wire] break
    if {$latest ne $origin || [lsearch -exact $rows $row] < 0} {
        error "\u8FDE\u63A5\u4FE1\u606F\u5DF2\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u5BFC\u7EBF\u5237\u65B0\u3002"
    }
}

proc ::NetNavigator::Navigate {origin row} {
    Resolve $origin $row
    set schematic [lindex $origin 1]
    set pageName [lindex $row 1]
    set id [lindex $row 5]
    set active [GetActivePage]
    if {[::QuickToolsDbo::String $active GetName] ne $pageName ||
        [::QuickToolsDbo::String [$active GetOwner] GetName] ne $schematic} {
        OPage $schematic $pageName
    }
    set active [GetActivePage]
    if {[::QuickToolsDbo::Null $active] || [$active GetContainingLib] ne [lindex $origin 0] ||
        [::QuickToolsDbo::String $active GetName] ne $pageName ||
        [::QuickToolsDbo::String [$active GetOwner] GetName] ne $schematic} {
        error "\u672A\u80FD\u6FC0\u6D3B\u76EE\u6807\u9875\u9762 $pageName\u3002"
    }
    UnSelectAll
    SelectObjectById $id
    foreach selected [GetSelectedObjects] {
        if {[::QuickToolsDbo::Read $selected GetId] eq $id} {
            if {[catch {ZoomSelection}]} {return "\u5DF2\u9009\u4E2D\u76EE\u6807\uFF0C\u81EA\u52A8\u7F29\u653E\u4E0D\u53EF\u7528\u3002"}
            return "\u5DF2\u5B9A\u4F4D\u5230 $pageName  [lindex $row 2]"
        }
    }
    error "\u5DF2\u6253\u5F00 $pageName\uFF0C\u672A\u80FD\u9009\u4E2D\u76EE\u6807\uFF0C\u8BF7\u91CD\u65B0\u67E5\u8BE2\u3002"
}

proc ::NetNavigator::Select {number} {
    variable current
    variable index
    variable window
    set count [llength [lindex $current 1]]
    if {$number < 0 || $number >= $count} {return}
    set index $number
    set line [expr {$index+1}]
    set table $window.rows
    $table tag remove chosen 1.0 end
    $table tag add chosen $line.0 "$line.end + 1 chars"
    $table see $line.0
    focus $table
}

proc ::NetNavigator::Click {x y} {
    variable window
    variable index
    if {$index < 0} {return 0}
    set table $window.rows
    $table tag remove sel 1.0 end
    set location [$table index @$x,$y]
    set bounds [$table dlineinfo $location]
    if {![llength $bounds] || $y >= [lindex $bounds 1]+[lindex $bounds 3]} {return 0}
    # The second press of a double-click hits the already highlighted row.
    set number [expr {int([lindex [split $location .] 0])-1}]
    if {$number != $index} {Select $number}
    return 1
}

# Follow Capture's capForms window ownership convention. A hidden Tk root
# cannot keep a modeless navigator above the schematic's native MDI frame.
proc ::NetNavigator::AdoptionEnabled {} {
    if {[info exists ::env(ORCAD_CAPTCL_ADOPT_CHILD)] &&
        [lsearch -exact {false 0} [string tolower $::env(ORCAD_CAPTCL_ADOPT_CHILD)]] >= 0} {return 0}
    return 1
}

proc ::NetNavigator::OwnerResult {channel w id} {
    variable owned
    catch {read $channel}
    if {![eof $channel]} {return}
    fileevent $channel readable {}
    fconfigure $channel -blocking 1
    set failed [catch {close $channel} message]
    if {![winfo exists $w] || [winfo id $w] ne $id} {return}
    set owned [expr {!$failed}]
    if {$failed} {puts "\u7F51\u7EDC\u5BFC\u822A\u672A\u80FD\u786E\u8BA4\u7A97\u53E3\u5DF2\u5173\u8054\u5230 Capture\u3002$message"}
}

proc ::NetNavigator::Attach {w} {
    variable owned
    set owned 0
    if {![AdoptionEnabled]} {return}
    if {[llength [info commands ::SetAppWindowAsParent]] && [llength [info commands ::GetParent]]} {
        if {[catch {
            set frame [::GetParent [winfo id $w]]
            if {$frame == 0} {error "\u627E\u4E0D\u5230\u5BFC\u822A\u7A97\u53E3\u7684\u5916\u6846\u3002"}
            ::SetAppWindowAsParent $frame
            set owner [::GetParent $frame]
            set owned [expr {$owner ne "" && $owner != 0}]
        } message]} {puts "\u7F51\u7EDC\u5BFC\u822A\u65E0\u6CD5\u901A\u8FC7 Capture \u5173\u8054\u7A97\u53E3\uFF0C\u5C06\u5C1D\u8BD5\u4F7F\u7528\u8F85\u52A9\u7A0B\u5E8F\u3002$message"}
    }
    if {$owned} {return}
    # Let the UI pump messages while Windows establishes the owner relationship.
    set helper [file join $::OrCADWheel::Directory OrCADWheelZoom.exe]
    set id [winfo id $w]
    if {[catch {
        set channel [open [linsert [list $helper --own-navigator [pid] [expr {wide($id)}]] 0 |] r]
        fconfigure $channel -blocking 0
        fileevent $channel readable [list ::NetNavigator::OwnerResult $channel $w $id]
    } message]} {
        puts "\u7F51\u7EDC\u5BFC\u822A\u65E0\u6CD5\u5C06\u7A97\u53E3\u5173\u8054\u5230 Capture\u3002$message"
    }
}

proc ::NetNavigator::RaiseAfterJump {w id} {
    if {[winfo exists $w] && [winfo id $w] eq $id && [wm state $w] eq "normal"} {
        raise $w
    }
}

proc ::NetNavigator::Jump {} {
    variable owned
    variable current
    variable index
    variable window
    if {$index < 0} {return}
    set id [winfo id $window]
    foreach {origin rows} $current break
    set failed [catch {Navigate $origin [lindex $rows $index]} result]
    if {$failed} {
        set result "\u5B9A\u4F4D\u5931\u8D25\u3002$result"
        puts "\u7F51\u7EDC\u5BFC\u822A\uFF1A$result"
    }
    if {[winfo exists $window] && [winfo id $window] eq $id} {
        $window.status configure -text $result -fg [expr {$failed ? "#a22b20" : "#225b44"}]
        # An owned window already stays above Capture. Raising and focusing
        # it again after OPage makes the active window switch twice.
        if {!$owned} {after idle [list ::NetNavigator::RaiseAfterJump $window $id]}
    }
}

proc ::NetNavigator::Scroll {first last} {
    variable window
    if {![winfo exists $window.horizontal]} {return}
    $window.horizontal set $first $last
    $window.header xview moveto $first
    if {$first == 0 && $last == 1} {
        grid remove $window.horizontal
    } else {
        grid $window.horizontal
    }
}

proc ::NetNavigator::FilterRows {rows mode} {
    if {$mode eq "all"} {return $rows}
    set matches {}
    foreach row $rows {
        if {[lindex $row 6] eq $mode} {lappend matches $row}
    }
    return $matches
}

proc ::NetNavigator::Refresh {} {
    variable window
    variable current
    variable results
    variable filter
    variable index
    set w $window
    foreach {origin allRows} $results break
    set rows [FilterRows $allRows $filter]
    set current [list $origin $rows]
    set index -1
    foreach {lib schematic page wireId net} $origin break
    set font [$w.rows cget -font]
    set titles {\u9875\u7801 \u9875\u9762 \u4F4D\u53F7/\u7C7B\u578B \u5F15\u811A \u5F15\u811A\u540D/\u7F51\u7EDC}
    set lines {}
    # Minimum column widths in font units keep short results readable.
    set unit [font measure $font 0]
    set col 0
    foreach minimum {6 15 11 7 0} {
        set widths($col) [expr {$minimum*$unit}]
        incr col
    }
    foreach row [linsert $rows 0 $titles] {
        set fields {}
        for {set col 0} {$col < 5} {incr col} {
            set value [string map [list "\n" " " "\t" " " "\r" " "] [lindex $row $col]]
            lappend fields $value
            set pixels [font measure $font $value]
            if {$pixels > $widths($col)} {set widths($col) $pixels}
        }
        lappend lines [join $fields "\t"]
    }
    set offset 0
    set tabs {}
    for {set col 0} {$col < 5} {incr col} {
        incr offset [expr {$widths($col) + [font measure $font "    "]}]
        lappend tabs $offset
    }
    $w.net configure -text "$net    \u00B7    [llength $rows] / [llength $allRows]"
    foreach section {header rows} {
        $w.$section configure -state normal -tabs $tabs
        $w.$section delete 1.0 end
    }
    $w.header insert end "[lindex $lines 0]\t"
    if {[llength $rows]} {
        $w.rows insert end "[join [lrange $lines 1 end] "\t\n"]\t"
        set hint "\u53CC\u51FB\u6216\u6309 Enter \u5B9A\u4F4D\uFF0C\u6309 Esc \u5173\u95ED"
    } else {
        set hint "\u5F53\u524D\u7F51\u7EDC\u6CA1\u6709\u6B64\u7C7B\u8FDE\u63A5\u70B9\uFF0C\u8BF7\u5207\u6362\u5230\u201C\u5168\u90E8\u201D\u3002"
    }
    $w.status configure -text $hint -fg #526175
    foreach section {header rows} {
        $w.$section configure -state disabled
        $w.$section xview moveto 0
    }
    $w.rows yview moveto 0
    if {[llength $rows]} {Select 0} else {focus $w.rows}
}

proc ::NetNavigator::Close {} {
    variable window
    variable lastGeometry
    variable currentArea
    if {[wm state $window] eq "normal"} {
        set lastGeometry [list $currentArea [winfo width $window] [winfo height $window] \
            [winfo x $window] [winfo y $window]]
    }
    destroy $window
}

# Query the owning frame, not the pointer (which may be on another display).
# The helper returns work-area edges in Capture's own DPI coordinate space.
proc ::NetNavigator::WorkArea {w} {
    set helper [file join $::OrCADWheel::Directory OrCADWheelZoom.exe]
    if {![catch {exec $helper --navigator-area [pid]} area] &&
        [regexp {^(-?[0-9]+) (-?[0-9]+) (-?[0-9]+) (-?[0-9]+)$} $area _ l t r b] &&
        $r-$l >= 240 && $b-$t >= 180} {
        return [list $l $t $r $b]
    }
    # Keep navigation usable with an older or unavailable helper.
    return [list 0 0 [winfo screenwidth $w] [winfo screenheight $w]]
}

proc ::NetNavigator::Clamp {n lo hi} {
    # Tcl 8.4 does not provide expr min/max.
    return [expr {$n < $lo ? $lo : ($n > $hi ? $hi : $n)}]
}

proc ::NetNavigator::Layout {area saved unit line base} {
    foreach {left top right bottom} $area break
    # Reserve non-client borders and the title bar in the same logical units.
    set maxW [expr {$right-$left-4*$unit}]
    set maxH [expr {$bottom-$top-8*$unit}]
    set minW [Clamp [expr {46*$unit}] 1 $maxW]
    set minH [Clamp [expr {$base+$line}] 1 $maxH]
    set width [Clamp [expr {80*$unit}] 1 [expr {($right-$left)*46/100}]]
    set height [Clamp [expr {$base+6*$line}] 1 [expr {($bottom-$top)*44/100}]]
    set reuse [expr {[lindex $saved 0] eq $area}]
    if {$reuse} {foreach {old width height x y} $saved break}
    set width [Clamp $width $minW $maxW]
    set height [Clamp $height $minH $maxH]
    set endX [expr {$left+$maxW-$width}]
    set endY [expr {$top+$maxH-$height}]
    if {!$reuse || $x < $left || $x > $endX+2*$unit || $y < $top || $y > $endY+4*$unit} {
        set x $endX
        set y $endY
    }
    # A bare minus is a Tk right/bottom offset. "+-700" is absolute -700.
    return [list $minW $minH ${width}x${height}+${x}+${y}]
}

proc ::NetNavigator::Place {w area} {
    variable currentArea
    variable lastGeometry
    set font [$w.rows cget -font]
    set unit [font measure $font 0]
    set line [expr {[font metrics $font -linespace]+8}]
    foreach {minW minH geometry} [Layout $area $lastGeometry $unit $line [winfo reqheight $w]] break
    wm minsize $w $minW $minH
    wm geometry $w $geometry
    set currentArea $area
}

proc ::NetNavigator::Build {w} {
    set font {{Microsoft YaHei UI} 10}
    toplevel $w -bg white
    wm withdraw $w
    if {[AdoptionEnabled] && [llength [info commands ::GetParent]] &&
        [llength [info commands ::SetAppWindowAsParent]]} {wm attributes $w -toolwindow 1}
    label $w.net -font {{Microsoft YaHei UI} 11 bold} -anchor w -pady 8 -padx 12 \
        -fg #1659a3 -bg white -width 1
    grid $w.net -row 0 -columnspan 2 -sticky ew
    frame $w.filters -bg white
    grid $w.filters -row 1 -columnspan 2 -sticky w -padx 10 -pady {0 6}
    foreach {mode caption} {all \u5168\u90E8 pins \u5668\u4EF6\u5F15\u811A network \u7F51\u7EDC} {
        radiobutton $w.filters.$mode -text $caption -value $mode -variable ::NetNavigator::filter \
            -indicatoron 0 -relief flat -borderwidth 0 -font $font -padx 12 -pady 3 \
            -bg #f3f5f8 -fg #193554 -selectcolor #cee4ff -activebackground #e0efff \
            -cursor hand2 -command ::NetNavigator::Refresh
        pack $w.filters.$mode -side left -padx 2
    }
    foreach {section line color} {header 2 #edf3fb rows 3 white} {
        text $w.$section -width 1 -height 1 -wrap none -font $font -bg $color -fg #202936 \
            -padx 12 -pady 4 -spacing1 4 -spacing3 4 -borderwidth 0 -highlightthickness 0 \
            -cursor arrow -exportselection 0
        # Disabled Text widgets still select characters on B1-Motion. Keep
        # only table, window and global bindings, plus Tk's native scrolling.
        bindtags $w.$section [list $w.$section $w all]
        grid $w.$section -row $line -column 0 -sticky nsew
    }
    $w.header configure -takefocus 0
    $w.rows tag configure chosen -background #dbeaff -foreground #093c79
    scrollbar $w.vertical -command [list $w.rows yview]
    scrollbar $w.horizontal -orient horizontal -command [list $w.rows xview]
    $w.rows configure -yscrollcommand [list $w.vertical set] -xscrollcommand ::NetNavigator::Scroll
    grid $w.vertical -row 3 -column 1 -sticky ns
    grid $w.horizontal -row 4 -column 0 -sticky ew
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 3 -weight 1
    label $w.status -anchor w -font $font -padx 12 -pady 6 -bg white -width 1
    grid $w.status -row 5 -columnspan 2 -sticky ew
    foreach event {<MouseWheel> <Shift-MouseWheel>} {
        bind $w.rows $event [bind Text $event]
    }
    bind $w.rows <Prior> {%W yview scroll -1 pages; break}
    bind $w.rows <Next> {%W yview scroll 1 pages; break}
    bind $w.rows <Button-1> {::NetNavigator::Click %x %y; break}
    bind $w.rows <Double-Button-1> {if {[::NetNavigator::Click %x %y]} {::NetNavigator::Jump}; break}
    bind $w.rows <Up> {::NetNavigator::Select [expr {$::NetNavigator::index-1}]; break}
    bind $w.rows <Down> {::NetNavigator::Select [expr {$::NetNavigator::index+1}]; break}
    bind $w.rows <Return> {::NetNavigator::Jump; break}
    bind $w <Escape> ::NetNavigator::Close
    wm protocol $w WM_DELETE_WINDOW ::NetNavigator::Close
    Refresh
    update idletasks
}

proc ::NetNavigator::Display {data} {
    variable results
    variable window
    variable filter
    variable currentArea
    set results $data
    set w $window
    set newWindow [expr {![winfo exists $w]}]
    if {$newWindow} {
        set filter all
        Build $w
    } else {
        Refresh
    }
    wm title $w "\u7F51\u7EDC\u5BFC\u822A  \u00B7  [lindex $data 0 1]"
    set area [WorkArea $w]
    if {$newWindow || $area ne $currentArea} {Place $w $area}
    if {[wm state $w] ne "normal"} {wm deiconify $w}
    if {$newWindow} {Attach $w}
    raise $w
    focus $w.rows
}

proc ::NetNavigator::Run {args} {
    variable window
    if {[catch {
        set wire [::SignalsNavigation::SelectedWire]
        set design [::DesignPinNetExport::Design]
        if {[$design DesignHasReusedSchematics]} {
            error "\u8BE5\u8BBE\u8BA1\u5305\u542B\u91CD\u590D\u4F7F\u7528\u7684\u5C42\u6B21\u539F\u7406\u56FE\uFF0C\u8BF7\u4F7F\u7528\u539F\u751F Signals \u5BFC\u822A\u3002"
        }
        set data [Query $wire]
        Display $data
    } message]} {
        puts "\u7F51\u7EDC\u5BFC\u822A\u6253\u5F00\u5931\u8D25\u3002$::errorInfo"
        catch {destroy $window}
        tk_messageBox -icon warning -type ok -title "\u7F51\u7EDC\u5BFC\u822A" -message "\u65E0\u6CD5\u6253\u5F00\u7F51\u7EDC\u5BFC\u822A\u3002\n$message"
    }
}
# END MODULE: 07 SCHEMATIC NET NAVIGATOR

# ============================================================================
# 08 INITIALIZATION - keep this after ALL module definitions.
# ============================================================================
::OrCADQuickTools::Initialize
