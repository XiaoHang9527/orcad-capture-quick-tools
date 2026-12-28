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
