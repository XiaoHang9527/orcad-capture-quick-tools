# OrCAD Capture Quick Tools - 2026.12.31 / merged two-file edition / helper 0.44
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
#   08 SELECTION REFERENCE COPY
#   09 NATIVE TOOLBAR ICONS
#   10 NATIVE CAPTURE TOOLBAR
#   11 USER SHORTCUT SETTINGS
#   12 CAPTURE TOOLBAR FALLBACK
#   13 HELP AND SETTINGS
#   14 CAPTURE TOP-LEVEL MENU
#   15 UPDATE NOTICES, VERIFIED DOWNLOAD AND SIGNED UPGRADE
#   16 TOOLBAR TARGET PICKING AND CONTINUOUS MODE
#   17 VIRTUAL RESULTS TABLE
#   18 REFERENCE LOCATOR AND SIMILAR PARTS
#   19 READ-ONLY XLSX REPORTS
#   20 PHYSICAL NET CHECKS
#   21 REFERENCE MAPPING PREVIEW AND SESSION RECEIPT
#   22 WORKSPACE PREFERENCES AND DIAGNOSTICS
#   23 READ-ONLY BOM COMPARISON
#   24 DIAGNOSTIC LOGGING AND RETENTION
#   25 INITIALIZATION (runs only after all modules are defined)
#
# EXTENDING: implement a namespaced command and add one six-field record
# to ::OrCADQuickTools::Defaults in module 01. See EXTENDING.md.
# Registration, menu and help share that registry. Duplicate keys are rejected.
# Prefer editing src modules and rebuilding with build_tcl_bundle.ps1.
# If editing this published file directly, sync edits into src before rebuilding.

namespace eval ::QuickToolsHelp { variable ReleaseVersion 2026.12.31 }
namespace eval ::QuickToolsHelp { variable ToolsVersion 0.44.1 }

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
# Box-select copy (accumulate across pages): unbound by default.
# Alt+R: move selected misplaced references into the current page range.
# Box-select copy (replace mode): unbound by default.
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

# Dialog coordinates must be in the same DPI space as Capture. Query again
# when reusing an existing dialog, since the frame may have changed screens.
namespace eval ::QuickDialogs {}
proc ::QuickDialogs::Area {w} {
    if {[llength [info commands ::NetNavigator::WorkArea]]} {
        return [::NetNavigator::WorkArea $w]
    }
    return [list 0 0 [winfo screenwidth $w] [winfo screenheight $w]]
}
proc ::QuickDialogs::Center {area width height} {
    foreach {l t r b} $area break
    set dx [expr {($r-$l-$width)/2}]
    set dy [expr {($b-$t-$height)/2}]
    # A sign without the leading plus is relative to Tk's right/bottom edge.
    set x [expr {$l+($dx > 0 ? $dx : 0)}]
    set y [expr {$t+($dy > 0 ? $dy : 0)}]
    return "+$x+$y"
}
proc ::QuickDialogs::Place {w area} {
    update idletasks
    wm geometry $w [Center $area [winfo reqwidth $w] [winfo reqheight $w]]
    if {[llength [info commands ::QuickToolbar::Trace]] && [llength [info commands ::GetActivePage]]} {
        after 180 [list ::QuickDialogs::CheckScreen $w $area]
    }
}
# Record the measured result only, not monitor coordinates or dialog text.
proc ::QuickDialogs::CheckScreen {w area} {
    if {![winfo exists $w] || ![winfo ismapped $w]} {return}
    foreach {l t r b} $area break
    set x [expr {[winfo rootx $w]+[winfo width $w]/2}]
    set y [expr {[winfo rooty $w]+[winfo height $w]/2}]
    ::QuickToolbar::Trace "dialog $w on target screen=[expr {$x >= $l && $x < $r && $y >= $t && $y < $b}]"
}
# The footer stays visible when a dialog moves onto a smaller work area.
# Reuse the controls so an unsaved shortcut draft survives the move.
proc ::QuickDialogs::Fit {w body area line fixed {metrics {}}} {
    foreach {l t r b} $area break
    set v $w.view
    pack forget $v
    foreach axis {x y} {
        if {[winfo exists $w.$axis]} {pack forget $w.$axis}
    }
    set limit [expr {$r-$l-4*$line}]
    if {$limit < 120} {set limit 120}
    update idletasks
    set width [winfo reqwidth $body]
    set height [winfo reqheight $body]
    if {[llength $metrics]} {foreach {width height} $metrics break}
    set visible [expr {$limit < $width ? $limit : $width}]
    if {[winfo exists $w.note] && [winfo class $w.note] eq "Label"} {$w.note configure -wraplength [expr {$visible-$line}]}
    if {[winfo exists $w.intro]} {$w.intro configure -wraplength [expr {$visible-$line}]}
    if {[winfo exists $w.bar.link]} {$w.bar.link configure -wraplength [expr {$limit-2*$line}]}
    update idletasks
    set available [expr {$b-$t-5*$line}]
    foreach widget $fixed {incr available -[winfo reqheight $widget]}
    if {$width > $limit} {
        if {![winfo exists $w.x]} {
            scrollbar $w.x -orient horizontal -command [list $v xview]
            $v configure -xscrollcommand [list $w.x set]
        }
        pack $w.x -side bottom -fill x
        incr available -[winfo reqheight $w.x]
    }
    if {$available < $line} {set available $line}
    if {$height > $available} {
        if {![winfo exists $w.y]} {
            scrollbar $w.y -command [list $v yview]
            $v configure -yscrollcommand [list $w.y set]
        }
        pack $w.y -side right -fill y
    }
    $v configure -width $visible -height [expr {$height < $available ? $height : $available}] \
        -scrollregion [list 0 0 $width $height]
    pack $v -fill both -expand 1
    bind $w <MouseWheel> "$v yview scroll \[expr {%D > 0 ? -3 : 3}\] units"
    bind $w <Prior> [list $v yview scroll -1 pages]
    bind $w <Next> [list $v yview scroll 1 pages]
    Place $w $area
}

# Native Windows dialogs accept a Tk parent, not a screen position. Give
# them an invisible mapped owner on the correct monitor. Do not move the
# shared Tk root or replace any of Capture's global tk_* commands.
proc ::QuickDialogs::Native {command args} {
    if {![llength [info commands ::$command]] && [llength [info commands ::QuickPalette::EnsureTk]]} {
        ::QuickPalette::EnsureTk
    }
    set owner ""
    if {[llength [info commands ::toplevel]] && [lsearch -exact $args -parent] < 0} {
        if {[catch {
            set area [Area .]
            set anchor .oqtOwner[clock clicks]
            toplevel $anchor
            set owner $anchor
            wm withdraw $owner
            wm overrideredirect $owner 1
            wm attributes $owner -alpha 0.0
            wm geometry $owner "1x1[Center $area 1 1]"
            wm deiconify $owner
            update idletasks
            set args [linsert $args 0 -parent $owner]
        } problem]} {
            if {$owner ne ""} {catch {destroy $owner}; set owner ""}
            puts "\u5BF9\u8BDD\u6846\u5B9A\u4F4D\u4E0D\u53EF\u7528\uFF0C\u5C06\u7531\u7CFB\u7EDF\u5B9A\u4F4D\u3002$problem"
        }
    }
    set failed [catch {uplevel #0 [linsert $args 0 ::$command]} result]
    if {$owner ne ""} {catch {destroy $owner}}
    if {$failed} {error $result}
    return $result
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
            "\u5E2E\u52A9\u4E0E\u8BBE\u7F6E\uFF08\u67E5\u770B\u6216\u4FEE\u6539\u5FEB\u6377\u952E\uFF09" \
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
        [list "Accumulate Selected References Across Pages" "" \
            "\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF08\u8DE8\u9875\u7D2F\u52A0\u5F00\u5173\uFF09" \
            "::QuickToolsHelp::Enabler" "::ReferenceCopy::ToggleAdd" "Schematic"] \
        [list "Fix Selected Part References To Current Page" "Alt+R" \
            "\u4FEE\u6B63\u6240\u9009\u65B0\u589E\u5668\u4EF6\u4F4D\u53F7\u5230\u5F53\u524D\u9875\u53F7\u6BB5" \
            "::PageReferenceFix::Enabler" "::PageReferenceFix::Run" "Schematic"] \
        [list "Copy Selected References On Box Selection" "" \
            "\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF08\u8986\u76D6\u6A21\u5F0F\u5F00\u5173\uFF09" \
            "::QuickToolsHelp::Enabler" "::ReferenceCopy::ToggleReplace" "Schematic"] \
        [list "Navigate Schematic Net Connections" "Alt+S" \
            "\u72EC\u7ACB\u7F51\u7EDC\u5BFC\u822A\uFF08\u5F15\u811A\u548C\u8DE8\u9875\u8FDE\u63A5\u7B26\uFF09" \
            "::NetNavigator::Enabler" "::NetNavigator::Run" "Schematic"] \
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

proc ::SignalsNavigation::Log {message {safe ""}} {
    variable LogFile
    catch {::QuickLog::Write $LogFile $message $safe}
    puts "\u539F\u751F Signals \u5BFC\u822A\uFF1A$message"
}

proc ::SignalsNavigation::Shortcut {} {
    return [::QuickToolsHelp::Binding ::SignalsNavigation::Run]
}

proc ::SignalsNavigation::Notice {message} {
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u539F\u751F\u7F51\u7EDC\u5BFC\u822A Signals - [Shortcut]" -message $message}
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
    ::OrCADQuickTools::EndToolPick
    variable Pending
    variable Busy
    if {$Busy} {Log "\u6B63\u5728\u5904\u7406\u4E0A\u4E00\u6B21\u8BF7\u6C42\uFF0C\u672C\u6B21\u91CD\u590D\u64CD\u4F5C\u5DF2\u5FFD\u7565\u3002"; return}
    if {$Pending ne ""} {after cancel $Pending; set Pending ""}
    if {[catch {SelectedWire} message]} {
        Log "\u672A\u6267\u884C\u5BFC\u822A\u3002$message"
        # Usage belongs in Alt+F1, not in a modal dialog on first use.
        Log "\u8BF7\u5355\u51FB\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\uFF0C\u5C06\u9F20\u6807\u505C\u5728\u5BFC\u7EBF\u4E0A\uFF0C\u518D\u6309 [Shortcut]\u3002\u5FEB\u6377\u952E\u8BF4\u660E\u89C1 [::QuickToolsHelp::Binding ::QuickToolsHelp::Show]\u3002"
        return
    }
    if {[catch {set snapshot [Snapshot]} message]} {
        Log "\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u7F51\u7EDC\u3002$message" {ERROR signals snapshot failed}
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
        Log "\u65E0\u6CD5\u542F\u52A8 Signals \u83DC\u5355\u64CD\u4F5C\u3002$message" {ERROR signals helper unavailable}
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
        Log "\u672A\u80FD\u786E\u8BA4 Signals \u83DC\u5355\u64CD\u4F5C\u662F\u5426\u5B8C\u6210\u3002$result" {ERROR signals command unconfirmed}
        Notice "\u672A\u80FD\u786E\u8BA4 Signals \u662F\u5426\u5DF2\u6267\u884C\u3002\n[ResultHint $result]"
        return
    }
    if {![StillSelected $snapshot]} {
        Log "Signals \u83DC\u5355\u5DF2\u8FD4\u56DE\uFF0C\u4F46\u9875\u9762\u3001\u5BFC\u7EBF\u6216\u7F51\u7EDC\u5DF2\u6539\u53D8\uFF0C\u672A\u6838\u5B9E\u9762\u677F\u663E\u793A\u7ED3\u679C\u3002" {WARN signals selection changed}
    } else {
        Log "Signals \u83DC\u5355\u5DF2\u8FD4\u56DE\uFF0C\u76EE\u6807\u7F51\u7EDC=[lindex $snapshot 2]\uFF0C\u5BFC\u7EBF ID=[lindex $snapshot 1]\u3002\u672A\u6838\u5B9E\u9762\u677F\u663E\u793A\u7ED3\u679C\u3002"
    }
    Log "\u6536\u5230\u54CD\u5E94\uFF0C\u8017\u65F6 [expr {[clock clicks -milliseconds]-$RequestStarted}] \u6BEB\u79D2\u3002"
    if {$result eq "signals-invoked-menu-open"} {
        Log "\u5DF2\u8C03\u7528\u4E00\u6B21 Signals\uFF0C\u53F3\u952E\u83DC\u5355\u4ECD\u7136\u53EF\u89C1\uFF0C\u672A\u91CD\u590D\u6267\u884C\u3002" {WARN signals popup still visible}
        Notice "Signals \u5DF2\u8C03\u7528\uFF0C\u4F46\u53F3\u952E\u83DC\u5355\u672A\u81EA\u52A8\u6536\u8D77\u3002\n\u8BF7\u6309 Esc \u5173\u95ED\u83DC\u5355\uFF0C\u65E0\u9700\u91CD\u590D\u6267\u884C [Shortcut]\u3002\n\u82E5\u9700\u6392\u67E5\uFF0C\u53EF\u5728\u201C\u529F\u80FD\u8BBE\u7F6E\u201D\u5F00\u542F\u8C03\u8BD5\u65E5\u5FD7\u540E\u91CD\u8BD5\u3002"
    }
}

proc ::OrCADQuickTools::ToggleOffPage {} {
    ::OrCADQuickTools::EndToolPick
    if {[catch {
        ::OffPageDirection::Run
    } message]} {
        ::OrCADQuickTools::FailedPick
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411 - [::QuickToolsHelp::Binding ::OrCADQuickTools::ToggleOffPage]" -message "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411\u5931\u8D25\u3002\n$message"
    }
}

proc ::OrCADQuickTools::ToggleWheelZoom {} {
    if {[catch {
        ::OrCADWheel::Toggle
    } message]} {
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u9F20\u6807\u5BFC\u822A" -message "\u65E0\u6CD5\u5207\u6362\u9F20\u6807\u5BFC\u822A\u3002\n$message"
    }
}

proc ::OrCADQuickTools::IsPlacedPart {pObject} {
    if {[catch {set lObjectType [DboBaseObject_GetObjectType $pObject]}]} {
        return 0
    }
    if {[info exists ::DboBaseObject_PLACED_INSTANCE]} {
        return [expr {$lObjectType == $::DboBaseObject_PLACED_INSTANCE}]
    }
    # Older 16.6 installations may not expose the enum.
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

# Database save registration is separate from writing a DSN. Only register
# pages touched by this edit. Capture owns the eventual Save or Discard.
namespace eval ::OqtSave {}

proc ::OqtSave::CheckStatus {state stage} {
    set failed [catch {::QuickToolsDbo::Check $state $stage} detail]
    catch {$state -delete}
    if {$failed} {error $detail}
}

proc ::OqtSave::Stage {pages} {
    array set seen {}
    array set owners {}
    set targets {}
    foreach page $pages {
        if {[info exists seen($page)]} {continue}
        if {[::QuickToolsDbo::Null $page]} {error "\u65E0\u6CD5\u8BC6\u522B\u5F85\u4FDD\u5B58\u7684\u9875\u9762\u3002"}
        set schematic [$page GetOwner]
        set design [$page GetContainingLib]
        if {![::QuickToolsDbo::Null $design] && [llength [info commands ::DboLibToDboDesign]]} {
            set design [DboLibToDboDesign $design]
        }
        if {[::QuickToolsDbo::Null $schematic] || [::QuickToolsDbo::Null $design]} {
            error "\u65E0\u6CD5\u8BC6\u522B\u9875\u9762\u6240\u5C5E\u7684\u539F\u7406\u56FE\u548C\u8BBE\u8BA1\u3002"
        }
        set seen($page) $schematic
        set owners($schematic) $design
        lappend targets $page
    }
    foreach page $targets {
        CheckStatus [$page MarkModified] "\u6807\u8BB0\u9875\u9762\u5DF2\u4FEE\u6539"
        CheckStatus [$seen($page) SavePage $page] "\u767B\u8BB0\u5F85\u4FDD\u5B58\u9875\u9762"
    }
    foreach schematic [array names owners] {
        set design $owners($schematic)
        CheckStatus [$design SaveSchematic $schematic] "\u767B\u8BB0\u5F85\u4FDD\u5B58\u539F\u7406\u56FE"
        if {![::QuickToolsDbo::Read $design IsModified]} {error "\u8BBE\u8BA1\u672A\u6807\u8BB0\u4E3A\u5F85\u4FDD\u5B58\u3002"}
    }
    foreach page $targets {
        if {![::QuickToolsDbo::Read $page IsModified]} {error "\u9875\u9762\u672A\u6807\u8BB0\u4E3A\u5F85\u4FDD\u5B58\u3002"}
    }
    # Keep the drawing active. Never visit the project manager or reopen a
    # sheet to force an asterisk: it changes the view and races the next edit.
    # The tab refresh is optional (absent in 16.6), not part of persistence.
    if {[llength $targets] && [llength [info commands ::capRefreshTabs]]} {
        catch {::capRefreshTabs}
    }
    return [llength $targets]
}

proc ::OqtSave::Hint {count} {
    return "\u5DF2\u4FEE\u6539 $count \u9875\u3002\u8BF7\u5728\u9879\u76EE\u7BA1\u7406\u5668\u4E2D\u9009\u4E2D .DSN\uFF0C\u6309 Ctrl+S \u4FDD\u5B58\u6574\u4E2A\u8BBE\u8BA1\u3002"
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

# Never create a user property over an existing Value override.
proc ::NCValuePrefix::Value {part} {
    set value [::QuickToolsDbo::String $part GetPartValue]
    if {[::QuickToolsDbo::String $part GetEffectivePropStringValue Value] ne $value} {
        error "\u5668\u4EF6\u7684\u5B9E\u9645 Value \u4E0E\u5B9E\u4F8B\u503C\u4E0D\u4E00\u81F4\uFF0C\u8BF7\u68C0\u67E5\u5C5E\u6027\u8986\u76D6\u3002"
    }
    return $value
}

proc ::NCValuePrefix::CheckTarget {part page} {
    if {[::QuickToolsDbo::Null $page] || [$part GetOwner] ne $page || [GetActivePage] ne $page} {
        error "\u6240\u9009\u5668\u4EF6\u4E0D\u5C5E\u4E8E\u5F53\u524D\u9875\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u3002"
    }
    set name [DboTclHelper_sMakeCString Value]
    set failed [catch {expr {[$part IsObjLocked] || [$part IsPropertyLockedForEditing $name]}} locked]
    ::QuickToolsDbo::FreeStrings [list $name]
    if {$failed} {error $locked}
    if {$locked} {error "\u5668\u4EF6\u6216 Value \u5C5E\u6027\u5DF2\u9501\u5B9A\u3002"}
}

proc ::NCValuePrefix::Stage {page changes} {
    ::OqtSave::Stage [list $page]
    foreach change $changes {
        foreach {part old expected} $change break
        if {[Value $part] ne $expected} {error "\u767B\u8BB0\u5F85\u4FDD\u5B58\u540E\uFF0C\u5668\u4EF6 Value \u56DE\u8BFB\u4E0D\u4E00\u81F4\u3002"}
    }
}

proc ::NCValuePrefix::Restore {changes} {
    set failures 0
    foreach change $changes {
        foreach {part old} $change break
        if {[catch {
            if {[::QuickToolsDbo::String $part GetPartValue] ne $old} {
                ::QuickToolsDbo::WriteStrings $part SetPartValue 0 $old
            }
            if {[Value $part] ne $old} {error "\u6062\u590D\u540E Value \u56DE\u8BFB\u4E0D\u4E00\u81F4\u3002"}
        } detail]} {
            incr failures
            puts "\u6062\u590D\u539F\u5668\u4EF6\u503C\u5931\u8D25\u3002$detail"
        }
    }
    return $failures
}

proc ::NCValuePrefix::Update {pAdd} {
    ::OrCADQuickTools::EndToolPick
    variable Prefix
    if {[catch {GetSelectedObjects} lSelectedObjects]} {
        puts "\u4FEE\u6539 NC \u524D\u7F00\u65F6\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BF9\u8C61\u3002$lSelectedObjects"
        ::OrCADQuickTools::FailedPick
        return
    }

    set lUpdated 0
    set lUnchanged 0
    set lSkipped 0
    set lFailed 0
    set changes {}
    set restoreFailures 0
    set repaint 0
    set page ""
    set lPrefixLength [string length $Prefix]
    foreach lObject $lSelectedObjects {
        if {![::OrCADQuickTools::IsPlacedPart $lObject]} {
            incr lSkipped
            continue
        }
        if {[catch {Value $lObject} lOldValue]} {
            puts "\u8BFB\u53D6\u5668\u4EF6 Value \u5931\u8D25\u3002$lOldValue"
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
        set attempted 0
        if {[catch {
            if {$page eq ""} {set page [GetActivePage]}
            CheckTarget $lObject $page
            set change [list $lObject $lOldValue $lNewValue]
            set attempted 1
            set repaint 1
            ::QuickToolsDbo::WriteStrings $lObject SetPartValue 0 $lNewValue
            if {[Value $lObject] ne $lNewValue} {error "\u5668\u4EF6\u503C\uFF08Value\uFF09\u7684\u56DE\u8BFB\u7ED3\u679C\u4E0E\u5199\u5165\u503C\u4E0D\u4E00\u81F4\u3002"}
            ::OqtSave::CheckStatus [$lObject MarkModified] "\u6807\u8BB0\u5668\u4EF6\u5DF2\u4FEE\u6539"
        } lError]} {
            if {$attempted} {incr restoreFailures [Restore [list $change]]}
            incr lFailed
            puts "\u4FEE\u6539 NC \u524D\u7F00\u5931\u8D25\u3002$lError"
        } else {
            lappend changes $change
        }
    }

    if {[llength $changes]} {
        if {[catch {Stage $page $changes} detail]} {
            incr lFailed [llength $changes]
            incr restoreFailures [Restore $changes]
            puts "\u4FEE\u6539 NC \u524D\u7F00\u672A\u80FD\u767B\u8BB0\u4E3A\u5F85\u4FDD\u5B58\u3002$detail"
        } else {
            set lUpdated [llength $changes]
            puts "NC \u4FEE\u6539\u5DF2\u767B\u8BB0\uFF0C\u6309 Ctrl+S \u4FDD\u5B58\u5F53\u524D\u9875\u3002"
        }
    }
    if {$repaint} {catch {Menu "View::Zoom::Redraw"}}
    puts "NC \u524D\u7F00\uFF1A\u5DF2\u66F4\u65B0 $lUpdated \u4E2A\uFF0C\u539F\u503C\u7B26\u5408\u8981\u6C42 $lUnchanged \u4E2A\uFF0C\u8DF3\u8FC7\u975E\u5668\u4EF6\u5BF9\u8C61 $lSkipped \u4E2A\uFF0C\u5931\u8D25 $lFailed \u4E2A\u3002"
    if {$lFailed > 0} {
        ::OrCADQuickTools::FailedPick
        set warning ""
        if {$restoreFailures} {
            set warning "\n\n\u8B66\u544A\uFF1A\u6709 $restoreFailures \u4E2A\u5668\u4EF6\u672A\u80FD\u786E\u8BA4\u6062\u590D\uFF0C\u8BF7\u5728\u4FDD\u5B58\u524D\u68C0\u67E5\u3002"
            puts $warning
        }
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u4FEE\u6539\u5668\u4EF6\u503C\u7684 NC \u524D\u7F00" \
            -message "\u90E8\u5206\u5668\u4EF6\u672A\u80FD\u66F4\u65B0\u6216\u901A\u8FC7\u6821\u9A8C\u3002\n\n\u5DF2\u66F4\u65B0\uFF1A$lUpdated\n\u539F\u503C\u7B26\u5408\u8981\u6C42\uFF1A$lUnchanged\n\u8DF3\u8FC7\u7684\u975E\u5668\u4EF6\u5BF9\u8C61\uFF1A$lSkipped\n\u66F4\u65B0\u6216\u6821\u9A8C\u5931\u8D25\uFF1A$lFailed$warning"}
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

# Tcl 8.4/8.6 treat zero-prefixed integers as octal in expressions.
proc ::PageReferenceFix::Decimal {text} {
    set text [string trim $text]
    if {![regexp {^[0-9]+$} $text]} {return ""}
    set digits [string trimleft $text 0]
    if {$digits eq ""} {return 0}
    return $digits
}

proc ::PageReferenceFix::SplitReference {pReference pPrefixName pNumberName} {
    upvar 1 $pPrefixName lPrefix
    upvar 1 $pNumberName lNumber

    set lPrefix ""
    set lNumber ""
    if {[regexp {^([^0-9?]+)([0-9]+)$} $pReference lWhole lFoundPrefix lFoundNumber]} {
        set lPrefix $lFoundPrefix
        set lNumber [Decimal $lFoundNumber]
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
        if {![catch {::QuickToolsDbo::String $lTitleBlock GetEffectivePropStringValue "Page Number"} lCandidate]} {
            set number [Decimal $lCandidate]
            if {$number ne "" && $number > 0} {return $number}
        }
    }

    # The title-block property is the sheet number users see and edit.  The
    # DboPage number can instead be a separate database position.
    if {![catch {
        set lPageNumber [$pPage GetPageNumber $pStatus]
        ::QuickToolsDbo::Check $pStatus GetPageNumber
    }]} {
        set number [Decimal $lPageNumber]
        if {$number ne "" && $number > 0} {return $number}
    }

    if {![catch {::QuickToolsDbo::String $pPage GetName} lPageName]} {
        if {[regexp {([0-9]+)$} $lPageName lWhole lCandidate]} {
            return [Decimal $lCandidate]
        }
    }
    return 0
}

# Keep the append position local, but reserve both instance and occurrence
# numbers from every sheet. The editor can return a placed or a part pointer.
proc ::PageReferenceFix::CollectDesignReferences {active state usedName maxName currentName} {
    upvar 1 $usedName used $maxName maximum $currentName current
    set design [::TitleBlockSync::GetActiveDesign]
    if {[::QuickToolsDbo::Null $design]} {error "\u65E0\u6CD5\u786E\u5B9A\u5F53\u524D\u8BBE\u8BA1\u3002"}
    set problem [::PageAutoAnnotate::CollectPartOccurrences $design $state occurrences]
    if {$problem ne ""} {error $problem}
    set hasOccurrences [array size occurrences]
    set found 0
    foreach pair [::QuickToolsDbo::SchematicPages $design] {
        set page [lindex $pair 1]
        if {$page eq $active} {set found 1}
        foreach part [::QuickToolsDbo::Objects $page NewPartInstsIter NextPartInst delete_DboPagePartInstsIter] {
            if {![::OrCADQuickTools::IsPlacedPart $part]} {continue}
            set ref [GetReference $part]
            if {$ref eq ""} {error "\u8BBE\u8BA1\u4E2D\u6709\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u3002"}
            set occ ""
            set visible $ref
            if {$hasOccurrences} {
                if {![info exists occurrences($part)]} {error "$ref \u7F3A\u5C11\u5BF9\u5E94\u7684\u5C42\u6B21\u5B9E\u4F8B\u3002"}
                set occ $occurrences($part)
                set visible [string trim [lindex [::PageAutoAnnotate::ReadReferenceProperty $occ] 1]]
                if {$visible eq ""} {error "\u65E0\u6CD5\u8BFB\u53D6 $ref \u7684\u5C42\u6B21\u5B9E\u4F8B\u4F4D\u53F7\u3002"}
            }
            foreach alias [list $ref $visible] {
                if {![regexp {^([^0-9?]+)([0-9]+)[A-Za-z]*$} $alias -> prefix digits]} {continue}
                set key [string toupper $prefix]
                set number [Decimal $digits]
                set used($key,$number) 1
                if {$page eq $active && (![info exists maximum($key)] || $number > $maximum($key))} {
                    set maximum($key) $number
                }
            }
            if {$page eq $active} {
                set current($part) [list $part $occ $ref $visible]
                set placed [DboPartInstToDboPlacedInst $part]
                if {![::QuickToolsDbo::Null $placed]} {set current($placed) $current($part)}
            }
        }
    }
    if {!$found} {error "\u5F53\u524D\u9875\u4E0D\u5C5E\u4E8E\u6D3B\u52A8\u8BBE\u8BA1\u3002"}
}

proc ::PageReferenceFix::Matches {part occ expected} {
    if {[GetReference $part] ne $expected} {return 0}
    if {$occ eq ""} {return 1}
    return [expr {[lindex [::PageAutoAnnotate::ReadReferenceProperty $occ] 1] eq $expected}]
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

proc ::PageReferenceFix::Restore {changes} {
    set failures 0
    foreach change $changes {
        foreach {part old target occ} $change break
        if {[catch {
            if {![Matches $part $occ $old]} {
                if {![::PageAutoAnnotate::SetReference $part $old] || ![Matches $part $occ $old]} {
                    error "\u65E0\u6CD5\u6062\u590D $old"
                }
            }
        }]} {incr failures}
    }
    return $failures
}

proc ::PageReferenceFix::Run {} {
    ::OrCADQuickTools::EndToolPick
    variable NumbersPerPage

    if {[catch {set lPage [GetActivePage]} lPageError] || $lPage == "NULL" || $lPage == ""} {
        puts "\u4FEE\u6B63\u4F4D\u53F7\u524D\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"
        ::OrCADQuickTools::FailedPick
        return
    }
    if {[catch {set lSelectedObjects [GetSelectedObjects]} lSelectionError]} {
        puts "\u4FEE\u6B63\u4F4D\u53F7\u65F6\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BF9\u8C61\u3002$lSelectionError"
        ::OrCADQuickTools::FailedPick
        return
    }

    set lStatus [DboState]
    set lReadFailed [catch {::PageReferenceFix::GetCurrentPageNumber $lPage $lStatus} lPageNumber]
    catch {$lStatus -delete}
    if {$lReadFailed || $lPageNumber <= 0} {
        puts "\u65E0\u6CD5\u786E\u5B9A\u5F53\u524D\u9875\u7801\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002\u8BF7\u68C0\u67E5\u6807\u9898\u680F\u4E2D\u7684 Page Number\u3002"
        ::OrCADQuickTools::FailedPick
        return
    }

    set lRangeStart [expr {$lPageNumber * $NumbersPerPage + 1}]
    set lRangeEnd [expr {$lPageNumber * $NumbersPerPage + $NumbersPerPage - 1}]
    array set lUsed {}
    array set lMax {}
    set state [DboState]
    set failed [catch {CollectDesignReferences $lPage $state lUsed lMax current} lError]
    catch {$state -delete}
    if {$failed} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u4FEE\u6B63\u6240\u9009\u5668\u4EF6\u4F4D\u53F7" -message "\u65E0\u6CD5\u6838\u5BF9\u5168\u8BBE\u8BA1\u4F4D\u53F7\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002\n\n$lError"}
        ::OrCADQuickTools::FailedPick
        return
    }

    set changes {}
    set restoreFailures 0
    set lUpdated 0
    set repaint 0
    set lAlreadyCorrect 0
    set lSkipped 0
    set lFailed 0

    foreach lObject $lSelectedObjects {
        if {![::OrCADQuickTools::IsPlacedPart $lObject]} {
            incr lSkipped
            continue
        }

        if {![info exists current($lObject)]} {incr lFailed; continue}
        foreach {part occ lOldReference visible} $current($lObject) break
        if {$visible ne $lOldReference || ![SplitReference $lOldReference lPrefix lOldNumber]} {
            incr lFailed
            continue
        }

        if {$lOldNumber >= $lRangeStart && $lOldNumber <= $lRangeEnd} {
            incr lAlreadyCorrect
            continue
        }

        # Never split a multi-unit package or overwrite a separate occurrence.
        if {[catch {::PageAutoAnnotate::PartPackage $part} package] || [lindex $package 2] != 1 ||
            ![Matches $part $occ $lOldReference]} {
            incr lFailed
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
        if {[catch {$lObject GetOwner} owner] || $owner ne $lPage} {
            incr lFailed
            continue
        }
        set repaint 1
        set change [list $part $lOldReference $lNewReference $occ]
        if {[catch {
            expr {[::PageAutoAnnotate::SetReference $part $lNewReference] && [Matches $part $occ $lNewReference]}
        } lOK] || !$lOK} {
            incr restoreFailures [Restore [list $change]]
            incr lFailed
            continue
        }
        set lMax($lPrefixKey) $lNewNumber
        lappend changes $change
    }

    if {[llength $changes]} {
        if {[catch {::OqtSave::Stage [list $lPage]} detail]} {
            incr restoreFailures [Restore $changes]
            ::OrCADQuickTools::FailedPick
            catch {Menu "View::Zoom::Redraw"}
            set message "\u4F4D\u53F7\u672A\u80FD\u767B\u8BB0\u4E3A\u5F85\u4FDD\u5B58\u3002$detail\n\u5DF2\u5C1D\u8BD5\u6062\u590D\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$restoreFailures\u3002\u8BF7\u6838\u67E5\u540E\u518D\u4FDD\u5B58\u3002"
            puts $message
            catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u4FEE\u6B63\u4F4D\u53F7" -message $message}
            return
        }
        set lUpdated [llength $changes]
        foreach change $changes {puts "\u4FEE\u6B63\u4F4D\u53F7\uFF1A[lindex $change 1] \u2192 [lindex $change 2]"}
    }
    if {$repaint} {catch {Menu "View::Zoom::Redraw"}}
    puts "\u4FEE\u6B63\u4F4D\u53F7\uFF1A\u7B2C $lPageNumber \u9875\uFF0C\u7F16\u53F7\u8303\u56F4 $lRangeStart\u2013$lRangeEnd\uFF0C\u5DF2\u66F4\u65B0 $lUpdated \u4E2A\uFF0C\u539F\u4F4D\u53F7\u5728\u8303\u56F4\u5185 $lAlreadyCorrect \u4E2A\uFF0C\u8DF3\u8FC7 $lSkipped \u4E2A\uFF0C\u5931\u8D25 $lFailed \u4E2A\u3002"
    if {$lFailed > 0} {
        ::OrCADQuickTools::FailedPick
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u4FEE\u6B63\u6240\u9009\u5668\u4EF6\u4F4D\u53F7" \
            -message "\u90E8\u5206\u4F4D\u53F7\u672A\u80FD\u4FEE\u6B63\u3002\u8BF7\u68C0\u67E5\u4F4D\u53F7\u683C\u5F0F\u3001\u5C42\u6B21\u5B9E\u4F8B\u53CA\u5269\u4F59\u7A7A\u53F7\u3002\u591A\u5355\u5143\u5668\u4EF6\u8BF7\u4F7F\u7528\u4F4D\u53F7\u91CD\u6392\u3002\n\n\u5DF2\u66F4\u65B0\uFF1A$lUpdated\n\u539F\u4F4D\u53F7\u5728\u8303\u56F4\u5185\uFF1A$lAlreadyCorrect\n\u8DF3\u8FC7\uFF1A$lSkipped\n\u66F4\u65B0\u6216\u6821\u9A8C\u5931\u8D25\uFF1A$lFailed\n\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$restoreFailures"}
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
    wm withdraw $lWindow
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
        if {[string equal %W ".orcadTitleBlockSync"]} {set ::TitleBlockSync::DialogResult cancel}
    }
    ::QuickDialogs::Place $lWindow [::QuickDialogs::Area $lWindow]
    if {![winfo exists $lWindow] || $DialogResult ne ""} {
        catch {destroy $lWindow}
        return ""
    }
    wm deiconify $lWindow
    raise $lWindow
    focus $lWindow.project
    $lWindow.project selection range 0 end
    catch {grab set $lWindow}
    if {$DialogResult eq ""} {tkwait variable ::TitleBlockSync::DialogResult}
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
    ::OrCADQuickTools::EndToolPick
    variable Busy
    if {$Busy} {return}
    set Busy 1
    set lCode [catch {::TitleBlockSync::Execute} lMessage]
    set Busy 0
    if {$lCode} {
        catch {destroy .orcadTitleBlockSync}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u540C\u6B65\u6807\u9898\u680F" -message "\u540C\u6B65\u6807\u9898\u680F\u5931\u8D25\u3002\n$lMessage"}
    }
}

proc ::TitleBlockSync::Execute {} {
    set lDesign [::TitleBlockSync::GetActiveDesign]
    if {$lDesign == "NULL" || $lDesign == ""} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u540C\u6B65\u6807\u9898\u680F" \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u540C\u6B65\u6807\u9898\u680F\u7684\u8BBE\u8BA1\u3002"}
        puts "\u540C\u6B65\u6807\u9898\u680F\uFF1A\u672A\u627E\u5230\u6D3B\u52A8\u8BBE\u8BA1\u3002"
        return
    }

    set lProjectName [::TitleBlockSync::PromptProjectName]
    if {$lProjectName == ""} {
        puts "\u540C\u6B65\u6807\u9898\u680F\uFF1A\u5DF2\u53D6\u6D88\u6216\u672A\u586B\u5199\u9879\u76EE\u540D\u79F0\u3002"
        return
    }

    set lConfirmation [::QuickDialogs::Native tk_messageBox -type okcancel -default cancel -icon question \
        -title "\u540C\u6B65\u6807\u9898\u680F" \
        -message "\u662F\u5426\u66F4\u65B0\u5F53\u524D\u8BBE\u8BA1\u7684\u6240\u6709\u6807\u9898\u680F\uFF1F\n\n\u9879\u76EE\u540D\u79F0\uFF08Doc\uFF09\uFF1A$lProjectName\n\u6807\u9898\uFF08Title\uFF09\uFF1A\u4F7F\u7528\u5404\u9875\u7684\u5B9E\u9645\u9875\u540D"]
    if {$lConfirmation != "ok"} {
        puts "\u5DF2\u53D6\u6D88\u540C\u6B65\u6807\u9898\u680F\u3002"
        return
    }

    set lPageCount 0
    set lTitleBlockCount 0
    set lPageWithoutTitleBlockCount 0
    set lPlan {}
    foreach lPageRecord [::QuickToolsDbo::SchematicPages $lDesign] {
        set lPage [lindex $lPageRecord 1]
        set lPageName [::QuickToolsDbo::String $lPage GetName]
        if {$lPageName eq ""} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u540D\u3002"}
        incr lPageCount
        set lBlocks [::QuickToolsDbo::Objects $lPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter]
        if {![llength $lBlocks]} {incr lPageWithoutTitleBlockCount}
        foreach lBlock $lBlocks {
            foreach {field value} [list Doc $lProjectName Title $lPageName] {
                set old [::QuickToolsDbo::String $lBlock GetEffectivePropStringValue $field]
                if {$old ne $value} {lappend lPlan [list $lPage $lBlock $field $old $value]}
            }
        }
        incr lTitleBlockCount [llength $lBlocks]
    }
    set lJournal {}
    array set changedBlocks {}
    set pages {}
    if {[catch {
        foreach lItem $lPlan {
            foreach {page block field old value} $lItem break
            lappend lJournal [list $block $field $old]
            if {![WriteProperty $block $field $value] ||
                [::QuickToolsDbo::String $block GetEffectivePropStringValue $field] ne $value} {
                error "\u6807\u9898\u680F $field \u5199\u5165\u6216\u56DE\u8BFB\u5931\u8D25\u3002"
            }
            set changedBlocks($block) 1
            lappend pages $page
        }
        set changedCount [::OqtSave::Stage $pages]
    } detail]} {
        set failures [RestoreProperties $lJournal]
        catch {Menu "View::Zoom::Redraw"}
        error "$detail\n\u5DF2\u5C1D\u8BD5\u6062\u590D\u539F\u5C5E\u6027\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$failures\u3002\u8BF7\u6838\u67E5\u540E\u518D\u4FDD\u5B58\u3002"
    }
    set lUpdatedCount [array size changedBlocks]
    if {$lUpdatedCount} {catch {Menu "View::Zoom::Redraw"}}

    if {$lTitleBlockCount == 0} {
        set lIcon warning
        set lMessage "\u672A\u627E\u5230\u6807\u9898\u680F\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u5C5E\u6027\u3002"
    } elseif {!$lUpdatedCount} {
        set lIcon info
        set lMessage "\u6807\u9898\u680F\u5DF2\u7B26\u5408\u8981\u6C42\uFF0C\u65E0\u9700\u4FEE\u6539\u3002"
    } else {
        set lIcon info
        set lMessage "\u6807\u9898\u680F\u540C\u6B65\u5B8C\u6210\u3002\n\n\u603B\u9875\u6570\uFF1A$lPageCount\n\u5DF2\u66F4\u65B0\u6807\u9898\u680F\uFF1A$lUpdatedCount\n\u6CA1\u6709\u6807\u9898\u680F\u7684\u9875\u9762\uFF1A$lPageWithoutTitleBlockCount\n\n[::OqtSave::Hint $changedCount]"
    }
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon $lIcon -title "\u540C\u6B65\u6807\u9898\u680F" -message $lMessage}
    puts "\u6807\u9898\u680F\u540C\u6B65\uFF1A\u5171 $lPageCount \u9875\uFF0C\u6807\u9898\u680F $lTitleBlockCount \u4E2A\uFF0C\u5DF2\u66F4\u65B0 $lUpdatedCount \u4E2A\uFF0C\u7F3A\u5C11\u6807\u9898\u680F $lPageWithoutTitleBlockCount \u9875\uFF0C\u9879\u76EE\u540D\u79F0\uFF08Doc\uFF09\u4E3A $lProjectName\u3002"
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
    return [list 1 $lText]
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
    return [list 1 $lText]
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
    set pages {}
    foreach lPageRecord $pPagePlan {
        set lNumber [lindex $lPageRecord 3]
        set lPageName [lindex $lPageRecord 2]
        foreach lTitleRecord [lindex $lPageRecord 5] {
            set lTitleBlock [lindex $lTitleRecord 0]
            foreach {lProperty lValue lOldIndex} [list "Page Number" $lNumber 1 "Page Count" $pPageCount 2] {
                set old [lindex [lindex $lTitleRecord $lOldIndex] 1]
                if {$old eq $lValue} {continue}
                lappend lJournal [list $lTitleBlock $lProperty $old]
                lappend pages [lindex $lPageRecord 1]
                if {![::TitleBlockSync::WriteProperty $lTitleBlock $lProperty $lValue]} {
                    error "\u65E0\u6CD5\u66F4\u65B0 $lPageName \u6807\u9898\u680F\u4E2D\u7684 $lProperty\u3002"
                }
            }
            set lVisibleNumber [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Number"]
            set lVisibleCount [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Count"]
            if {![lindex $lVisibleNumber 0] || [lindex $lVisibleNumber 1] ne $lNumber ||
                ![lindex $lVisibleCount 0] || [lindex $lVisibleCount 1] ne $pPageCount} {
                error "$lPageName \u7684\u9875\u7801\u548C\u603B\u9875\u6570\u6821\u9A8C\u5931\u8D25\u3002\n\u9884\u671F\uFF1A$lNumber / $pPageCount\n\u5B9E\u9645\uFF1A[lindex $lVisibleNumber 1] / [lindex $lVisibleCount 1]"
            }
            catch {puts "\u9875\u7801\u6821\u9A8C\u901A\u8FC7\uFF1A$lPageName \u2192 $lNumber / $pPageCount"}
        }
    }
    return [::OqtSave::Stage $pages]
}

proc ::TitleBlockSync::RestoreProperties {pJournal} {
    set lFailures 0
    for {set i [expr {[llength $pJournal] - 1}]} {$i >= 0} {incr i -1} {
        foreach {lTitleBlock lProperty lOriginal} [lindex $pJournal $i] break
        if {![catch {::QuickToolsDbo::String $lTitleBlock GetEffectivePropStringValue $lProperty} current] &&
            $current eq $lOriginal} {continue}
        if {[catch {
            if {![::TitleBlockSync::WriteProperty $lTitleBlock $lProperty $lOriginal]} {error "\u6062\u590D\u539F\u5C5E\u6027\u65F6\u5199\u5165\u5931\u8D25\u3002"}
            set lRestored [::QuickToolsDbo::String $lTitleBlock GetEffectivePropStringValue $lProperty]
            if {$lRestored ne $lOriginal} {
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
    ::OrCADQuickTools::EndToolPick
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
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $title -message $message}
    }
}

proc ::PageAutoAnnotate::Reannotate {pMode {approved {}}} {
    set lTitle "\u91CD\u6392\u5668\u4EF6\u4F4D\u53F7"
    set lDesign [::TitleBlockSync::GetActiveDesign]
    if {$lDesign == "NULL" || $lDesign == ""} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title $lTitle \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u91CD\u6392\u4F4D\u53F7\u7684\u8BBE\u8BA1\u3002"}
        puts "\u4F4D\u53F7\u91CD\u6392\uFF1A\u672A\u627E\u5230\u6D3B\u52A8\u8BBE\u8BA1\u3002"
        return
    }

    set lCurrentPage "NULL"
    catch {set lCurrentPage [GetActivePage]}
    if {$pMode == "current" && ($lCurrentPage == "NULL" || $lCurrentPage == "")} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title $lTitle \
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
            catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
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
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u8BFB\u53D6\u8BBE\u8BA1\u5931\u8D25\uFF0C\u672A\u4F5C\u4EFB\u4F55\u4FEE\u6539\u3002\n\n$lDetail"}
        return
    }

    if {[llength $lInvalidPages] > 0} {
        catch {$lStatus -delete}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u4F4D\u53F7\u91CD\u6392\u5DF2\u505C\u6B62\uFF0C\u672A\u4F5C\u4EFB\u4F55\u4FEE\u6539\u3002\u8BF7\u68C0\u67E5\u4EE5\u4E0B\u9879\u76EE\u3002\n\n[join $lInvalidPages "\n"]"}
        return
    }

    array set lBuckets {}
    array set lSelectedGroups {}
    array set lAnchorPageName {}
    set lSkippedInScope {}
    set retained {}; set reserved {}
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
                lappend retained [list [lindex $lAnchor 0] [lindex $lAnchor 1] $lRef $lSkippedGroups($lGroupKey)]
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
        if {![llength $approved]} {foreach lSkipped $lSkippedInScope {puts "\u4F4D\u53F7\u91CD\u6392\u9884\u89C8\uFF1A\u4FDD\u7559 $lSkipped"}}
        set lSkipSummary "\n\u4FDD\u7559\u539F\u4F4D\u53F7\uFF1A[llength $lSkippedInScope] \u4E2A\n[join [lrange $lSkippedInScope 0 4] \n]"
        if {[llength $lSkippedInScope] > 5} {append lSkipSummary "\n\u5176\u4F59\u6761\u76EE\u8BF7\u67E5\u770B\u547D\u4EE4\u7A97\u53E3\u3002"}
    }
    if {[array size lSelectedGroups] == 0} {
        catch {$lStatus -delete}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title $lTitle \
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
                lappend reserved [list $lPageNumber $lNewReference $lOccupiedPages]
                if {![llength $approved]} {::OrCADQuickTools::Log "\u4F4D\u53F7\u91CD\u6392\u9884\u89C8\uFF1A\u8DF3\u8FC7 $lNewReference\uFF0C\u5DF2\u7531[join $lOccupiedPages "\u3001"]\u5360\u7528\u3002"}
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
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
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
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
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
    set proof [::QuickRefPlan::Seal $pMode $lDesign $lCurrentPage $lPlan lGroupRecords \
        lPageOccurrences $reserved $retained $lStats]
    array set changedRecords {}
    foreach {preview changes changedUnits} [::QuickRefPlan::Describe $lPlan lGroupRecords $reserved $retained changedRecords] break
    set summary "$lScopeText \u00B7 \u53D8\u66F4 [llength $changes] / [llength $lPlan] \u4E2A\u4F4D\u53F7 \u00B7 $changedUnits \u4E2A\u5355\u5143 \u00B7 \u8DF3\u8FC7\u6216\u4FDD\u7559 [expr {[llength $retained]+[llength $reserved]}] \u9879"
    if {![llength $approved]} {
        catch {$lStatus -delete}
        set message "$lWarningText\n\n\u8303\u56F4\uFF1A$lScopeText\n\u9875\u6570\uFF1A$lScopePageCount\n\u8BA1\u5212\u91CD\u6392\u4F4D\u53F7\uFF1A[llength $lPlan] \u4E2A\n\u5668\u4EF6\u5355\u5143\uFF1A$lObjectCount \u4E2A\n\u8BBE\u8BA1\u4E2D\u4E0D\u53C2\u4E0E\u7F16\u53F7\u7684\u5BF9\u8C61\uFF1A$lSkippedCount \u4E2A$lSkipSummary\n\u6392\u5E8F\uFF1A\u4ECE\u5DE6\u5230\u53F3\uFF0C\u518D\u4ECE\u4E0A\u5230\u4E0B\n\n\u8BF7\u786E\u8BA4\u5DF2\u5907\u4EFD\u8BBE\u8BA1\u3002\u662F\u5426\u7EE7\u7EED\uFF1F"
        set warning "$lWarningText \u987A\u5E8F\u4E3A\u4ECE\u5DE6\u5230\u53F3\uFF0C\u518D\u4ECE\u4E0A\u5230\u4E0B\u3002"
        set answer [::QuickRefPlan::Confirm $summary $warning $preview [llength $changes] $message]
        if {$answer ne "ok" || ![llength $changes]} {
            puts "\u4F4D\u53F7\u91CD\u6392\u5DF2\u53D6\u6D88\u6216\u65E0\u53D8\u5316\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002"
            return
        }
        # Window events may close, edit, reannotate or switch the design.
        # Rebuild the whole plan. No handle from this pass is used to write.
        Reannotate $pMode $proof
        return
    }
    if {$approved ne $proof} {
        catch {$lStatus -delete}
        error "\u9884\u89C8\u540E\u8BBE\u8BA1\u3001\u9009\u9875\u6216\u7F16\u53F7\u8BA1\u5212\u5DF2\u6539\u53D8\u3002\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\uFF0C\u8BF7\u91CD\u65B0\u9884\u89C8\u3002"
    }
    set lPlan $changes
    set lObjectCount $changedUnits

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
            if {![::PageAutoAnnotate::ApplyReferenceToGroup $changedRecords($lGroupKey) $lTemporaryReferences($lGroupKey)]} {
                error "\u5206\u914D\u4E34\u65F6\u4F4D\u53F7\u5931\u8D25\uFF0C\u539F\u4F4D\u53F7\u4E3A [lindex $lItem 1]\u3002"
            }
        }
        set lFinalPhase 1
        foreach lItem $lPlan {
            set lGroupKey [lindex $lItem 0]
            set lNewReference [lindex $lItem 2]
            if {![::PageAutoAnnotate::ApplyReferenceToGroup $changedRecords($lGroupKey) $lNewReference]} {
                error "\u5199\u5165\u76EE\u6807\u4F4D\u53F7 $lNewReference \u5931\u8D25\u3002"
            }
        }
        set changedPages {}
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
            foreach lRecord $changedRecords([lindex $lItem 0]) {
                lappend changedPages [lindex $lRecord 5]
            }
        }
        set changedCount [::OqtSave::Stage $changedPages]
    } lOperationError]} {
        # Free original refdes before restoration if final writes had begun.
        # Continue the restore even when one temporary write fails.
        if {$lFinalPhase} {
            foreach lItem $lAttempted {
                set lGroupKey [lindex $lItem 0]
                catch {::PageAutoAnnotate::ApplyReferenceToGroup $changedRecords($lGroupKey) $lTemporaryReferences($lGroupKey)}
            }
        }
        set lRestoreFailures [::PageAutoAnnotate::RestoreOriginalReferences $lAttempted changedRecords]
        catch {Menu "View::Zoom::Redraw"}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u4F4D\u53F7\u91CD\u6392\u5931\u8D25\u3002$lOperationError\n\n\u5DF2\u5C1D\u8BD5\u6062\u590D\u539F\u4F4D\u53F7\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"}
        puts "\u4F4D\u53F7\u91CD\u6392\u5931\u8D25\uFF1A$lOperationError \u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"
        return
    }

    if {[catch {::QuickRefPlan::Remember $lDesign $summary $preview} note]} {
        puts "\u4F4D\u53F7\u5DF2\u66F4\u65B0\uFF0C\u4F46\u65E0\u6CD5\u4FDD\u7559\u672C\u6B21\u8BB0\u5F55\u3002$note"
    }
    catch {Menu "View::Zoom::Redraw"}
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title $lTitle \
        -message "\u4F4D\u53F7\u91CD\u6392\u5B8C\u6210\u3002\n\n\u8303\u56F4\uFF1A$lScopeText\n\u5DF2\u91CD\u6392\u4F4D\u53F7\uFF1A[llength $lPlan] \u4E2A\n\u5668\u4EF6\u5355\u5143\uFF1A$lObjectCount \u4E2A\n\u8BBE\u8BA1\u4E2D\u4E0D\u53C2\u4E0E\u7F16\u53F7\u7684\u5BF9\u8C61\uFF1A$lSkippedCount \u4E2A$lSkipSummary\n\n[::OqtSave::Hint $changedCount]"}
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
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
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
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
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
    catch {set lConfirmation [::QuickDialogs::Native tk_messageBox -type okcancel -default cancel -icon warning \
        -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
        -message "\u672C\u6B21\u4EC5\u91CD\u7F6E\u9875\u7801\uFF08Page Number\uFF09\u548C\u603B\u9875\u6570\uFF08Page Count\uFF09\uFF0C\u4E0D\u4FEE\u6539\u5668\u4EF6\u4F4D\u53F7\u3002\n\n\u5171 [llength $lPagePlan] \u9875\uFF0C\u65B0\u7684\u9875\u9762\u987A\u5E8F\u5982\u4E0B\u3002$lPreview\n\n\u8BF7\u786E\u8BA4\u5DF2\u5907\u4EFD\u8BBE\u8BA1\u3002\u662F\u5426\u7EE7\u7EED\uFF1F"]}
    if {$lConfirmation != "ok"} {
        puts "\u5DF2\u53D6\u6D88\u91CD\u7F6E\u9875\u7801\u3002"
        return
    }

    set lJournal {}
    if {[catch {
        set changedCount [::PageAutoAnnotate::ApplyPageNumbers $lPagePlan [llength $lPagePlan] lJournal]
    } lError]} {
        set lRestoreFailures [::TitleBlockSync::RestoreProperties $lJournal]
        catch {Menu "View::Zoom::Redraw"}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u91CD\u7F6E\u9875\u7801\u5931\u8D25\u3002$lError\n\n\u5DF2\u5C1D\u8BD5\u6062\u590D\u539F\u9875\u7801\u548C\u603B\u9875\u6570\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"}
        puts "\u9875\u7801\u91CD\u7F6E\u5931\u8D25\uFF1A$lError \u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"
        return
    }

    if {!$changedCount} {
        puts "\u9875\u7801\u548C\u603B\u9875\u6570\u5DF2\u7B26\u5408\u8981\u6C42\uFF0C\u65E0\u9700\u4FEE\u6539\u3002"
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u9875\u7801\u548C\u603B\u9875\u6570\u5DF2\u7B26\u5408\u8981\u6C42\uFF0C\u65E0\u9700\u4FEE\u6539\u3002"}
        return
    }
    catch {Menu "View::Zoom::Redraw"}
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
        -message "\u9875\u7801\u548C\u603B\u9875\u6570\u5DF2\u66F4\u65B0\uFF0C\u5171 $changedCount \u9875\u3002\n\u5668\u4EF6\u4F4D\u53F7\u672A\u4FEE\u6539\u3002\n\n[::OqtSave::Hint $changedCount]"}
    puts "\u9875\u7801\u91CD\u7F6E\u5B8C\u6210\uFF0C\u5171\u66F4\u65B0 $changedCount \u9875\u3002"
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
    set lOutputFile [::QuickDialogs::Native tk_getSaveFile \
        -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" \
        -initialdir $lInitialDirectory \
        -initialfile $lInitialFile \
        -defaultextension ".xlsx" \
        -filetypes [list [list "Excel \u5DE5\u4F5C\u7C3F" ".xlsx"] [list "\u6240\u6709\u6587\u4EF6" "*"]]]
    return $lOutputFile
}

proc ::SelectedPinNetExport::Run {} {
    ::OrCADQuickTools::EndToolPick
    variable Busy
    if {$Busy} {return}
    set Busy 1
    set code [catch {Execute} message]
    set Busy 0
    if {$code} {
        ::OrCADQuickTools::FailedPick
        set logFile [::OrCADQuickTools::TempPath OrCADPinNetExport.log]
        set details ""
        if {![catch {::QuickLog::Write $logFile $message {ERROR pin-net export failed}} written] && $written} {
            set details "\n\n\u8BCA\u65AD\u65E5\u5FD7\uFF1A\n$logFile"
        }
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" -message "\u5BFC\u51FA\u5931\u8D25\u3002\n$message$details"}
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
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" \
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
    variable Mirror "https://gitee.com/xiaohang_hw/orcad-capture-quick-tools"
    variable Repository "https://github.com/XiaoHang9527/orcad-capture-quick-tools"
}

proc ::QuickToolsHelp::Enabler {} {
    return 1
}

# Keep ActionDefinitions literal so Cadence Toolbox can overlay a local profile.
# Keep newer tools separate from the legacy shortcut rows read by the
# external profile renderer. All commands share the same runtime registry.
proc ::OrCADQuickTools::Defaults {} {
    return [concat [ActionDefinitions] [list \
        [list "Locate Parts By Reference" "Ctrl+F" "\u6279\u91CF\u4F4D\u53F7\u5B9A\u4F4D" \
            "::QuickParts::Enabler" "::QuickParts::Locate" "Schematic"] \
        [list "Select Matching Parts" "" "\u9009\u53D6\u540C\u7C7B\u5668\u4EF6" \
            "::QuickParts::SimilarEnabler" "::QuickParts::Similar" "Schematic"] \
        [list "Inspect Physical Nets" "" "\u5168\u8BBE\u8BA1\u7F51\u7EDC\u68C0\u67E5" \
            "::QuickParts::Enabler" "::NetReview::Open" "Schematic"] \
        [list "View Last Reference Mapping" "" "\u6700\u8FD1\u4F4D\u53F7\u91CD\u6392\u8BB0\u5F55" \
            "::QuickParts::Enabler" "::QuickRefPlan::OpenLast" "Schematic"] \
        [list "Compare External BOM" "" "BOM \u5BF9\u6BD4" \
            "::QuickParts::Enabler" "::QuickBom::Open" "Schematic"]]]
}
proc ::OrCADQuickTools::EffectiveActions {} {
    variable RejectedKeys
    set definitions [::OrCADQuickTools::Defaults]
    if {[info exists ::QuickKeys::Active] && [llength $::QuickKeys::Active]} {
        set definitions [::QuickKeys::Apply $definitions $::QuickKeys::Active]
    }
    if {[array size RejectedKeys]} {
        set result {}
        foreach row $definitions {
            if {[info exists RejectedKeys([lindex $row 0])]} {lset row 1 ""}
            lappend result $row
        }
        return $result
    }
    return $definitions
}
# Presentation metadata is keyed by callback so a local profile can rebind keys
# without changing the order, menu ids, icon ids, or the full help descriptions.
proc ::OrCADQuickTools::Catalog {} {
    set items {}
    foreach {id group label command} {
        navigate   {}       "\u7F51\u7EDC\u5BFC\u822A"             ::NetNavigator::Run
        signals    {}       "\u539F\u751F Signals"         ::SignalsNavigation::Run
        locate     "\u5668\u4EF6\u64CD\u4F5C" "\u6279\u91CF\u4F4D\u53F7\u5B9A\u4F4D"         ::QuickParts::Locate
        similar    "\u5668\u4EF6\u64CD\u4F5C" "\u9009\u53D6\u540C\u7C7B\u5668\u4EF6"         ::QuickParts::Similar
        ncadd      "\u5668\u4EF6\u64CD\u4F5C" "\u6DFB\u52A0 NC \u6807\u8BB0"         ::NCValuePrefix::Run
        ncremove   "\u5668\u4EF6\u64CD\u4F5C" "\u79FB\u9664 NC \u6807\u8BB0"         ::NCValuePrefix::Remove
        offpage    "\u5668\u4EF6\u64CD\u4F5C" "\u5207\u6362\u8DE8\u9875\u7B26\u65B9\u5411"       ::OrCADQuickTools::ToggleOffPage
        fix        "\u4F4D\u53F7\u7BA1\u7406" "\u4FEE\u6B63\u6240\u9009\u4F4D\u53F7"         ::PageReferenceFix::Run
        page       "\u4F4D\u53F7\u7BA1\u7406" "\u91CD\u6392\u5F53\u524D\u9875\u4F4D\u53F7"       ::PageAutoAnnotate::RunCurrent
        allpages   "\u4F4D\u53F7\u7BA1\u7406" "\u91CD\u6392\u5168\u90E8\u9875\u4F4D\u53F7"       ::PageAutoAnnotate::RunAll
        refmap     "\u4F4D\u53F7\u7BA1\u7406" "\u6700\u8FD1\u4F4D\u53F7\u91CD\u6392\u8BB0\u5F55"     ::QuickRefPlan::OpenLast
        replace    "\u4F4D\u53F7\u7BA1\u7406" "\u6846\u9009\u590D\u5236\uFF08\u8986\u76D6\uFF09"     ::ReferenceCopy::ToggleReplace
        accumulate "\u4F4D\u53F7\u7BA1\u7406" "\u6846\u9009\u590D\u5236\uFF08\u8DE8\u9875\u7D2F\u52A0\uFF09" ::ReferenceCopy::ToggleAdd
        title      "\u9875\u9762\u7BA1\u7406" "\u540C\u6B65\u6240\u6709\u9875\u6807\u9898\u680F"     ::TitleBlockSync::Run
        numbers    "\u9875\u9762\u7BA1\u7406" "\u91CD\u7F6E\u9875\u7801\u4E0E\u603B\u9875\u6570"     ::PageAutoAnnotate::RunPageNumbers
        pins       "\u6570\u636E\u5BFC\u51FA" "\u6240\u9009\u5668\u4EF6\u5F15\u811A\u7F51\u7EDC\u8868"   ::SelectedPinNetExport::Run
        allpins    "\u6570\u636E\u5BFC\u51FA" "\u5168\u8BBE\u8BA1\u5F15\u811A\u7F51\u7EDC\u8868"     ::DesignPinNetExport::Run
        inspect    "\u8BBE\u8BA1\u68C0\u67E5" "\u5168\u8BBE\u8BA1\u7F51\u7EDC\u68C0\u67E5"       ::NetReview::Open
        bom        "\u8BBE\u8BA1\u68C0\u67E5" "BOM \u5BF9\u6BD4"             ::QuickBom::Open
        toolbar    {}       "\u663E\u793A\u5FEB\u6377\u5DE5\u5177\u680F"       ::QuickToolbar::Toggle
        wheel      {}       "\u9F20\u6807\u5BFC\u822A"             ::OrCADQuickTools::ToggleWheelZoom
        preview    {}       "\u5355\u51FB\u5668\u4EF6\u9884\u89C8\u53C2\u6570"     ::PartPreview::Toggle
        help       {}       "\u5E2E\u52A9\u4E0E\u8BBE\u7F6E"           ::QuickToolsHelp::Show
        settings   {}       "\u529F\u80FD\u8BBE\u7F6E"             ::QuickKeys::Show
    } {
        set known($command) 1
        lappend items [list $id $group $label $command]
    }
    set i 0
    foreach action [Defaults] {
        set command [lindex $action 4]
        if {![info exists known($command)]} {
            lappend items [list extra[incr i] "\u5176\u4ED6\u64CD\u4F5C" [lindex $action 2] $command]
        }
    }
    return $items
}
proc ::OrCADQuickTools::Checked {id} {
    switch -- $id {
        replace - accumulate {return [::QuickToolbar::IsChecked $id]}
        toolbar {return $::QuickToolbar::Enabled}
        wheel   {return $::OrCADWheel::Enabled}
        preview {return $::PartPreview::Enabled}
        default {return -1}
    }
}

proc ::QuickToolsHelp::MenuPath {{target ""}} {
    variable MenuName
    set native [expr {[llength [info commands ::QuickMenu::Active]] && [::QuickMenu::Active]}]
    set path $MenuName
    if {!$native} {set path "Accessories > $path"}
    if {$target ne ""} {
        if {!$native} {
            foreach row [::OrCADQuickTools::Defaults] {
                if {$target eq [lindex $row 4]} {return "$path > [lindex $row 2]"}
            }
        }
        foreach item [::OrCADQuickTools::Catalog] {
            foreach {id group label command} $item break
            if {$target ne $command} {continue}
            if {$native && $group ne ""} {append path " > $group"}
            append path " > $label"
            break
        }
    }
    return $path
}
proc ::QuickToolsHelp::Binding {command} {
    foreach item [ShortcutItems] {
        if {[lindex $item 2] eq $command} {
            if {[lindex $item 0] eq "\u672A\u7ED1\u5B9A"} {return [MenuPath $command]}
            return [lindex $item 0]
        }
    }
    return [MenuPath]
}
proc ::QuickToolsHelp::ShortcutItems {} {
    set items {}
    foreach definition [::OrCADQuickTools::EffectiveActions] {
        set key [lindex $definition 1]
        if {$key eq ""} {set key "\u672A\u7ED1\u5B9A"}
        lappend items [list $key [lindex $definition 2] [lindex $definition 4]]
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
                lappend lSteps "[incr lNumberStep]. [Binding $lCommand]"
                break
            }
        }
    }
    if {$lNumberStep == 2} {
        append lText "\n\u5982\u9700\u540C\u65F6\u91CD\u7F6E\u9875\u7801\u548C\u6240\u6709\u4F4D\u53F7\uFF0C\u8BF7\u6309\u987A\u5E8F\u6267\u884C\uFF1A\n[join $lSteps \n]"
    }
    append lText "\n\n\u9F20\u6807\u6EDA\u8F6E\uFF1A\u7ED8\u56FE\u533A\u76F4\u63A5\u7F29\u653E\uFF08\u65E0\u9700 Ctrl\uFF09\n\u6309\u4F4F\u53F3\u952E\u62D6\u52A8\uFF1A\u753B\u5E03\u8DDF\u968F\u9F20\u6807\u79FB\u52A8\uFF0C\u677E\u5F00\u505C\u6B62\n[MenuPath ::OrCADQuickTools::ToggleWheelZoom]"
    append lText "\n\n\u5355\u51FB\u5668\u4EF6\uFF1A\u65E5\u5FD7\u663E\u793A\u53C2\u6570\u3002\n[MenuPath ::PartPreview::Toggle]"
    return $lText
}

proc ::QuickToolsHelp::OpenRepository {{site github}} {
    variable Repository
    variable Mirror
    set target $Repository
    if {$site eq "gitee"} {set target $Mirror}
    if {[catch {exec rundll32.exe url.dll,FileProtocolHandler $target &} message]} {
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u8BBF\u95EE\u9879\u76EE" -message "\u65E0\u6CD5\u6253\u5F00\u9879\u76EE\u9875\u9762\u3002\u8BF7\u5728\u6D4F\u89C8\u5668\u4E2D\u8BBF\u95EE\u4EE5\u4E0B\u5730\u5740\u3002\n$target\n\n$message"
    }
}

proc ::QuickToolsHelp::Show {args} {
    ::OrCADQuickTools::EndToolPick
    if {[catch {::QuickKeys::Open keys} reason]} {
        variable ToolsVersion; variable ReleaseVersion; variable Repository
        puts "\u5E2E\u52A9\u4E0E\u8BBE\u7F6E\u7A97\u53E3\u65E0\u6CD5\u6253\u5F00\uFF0C\u6539\u7528\u7B80\u7248\u5E2E\u52A9\u3002$reason"
        set message "[ShortcutText]\n\nv$ToolsVersion  \u00B7  $ReleaseVersion\n$Repository"
        ::QuickDialogs::Native tk_messageBox -type ok -icon info -title "OrCAD \u5FEB\u6377\u5DE5\u5177" -message $message
    }
}

# Menus and keyboard commands supersede an armed toolbar action.
proc ::OrCADQuickTools::FailedPick {} {
    if {[llength [info commands ::QuickPick::Cancel]]} {::QuickPick::Cancel}
}
proc ::OrCADQuickTools::EndToolPick {} {
    if {[llength [info commands ::QuickPick::Interrupt]]} {::QuickPick::Interrupt}
}
proc ::QuickToolsHelp::Invoke {pCommand args} {
    ::OrCADQuickTools::EndToolPick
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
    # Never create a second entry under Accessories for a verified menu.
    if {[llength [info commands ::QuickMenu::Active]] && [::QuickMenu::Active]} {return}
    foreach item [::OrCADQuickTools::Catalog] {
        foreach {id group label command} $item break
        set short($command) $label
    }
    foreach item [ShortcutItems] {
        foreach {key description command} $item break
        AddOneMenuItem "$description    $key" $command
    }
    foreach command {::QuickToolbar::Toggle ::QuickKeys::Show ::OrCADQuickTools::ToggleWheelZoom ::PartPreview::Toggle} {
        AddOneMenuItem $short($command) $command
    }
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
        if {$name eq "" || $label eq ""} {error "\u8BF7\u4E3A\u5FEB\u6377\u64CD\u4F5C\u586B\u5199\u540D\u79F0\u548C\u663E\u793A\u6587\u5B57\u3002"}
        set normalizedKey [string toupper $key]
        if {[info exists names($name)]} {error "\u5FEB\u6377\u64CD\u4F5C\u540D\u79F0\u91CD\u590D\uFF1A$name"}
        if {$key ne "" && [info exists keys($normalizedKey)]} {error "\u5FEB\u6377\u952E\u91CD\u590D\uFF1A$key"}
        foreach callback [list $enabler $command] {
            if {![llength [info commands $callback]]} {error "\u672A\u627E\u5230\u5FEB\u6377\u64CD\u4F5C\u5BF9\u5E94\u7684\u547D\u4EE4\uFF1A$callback"}
        }
        set names($name) 1
        set keys($normalizedKey) 1
    }
}

proc ::OrCADQuickTools::RegisterActions {} {
    variable RegisteredActions
    variable RejectedKeys
    variable MenuEventsRegistered
    set definitions [::OrCADQuickTools::EffectiveActions]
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
        # Unbound commands remain accessible in menus and on the toolbar.
        if {$key ne "" && [catch {RegisterAction $name $enabler $key $command $context} reason]} {
            if {$key eq "Ctrl+F" && $command eq "::QuickParts::Locate" &&
                [llength [info commands ::QuickFindKey::Host]] && [::QuickFindKey::Host]} {
                # The drawing-only bridge also handles a native key conflict.
                set RegisteredActions($name) $binding
                catch {::QuickToolbar::Trace "Native Find key unavailable; using focused drawing" {WARN native find key unavailable}}
                continue
            }
            # A rejected accelerator must not block the settings menu or later actions.
            set RejectedKeys($name) $key
            lset binding 1 ""
            puts "Capture \u672A\u80FD\u6CE8\u518C $key\uFF08$label\uFF09\u3002\u53EF\u5728\u201C\u5E2E\u52A9\u4E0E\u8BBE\u7F6E\u201D\u4E2D\u6539\u952E\u3002$reason"
        }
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
    if {[llength [info commands ::QuickLog::Initialize]]} {catch {::QuickLog::Initialize}}
    if {[llength [info commands ::QuickPick::Initialize]]} {::QuickPick::Initialize}
    if {[llength [info commands ::QuickKeys::Initialize]]} {::QuickKeys::Initialize}
    if {[llength [info commands RegisterAction]]} {
        ::OrCADQuickTools::RegisterActions
        set shortcuts {}
        foreach item [::OrCADQuickTools::EffectiveActions] {
            if {[lindex $item 1] ne ""} {lappend shortcuts [lindex $item 1]}
        }
        puts "OrCAD \u5FEB\u6377\u5DE5\u5177\u5DF2\u52A0\u8F7D\uFF1A[join $shortcuts {, }]"
    }
    ::OrCADWheel::Initialize
    if {[llength [info commands ::RegisterAction]] && [llength [info commands ::QuickUpdate::Initialize]]} {
        if {[catch {::QuickUpdate::Initialize} message]} {puts "\u81EA\u52A8\u68C0\u67E5\u66F4\u65B0\u521D\u59CB\u5316\u5931\u8D25\u3002$message"}
    }
    if {[llength [info commands ::PartPreview::Initialize]]} {
        if {[catch {::PartPreview::Initialize} message]} {puts "\u5355\u51FB\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u4E0D\u53EF\u7528\u3002$message"}
    }
    if {[llength [info commands ::QuickToolbar::Initialize]] && [catch {::QuickToolbar::Initialize} message]} {
        puts "\u5FEB\u6377\u5DE5\u5177\u680F\u521D\u59CB\u5316\u5931\u8D25\u3002$message"
    }
    if {[llength [info commands ::RegisterAction]] && [llength [info commands ::QuickMenu::Install]]} {
        if {[catch {::QuickMenu::Install} message]} {puts "\u9876\u7EA7\u83DC\u5355\u52A0\u8F7D\u5931\u8D25\uFF0C\u8BF7\u4F7F\u7528 Accessories > \u5FEB\u6377\u5DE5\u5177\u3002$message"}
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
    return [WriteSheet $pOutputFile [BuildSheet $pRows $pTitle] $pTitle "Pin Net"]
}

proc ::OrCADQuickTools::PinNetXlsx::WriteSheet {pOutputFile lSheetXml pTitle tab} {
    set lOutputDirectory [file dirname $pOutputFile]
    if {![file isdirectory $lOutputDirectory]} {
        error "\u4FDD\u5B58\u76EE\u5F55\u4E0D\u5B58\u5728\uFF1A$lOutputDirectory"
    }
    if {[file isdirectory $pOutputFile]} {error "\u6240\u9009\u8DEF\u5F84\u662F\u6587\u4EF6\u5939\uFF0C\u8BF7\u6307\u5B9A\u6587\u4EF6\u540D\u3002\n$pOutputFile"}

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
    if {$tab ne "Pin Net"} {
        set lWorkbook [string map [list {Pin Net} [XmlEscape $tab]] $lWorkbook]
        set lApp [string map [list {Pin Net} [XmlEscape $tab]] $lApp]
    }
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
proc ::OffPageDirection::Log {message {summary ""} {safe ""}} {
    variable LogFile
    # Only opt-in debug diagnostics may persist the native details and traces.
    if {$summary eq ""} {set summary $message}
    catch {puts "\u8DE8\u9875\u7B26\u53F7\uFF1A$summary"}
    if {$LogFile ne ""} {catch {::QuickLog::Write $LogFile $message $safe}}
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
        Log "Display font verification unavailable for $name: $message" "\u65E0\u6CD5\u6838\u5B9E $name \u7684\u663E\u793A\u5B57\u4F53\u3002$message" {WARN off-page font verification unavailable}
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
    if {![array size selected]} {error "\u8BF7\u9009\u4E2D\u8DE8\u9875\u7B26\u53F7\u672C\u4F53\uFF0C\u518D\u4F7F\u7528 [::QuickToolsHelp::Binding ::OrCADQuickTools::ToggleOffPage]\u3002\u4EC5\u9009\u4E2D\u7F51\u7EDC\u540D\u79F0\u65F6\u65E0\u6CD5\u5207\u6362\u65B9\u5411\u3002"}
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
        # Each replacement has been evaluated and verified. Register the
        # entire page once, while the journal can still undo a staging error.
        ::OqtSave::Stage [list $page]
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
        catch {Log "FAILED: $details" "\u5207\u6362\u5931\u8D25\u3002$message" {ERROR off-page replacement failed}}
        if {[llength $failures]} {
            Log "RESTORE FAILURES: $failures" "\u539F\u7B26\u53F7\u672A\u80FD\u5168\u90E8\u6062\u590D\uFF0C\u8BF7\u52FF\u4FDD\u5B58\u3002" {ERROR off-page rollback incomplete}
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
        Log "--- [clock format [clock seconds]] version=0.2.6 ---" "\u5F00\u59CB\u68C0\u67E5\u6240\u9009\u7B26\u53F7\u3002"
        Execute
    } message]
    set Busy 0
    if {$code} {
        if {[llength [info commands ::QuickPick::Cancel]]} {::QuickPick::Cancel}
        catch {Log "ERROR: $message\n$::errorInfo" "$message" {ERROR off-page toggle failed}}
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411 - [::QuickToolsHelp::Binding ::OrCADQuickTools::ToggleOffPage]" \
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
    variable LogFile [::OrCADQuickTools::TempPath OrCADWheelZoom.log]
    variable ControllerLogFile [::OrCADQuickTools::TempPath OrCADWheelZoom-controller.log]
    variable Preference [::OrCADQuickTools::PreferencePath wheel-zoom.enabled]
}

proc ::OrCADWheel::Log {message {safe ""}} {
    variable ControllerLogFile
    catch {::QuickLog::Write $ControllerLogFile $message $safe}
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
        Log "\u5DF2\u8FBE\u5230\u6BCF\u5206\u949F\u91CD\u8BD5\u4E0A\u9650\uFF0C\u4E0B\u6B21\u6062\u590D\u65F6\u95F4\u6233\u4E3A $NextRecovery\u3002\u539F\u56E0\uFF1A$reason" {WARN wheel recovery limit reached}
        return
    }
    incr Recoveries
    set NextRecovery [expr {$now + 10}]
    set Running 0; set Recovering 1; set HealthFailures 0
    Log "\u7B2C $Recoveries \u6B21\u5C1D\u8BD5\u6062\u590D\u9F20\u6807\u5BFC\u822A\u3002\u539F\u56E0\uFF1A$reason" {WARN wheel recovery requested}
    if {[catch {RequestStop} err]} {
        set Recovering 0
        Log "\u65E0\u6CD5\u8BF7\u6C42\u505C\u6B62\u8F85\u52A9\u7A0B\u5E8F\uFF0C\u5C06\u7EE7\u7EED\u91CD\u8BD5\u3002$err" {ERROR wheel stop request failed}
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
        Log "\u672A\u80FD\u786E\u8BA4\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u9000\u51FA\u3002$message" {ERROR wheel stop not confirmed}
        catch {puts "\u672A\u80FD\u786E\u8BA4\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u9000\u51FA\u3002$message"}
        if {!$Enabled || $StartNotify} {
            catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u9F20\u6807\u5BFC\u822A" \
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
                Log "\u65E0\u6CD5\u91CD\u65B0\u542F\u52A8\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u3002$message" {ERROR wheel restart failed}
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
    Log "\u9F20\u6807\u5BFC\u822A\u542F\u52A8\u5931\u8D25\u3002$message" {ERROR wheel startup failed}
    catch {::OrCADWheel::Disable}
    puts "\u9F20\u6807\u5BFC\u822A\u672A\u542F\u52A8\u3002$message\n\u65E5\u5FD7\uFF1A$ControllerLogFile"
    if {$notify} {
        catch {::QuickDialogs::Native tk_messageBox -icon error -type ok -title "\u9F20\u6807\u5BFC\u822A" \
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
            if {[catch {Remember 1} message]} {Log "\u65E0\u6CD5\u4FDD\u5B58\u9F20\u6807\u5BFC\u822A\u8BBE\u7F6E\u3002$message" {WARN wheel preference write failed}}
        }
        set ::OrCADWheel::StartNotify 0
        return
    }
    if {[string match "error:*" $status] || $status == "stopped" || $attempt >= 25} {
        if {$status == "" || $status == "starting"} {set status "\u8F85\u52A9\u7A0B\u5E8F\u542F\u52A8\u8D85\u65F6\u3002"}
        if {$status == "stopped"} {set status "\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u505C\u6B62\uFF08stopped\uFF09\u3002"}
        if {$Recovering} {
            set Recovering 0; set Running 0
            Log "\u6062\u590D\u9F20\u6807\u5BFC\u822A\u5931\u8D25\uFF0C\u7A0D\u540E\u91CD\u8BD5\u3002$status" {ERROR wheel recovery failed}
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
            Log "\u5199\u5165\u9F20\u6807\u5BFC\u822A\u72B6\u6001\u5931\u8D25 $WriteFailures \u6B21\uFF0C\u5C06\u7EE7\u7EED\u91CD\u8BD5\u3002$err" {WARN wheel state write failed}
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
        if {$HealthFailures == 1} {Log "\u8F85\u52A9\u7A0B\u5E8F\u72B6\u6001\u5F02\u5E38\uFF0C\u6B63\u5728\u590D\u67E5\u3002$err" {WARN wheel health check failed}}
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
    if {![llength [info commands ::QuickFindKey::Start]] || ![::QuickFindKey::Start $StateFile]} {
        exec [file join $Directory OrCADWheelZoom.exe] --run [pid] $StateFile &
    }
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
    if {[llength [info commands ::QuickFindKey::Start]]} {::QuickFindKey::Start}
    if {[llength [info commands ::QuickPalette::Visible]] && [::QuickPalette::Visible] &&
        (![llength [info commands ::QuickFindKey::ToolbarActive]] || ![::QuickFindKey::ToolbarActive])} {
        ::QuickPalette::StartWatch
    }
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
        Log $err {ERROR wheel toggle failed}
        ::QuickDialogs::Native tk_messageBox -icon error -type ok -title "\u9F20\u6807\u5BFC\u822A" -message "\u5207\u6362\u9F20\u6807\u5BFC\u822A\u65F6\u53D1\u751F\u9519\u8BEF\u3002\n$err"
        return
    }
    # Successful enable/disable is quiet; usage is available in Alt+F1.
}

proc ::OrCADWheel::AutoStart {} {
    variable Preference
    if {[file exists $Preference]} {
        if {[catch {set value [::OrCADWheel::ReadText $Preference]}] || $value == "0"} {
            if {[llength [info commands ::QuickFindKey::Start]]} {::QuickFindKey::Start}
            return
        }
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
    foreach {name value} {Enabled 1 Initialized 0 Registered 0 Pending {} Busy 0 LastSignature {} LastError {}
                          ConfigWindow .oqtPreviewFields ConfigDraft {} ConfigOriginal {}
                          ConfigCacheKey {} ConfigCacheRows {} ConfigError {}
                          ScanWindow .oqtPreviewScan ScanRows {} ScanFiltered {}
                          ScanScope design ScanParts 0 ScanQuery "" ScanShowSystem 0} {
        if {![info exists $name]} {variable $name $value}
    }
    unset name value
    variable Preference [::OrCADQuickTools::PreferencePath part-preview.enabled]
    variable FieldsPreference [::OrCADQuickTools::PreferencePath part-preview.fields]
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

proc ::PartPreview::ParseAliases {text} {
    set mapped [string map [list "\uFF0C" "," "\r\n" "," "\r" "," "\n" ","] $text]
    set result {}
    array set seen {}
    foreach token [split $mapped ,] {
        set item [string trim [Clean $token]]
        if {$item eq "" || [info exists seen($item)]} {continue}
        set seen($item) 1
        lappend result $item
    }
    return $result
}

proc ::PartPreview::DefaultConfig {} {
    set rows {}
    foreach field [Fields] {
        foreach {label aliases getter} $field break
        lappend rows [list 1 $label $aliases $getter]
    }
    return $rows
}

proc ::PartPreview::NormalizeConfig {rows} {
    set count [llength $rows]
    if {!$count} {error "\u8BF7\u81F3\u5C11\u4FDD\u7559\u4E00\u4E2A\u5C5E\u6027\u9879\u3002"}
    if {$count > 50} {error "\u5C5E\u6027\u9879\u6570\u91CF\u4E0D\u80FD\u8D85\u8FC7 50 \u4E2A\u3002"}
    set result {}
    set enabledCount 0
    array set seenLabels {}
    foreach row $rows {
        if {[llength $row] != 4} {error "\u5C5E\u6027\u914D\u7F6E\u683C\u5F0F\u65E0\u6548\u3002"}
        foreach {enabled label rawAliases getter} $row break
        if {$enabled ne "0" && $enabled ne "1"} {error "\u5C5E\u6027\u542F\u7528\u72B6\u6001\u65E0\u6548\u3002"}
        set label [string trim [Clean $label]]
        if {$label eq ""} {error "\u8BF7\u586B\u5199\u663E\u793A\u540D\u79F0\u3002"}
        if {[string length $label] > 64} {error "\u663E\u793A\u540D\u79F0\u957F\u5EA6\u4E0D\u80FD\u8D85\u8FC7 64 \u4E2A\u5B57\u7B26\u3002"}
        set key [string tolower $label]
        if {[info exists seenLabels($key)]} {error "\u663E\u793A\u540D\u79F0\u91CD\u590D\uFF1A$label"}
        set seenLabels($key) 1
        set aliases {}
        array unset seenAliases
        array set seenAliases {}
        foreach alias $rawAliases {
            set item [string trim [Clean $alias]]
            if {$item eq "" || [info exists seenAliases($item)]} {continue}
            if {[string length $item] > 128} {error "\u539F\u7406\u56FE\u5C5E\u6027\u540D\u957F\u5EA6\u4E0D\u80FD\u8D85\u8FC7 128 \u4E2A\u5B57\u7B26\u3002"}
            set seenAliases($item) 1
            lappend aliases $item
        }
        if {![llength $aliases]} {error "\u8BF7\u4E3A\u201C$label\u201D\u586B\u5199\u81F3\u5C11\u4E00\u4E2A\u539F\u7406\u56FE\u5C5E\u6027\u540D\u3002"}
        if {[llength $aliases] > 20} {error "\u201C$label\u201D\u7684\u5019\u9009\u5C5E\u6027\u540D\u4E0D\u80FD\u8D85\u8FC7 20 \u4E2A\u3002"}
        if {[lsearch -exact {{} GetReference GetPartValue} $getter] < 0} {
            error "\u5C5E\u6027\u8BFB\u53D6\u5668\u4E0D\u53D7\u652F\u6301\u3002"
        }
        if {$enabled eq "1"} {incr enabledCount}
        lappend result [list $enabled $label $aliases $getter]
    }
    if {!$enabledCount} {error "\u8BF7\u81F3\u5C11\u52FE\u9009\u4E00\u4E2A\u8981\u663E\u793A\u7684\u5C5E\u6027\u3002"}
    return $result
}

proc ::PartPreview::ReadConfigText {path} {
    set channel [open $path r]
    set failed [catch {
        fconfigure $channel -encoding utf-8 -translation lf
        set data [read $channel 65537]
        if {[string length $data] > 65536} {error "\u5C5E\u6027\u914D\u7F6E\u6587\u4EF6\u8FC7\u5927\u3002"}
    } reason]
    close $channel
    if {$failed} {error $reason}
    return $data
}

proc ::PartPreview::WriteConfigFile {path data} {
    if {$path eq ""} {error "\u627E\u4E0D\u5230\u53EF\u5199\u7684\u7528\u6237\u914D\u7F6E\u76EE\u5F55\u3002"}
    if {[file isdirectory $path]} {error "\u914D\u7F6E\u8DEF\u5F84\u5DF2\u88AB\u76EE\u5F55\u5360\u7528\u3002"}
    file mkdir [file dirname $path]
    set temp "$path.[pid]-[clock clicks].tmp"
    set channel [open $temp {WRONLY CREAT EXCL}]
    if {[catch {
        fconfigure $channel -encoding utf-8 -translation lf
        puts -nonewline $channel $data
        close $channel; set channel ""
        if {[ReadConfigText $temp] ne $data} {error "\u4FDD\u5B58\u540E\u6821\u9A8C\u5931\u8D25\u3002"}
        file rename -force $temp $path
    } reason]} {
        if {$channel ne ""} {catch {close $channel}}
        catch {file delete -- $temp}
        error $reason
    }
}

proc ::PartPreview::ConfigSnapshot {path} {
    if {$path eq ""} {error "\u627E\u4E0D\u5230\u7528\u6237\u914D\u7F6E\u76EE\u5F55\u3002"}
    if {![file exists $path]} {return [list absent]}
    if {![file isfile $path]} {error "\u5C5E\u6027\u914D\u7F6E\u6587\u4EF6\u8DEF\u5F84\u5F02\u5E38\u3002"}
    return [list exists [ReadConfigText $path]]
}

proc ::PartPreview::DecodeConfig {data} {
    if {[string length $data] > 65536} {error "\u5C5E\u6027\u914D\u7F6E\u6587\u4EF6\u8FC7\u5927\u3002"}
    if {[catch {llength $data} size] || $size != 2 || [lindex $data 0] ne "OrCADQuickTools-PreviewFields-1"} {
        error "\u65E0\u6548\u7684\u5C5E\u6027\u914D\u7F6E\u6587\u4EF6\u3002"
    }
    return [NormalizeConfig [lindex $data 1]]
}

proc ::PartPreview::ConfiguredRows {} {
    variable FieldsPreference; variable ConfigCacheKey; variable ConfigCacheRows; variable ConfigError
    if {$FieldsPreference eq "" || ![file exists $FieldsPreference]} {
        set ConfigCacheKey {}; set ConfigCacheRows {}; set ConfigError ""
        return [DefaultConfig]
    }
    if {[catch {set key [list $FieldsPreference [file mtime $FieldsPreference] [file size $FieldsPreference]]}]} {
        return [DefaultConfig]
    }
    if {$key eq $ConfigCacheKey && [llength $ConfigCacheRows]} {return $ConfigCacheRows}
    if {[catch {
        set rows [DecodeConfig [ReadConfigText $FieldsPreference]]
    } reason]} {
        if {$reason ne $ConfigError} {
            catch {puts "\u53C2\u6570\u9884\u89C8\u5C5E\u6027\u914D\u7F6E\u4E0D\u53EF\u7528\uFF0C\u5DF2\u56DE\u9000\u5230\u9ED8\u8BA4\u5B57\u6BB5\u3002$reason"}
            set ConfigError $reason
        }
        set ConfigCacheKey $key
        set ConfigCacheRows [DefaultConfig]
        return $ConfigCacheRows
    }
    set ConfigError ""
    set ConfigCacheKey $key
    set ConfigCacheRows $rows
    return $rows
}

proc ::PartPreview::ActiveFields {} {
    set fields {}
    foreach row [ConfiguredRows] {
        foreach {enabled label aliases getter} $row break
        if {$enabled eq "1"} {lappend fields [list $label $aliases $getter]}
    }
    return $fields
}

proc ::PartPreview::AllFields {} {
    set fields {}
    foreach row [ConfiguredRows] {
        foreach {enabled label aliases getter} $row break
        lappend fields [list $label $aliases $getter]
    }
    return $fields
}

proc ::PartPreview::InvalidateConfig {} {
    variable ConfigCacheKey; variable ConfigCacheRows; variable ConfigError; variable LastSignature
    set ConfigCacheKey {}; set ConfigCacheRows {}; set ConfigError ""; set LastSignature ""
}

proc ::PartPreview::SaveConfig {rows} {
    variable FieldsPreference
    set clean [NormalizeConfig $rows]
    if {$FieldsPreference eq ""} {error "\u627E\u4E0D\u5230\u53EF\u5199\u7684\u7528\u6237\u914D\u7F6E\u76EE\u5F55\u3002"}
    if {$clean eq [DefaultConfig]} {
        if {[file exists $FieldsPreference]} {file delete -- $FieldsPreference}
    } else {
        WriteConfigFile $FieldsPreference [list OrCADQuickTools-PreviewFields-1 $clean]
    }
    InvalidateConfig
    return $clean
}

proc ::PartPreview::ResetConfig {} {
    variable FieldsPreference
    if {$FieldsPreference ne "" && [file exists $FieldsPreference]} {
        file delete -- $FieldsPreference
    }
    InvalidateConfig
    return [DefaultConfig]
}

proc ::PartPreview::Display {} {
    variable LastSignature
    set identity [Identity]
    if {![llength $identity]} {set LastSignature ""; return}
    set object [lindex $identity 1]
    set lines {}
    foreach field [ActiveFields] {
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
    if {[info exists ::QuickPick::Busy] && $::QuickPick::Busy} {return 0}
    if {[info exists ::QuickPick::Tail] && [llength $::QuickPick::Tail] && $command eq "OnLButtonDown"} {return 1}
    if {[info exists ::QuickPick::Tool] && $::QuickPick::Tool ne ""} {
        return [expr {!$Busy && [lsearch -exact {OnLButtonDown OnLButtonUp SelectBlock Escape OnEscape OnCancel Cancel OnCancelMode} $command] >= 0}]
    }
    if {[info exists ::ReferenceCopy::Mode] && $::ReferenceCopy::Mode ne "off" &&
        ($command eq "OnLButtonDown" || $command eq "OnLButtonUp" || $command eq "SelectBlock")} {
        return [expr {!$Busy && !$::ReferenceCopy::Busy}]
    }
    return [expr {$Enabled && !$Busy && $command eq "OnLButtonUp"}]
}

proc ::PartPreview::OnCommand {command args} {
    variable Pending; variable Enabled; variable LastSignature
    if {![NeedsCallback $command]} {return}
    if {[info exists ::QuickPick::Tool] && $::QuickPick::Tool ne ""} {
        if {[catch {::QuickPick::OnCommand $command} message]} {
            ::QuickPick::Cancel
            ::OrCADQuickTools::Log "\u5DF2\u53D6\u6D88\u5DE5\u5177\u64CD\u4F5C\u3002$message"
        }
        set LastSignature ""
        return
    }
    if {[info exists ::QuickPick::Tail] && [::QuickPick::ConsumeTail $command]} {return}
    # Use the existing Capture listener even when click preview is disabled.
    if {[info exists ::ReferenceCopy::Mode] && $::ReferenceCopy::Mode ne "off"} {
        if {$Pending ne ""} {after cancel $Pending; set Pending ""}
        if {[::ReferenceCopy::OnCommand $command]} {set LastSignature ""; return}
        if {!$Enabled || $command ne "OnLButtonUp"} {return}
    }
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

proc ::PartPreview::OpenConfig {} {
    variable ConfigWindow; variable ConfigDraft; variable ConfigOriginal; variable FieldsPreference
    set w $ConfigWindow
    if {[winfo exists $w]} {wm deiconify $w; raise $w; return}
    if {[catch {set ConfigOriginal [ConfigSnapshot $FieldsPreference]} reason]} {
        set ConfigOriginal [list absent]
        set invalid 1
        set loadError $reason
    } else {
        set invalid 0; set loadError ""
        if {[lindex $ConfigOriginal 0] eq "absent"} {
            set ConfigDraft [DefaultConfig]
        } elseif {[catch {set ConfigDraft [DecodeConfig [lindex $ConfigOriginal 1]]} loadError]} {
            set invalid 1
            set ConfigDraft [DefaultConfig]
        }
    }
    ::QuickTable::Window $w "\u5668\u4EF6\u53C2\u6570\u9884\u89C8 \u00B7 \u5C5E\u6027\u914D\u7F6E"
    if {[info exists ::QuickKeys::Window] && [winfo exists $::QuickKeys::Window]} {
        wm transient $w $::QuickKeys::Window
    }
    pack [::QuickTable::Label $w.top.heading "\u52FE\u9009\u8981\u663E\u793A\u7684\u5C5E\u6027" 1] -side left
    pack [::QuickTable::Button $w.top.scan "\u4ECE\u539F\u7406\u56FE\u8BFB\u53D6" {::PartPreview::OpenScan auto} 1] -side left -padx {10 0}
    foreach {id name cmd} [list remove "\u5220\u9664" ::PartPreview::RemoveDraft \
        down "\u4E0B\u79FB" {::PartPreview::MoveDraft 1} \
        up "\u4E0A\u79FB" {::PartPreview::MoveDraft -1} \
        toggle "\u663E\u793A / \u9690\u85CF" {::PartPreview::MoveDraft 0}] {
        pack [::QuickTable::Button $w.top.$id $name $cmd] -side right -padx 3
    }
    pack [::QuickTable::Button $w.bar.reset "\u6062\u590D\u9ED8\u8BA4" ::PartPreview::ResetDraft] -side left
    pack [::QuickTable::Button $w.bar.save "\u4FDD\u5B58\u914D\u7F6E" ::PartPreview::CommitConfig 1] -side right
    pack [::QuickTable::Button $w.bar.cancel "\u53D6\u6D88" [list destroy $w]] -side right -padx 5

    frame $w.editor -bg #f4f8fc -padx 12 -pady 8
    label $w.editor.lbl1 -text "\u663E\u793A\u540D\u79F0" -font $::QuickTable::face -bg #f4f8fc -fg #17334f -anchor w
    entry $w.editor.label -font $::QuickTable::face -width 16 -relief solid -bd 1 -bg white -fg #17334f
    label $w.editor.lbl2 -text "\u539F\u7406\u56FE\u5C5E\u6027\u540D" -font $::QuickTable::face -bg #f4f8fc -fg #17334f -anchor w
    entry $w.editor.aliases -font $::QuickTable::face -relief solid -bd 1 -bg white -fg #17334f
    label $w.editor.hint -text "\u591A\u4E2A\u5019\u9009\u5C5E\u6027\u540D\u7528\u82F1\u6587\u9017\u53F7\u5206\u9694\uFF0C\u6309\u987A\u5E8F\u53D6\u7B2C\u4E00\u4E2A\u975E\u7A7A\u503C\u3002" \
        -font $::QuickTable::face -bg #f4f8fc -fg #455f77 -anchor w
    frame $w.editor.btns -bg #f4f8fc
    pack [::QuickTable::Button $w.editor.btns.add "\u65B0\u589E\u5C5E\u6027" ::PartPreview::AddDraftRow] -side right -padx 3
    pack [::QuickTable::Button $w.editor.btns.update "\u66F4\u65B0\u5F53\u524D\u9879" ::PartPreview::UpdateDraftRow] -side right -padx 3
    grid $w.editor.lbl1 -row 0 -column 0 -sticky w -padx {0 6} -pady 3
    grid $w.editor.label -row 0 -column 1 -sticky ew -padx {0 12} -pady 3
    grid $w.editor.lbl2 -row 0 -column 2 -sticky w -padx {0 6} -pady 3
    grid $w.editor.aliases -row 0 -column 3 -sticky ew -pady 3
    grid $w.editor.hint -row 1 -column 0 -columnspan 3 -sticky w -pady {4 0}
    grid $w.editor.btns -row 1 -column 3 -sticky e -pady {4 0}
    grid columnconfigure $w.editor 3 -weight 1
    pack $w.editor -side bottom -fill x -padx 10 -pady {4 0}

    set cols [list [list "\u663E\u793A" 7] [list "\u663E\u793A\u540D\u79F0" 16] \
        [list "\u539F\u7406\u56FE\u5C5E\u6027\u540D\uFF08\u6309\u4F18\u5148\u7EA7\uFF0C\u9017\u53F7\u5206\u9694\uFF09" 38 1]]
    pack [::QuickTable::Create $w.table $cols ::PartPreview::FlipDraft ::PartPreview::SelectDraft] -expand 1 -fill both
    ::QuickTable::CheckColumn $w.table "\u663E\u793A"
    bind $w.table.body <space> {::PartPreview::MoveDraft 0; break}
    bind $w.table.body <Alt-Up> {::PartPreview::MoveDraft -1; break}
    bind $w.table.body <Alt-Down> {::PartPreview::MoveDraft 1; break}
    PaintDraft 0
    if {$invalid} {
        ::QuickTable::Status $w "\u5C5E\u6027\u914D\u7F6E\u65E0\u6548\uFF0C\u5DF2\u663E\u793A\u9ED8\u8BA4\u5B57\u6BB5\u3002\u4FDD\u5B58\u5C06\u66FF\u6362\u539F\u6587\u4EF6\u3002$loadError" 1
    }
    ::QuickTable::Show $w 78 26 center 1
    focus $w.table.body
}

proc ::PartPreview::SelectDraft {i} {
    variable ConfigWindow; variable ConfigDraft
    set w $ConfigWindow
    if {![winfo exists $w.editor.label] || $i < 0 || $i >= [llength $ConfigDraft]} {return}
    foreach {enabled label aliases getter} [lindex $ConfigDraft $i] break
    $w.editor.label delete 0 end
    $w.editor.label insert 0 $label
    $w.editor.aliases delete 0 end
    $w.editor.aliases insert 0 [join $aliases ", "]
}

proc ::PartPreview::PaintDraft {at} {
    variable ConfigWindow; variable ConfigDraft
    set w $ConfigWindow
    set rows {}; set count 0
    foreach row $ConfigDraft {
        foreach {enabled label aliases getter} $row break
        incr count $enabled
        lappend rows [list [expr {$enabled ? "\u663E\u793A" : "\u9690\u85CF"}] $label [join $aliases ", "]]
    }
    if {$at >= [llength $ConfigDraft]} {set at [expr {[llength $ConfigDraft]-1}]}
    if {$at < 0} {set at 0}
    ::QuickTable::SetCheckRows $w.table $rows $at
    SelectDraft $at
    ::QuickTable::Status $w "\u5DF2\u542F\u7528 $count / [llength $rows] \u9879    \u4FDD\u5B58\u540E\u7ACB\u5373\u751F\u6548\uFF0C\u65E0\u9700\u91CD\u542F Capture\u3002"
}

proc ::PartPreview::FlipDraft {i} {
    variable ConfigDraft
    if {$i < 0 || $i >= [llength $ConfigDraft]} {return}
    lset ConfigDraft $i 0 [expr {![lindex $ConfigDraft $i 0]}]
    PaintDraft $i
}

proc ::PartPreview::MoveDraft {by} {
    variable ConfigWindow; variable ConfigDraft
    set i [::QuickTable::Index $ConfigWindow.table]
    if {!$by} {FlipDraft $i; return}
    set j [expr {$i+$by}]
    if {$i < 0 || $j < 0 || $j >= [llength $ConfigDraft]} {return}
    set tmp [lindex $ConfigDraft $i]
    lset ConfigDraft $i [lindex $ConfigDraft $j]
    lset ConfigDraft $j $tmp
    PaintDraft $j
}

proc ::PartPreview::RemoveDraft {} {
    variable ConfigWindow; variable ConfigDraft
    set w $ConfigWindow
    set i [::QuickTable::Index $w.table]
    if {$i < 0 || $i >= [llength $ConfigDraft]} {return}
    if {[llength $ConfigDraft] <= 1} {
        ::QuickTable::Status $w "\u8BF7\u81F3\u5C11\u4FDD\u7559\u4E00\u4E2A\u5C5E\u6027\u9879\u3002" 1
        return
    }
    set ConfigDraft [lreplace $ConfigDraft $i $i]
    PaintDraft $i
}

proc ::PartPreview::ReadEditorInput {} {
    variable ConfigWindow
    set w $ConfigWindow
    set label [string trim [Clean [$w.editor.label get]]]
    set aliases [ParseAliases [$w.editor.aliases get]]
    if {$label eq ""} {error "\u8BF7\u586B\u5199\u663E\u793A\u540D\u79F0\u3002"}
    if {![llength $aliases]} {error "\u8BF7\u81F3\u5C11\u586B\u5199\u4E00\u4E2A\u539F\u7406\u56FE\u5C5E\u6027\u540D\u3002"}
    return [list $label $aliases]
}

proc ::PartPreview::UpdateDraftRow {} {
    variable ConfigWindow; variable ConfigDraft
    set w $ConfigWindow
    set i [::QuickTable::Index $w.table]
    if {$i < 0 || $i >= [llength $ConfigDraft]} {return}
    if {[catch {
        foreach {label aliases} [ReadEditorInput] break
        set row [lindex $ConfigDraft $i]
        set updated [list [lindex $row 0] $label $aliases [lindex $row 3]]
        set candidate [lreplace $ConfigDraft $i $i $updated]
        # Validate row formatting and uniqueness without forcing an already-hidden draft on.
        set enabledCount 0
        foreach item $candidate {if {[lindex $item 0] eq "1"} {incr enabledCount}}
        if {$enabledCount} {
            set candidate [NormalizeConfig $candidate]
        } else {
            lset candidate $i 0 1
            NormalizeConfig $candidate
            lset candidate $i 0 0
        }
        set ConfigDraft $candidate
    } reason]} {
        ::QuickTable::Status $w $reason 1
        return
    }
    PaintDraft $i
}

proc ::PartPreview::AddDraftRow {} {
    variable ConfigWindow; variable ConfigDraft
    set w $ConfigWindow
    if {[catch {
        foreach {label aliases} [ReadEditorInput] break
        set candidate [linsert $ConfigDraft end [list 1 $label $aliases {}]]
        set ConfigDraft [NormalizeConfig $candidate]
    } reason]} {
        ::QuickTable::Status $w $reason 1
        return
    }
    PaintDraft [expr {[llength $ConfigDraft]-1}]
}

proc ::PartPreview::ResetDraft {} {
    variable ConfigDraft
    set ConfigDraft [DefaultConfig]
    PaintDraft 0
}

proc ::PartPreview::CommitConfig {} {
    variable ConfigWindow; variable ConfigDraft; variable ConfigOriginal; variable FieldsPreference
    set w $ConfigWindow
    if {[catch {
        NormalizeConfig $ConfigDraft
        if {[ConfigSnapshot $FieldsPreference] ne $ConfigOriginal} {
            error "\u5C5E\u6027\u914D\u7F6E\u5DF2\u5728\u522B\u5904\u53D8\u66F4\uFF0C\u8BF7\u5173\u95ED\u540E\u91CD\u65B0\u6253\u5F00\u3002"
        }
        SaveConfig $ConfigDraft
    } reason]} {
        ::QuickTable::Status $w $reason 1
        return
    }
    destroy $w
    if {[info exists ::QuickKeys::Window] && [winfo exists $::QuickKeys::Window.note.info]} {
        raise $::QuickKeys::Window
        focus $::QuickKeys::Window
        $::QuickKeys::Window.note.info configure -text "\u53C2\u6570\u9884\u89C8\u5C5E\u6027\u5DF2\u4FDD\u5B58\uFF0C\u5355\u51FB\u5668\u4EF6\u7ACB\u5373\u751F\u6548\u3002"
    }
}

proc ::PartPreview::IsSystemProperty {name} {
    set key [string tolower [string trim $name]]
    set sys {color graphic implementation {implementation path} {implementation type} name pingroup {power pins visible} primitive room {split part} {swap id} {source package} {source library}}
    return [expr {[lsearch -exact $sys $key] >= 0}]
}

proc ::PartPreview::SelectedParts {} {
    if {![llength [info commands IsSchematicViewActive]] || [catch {IsSchematicViewActive} active] || !$active} {
        return {}
    }
    if {[catch {GetSelectedObjects} objects]} {return {}}
    set placed 13
    if {[info exists ::DboBaseObject_PLACED_INSTANCE]} {set placed $::DboBaseObject_PLACED_INSTANCE}
    set parts {}
    array set seen {}
    foreach obj $objects {
        if {$obj eq "" || $obj eq "NULL" || [info exists seen($obj)]} {continue}
        if {![catch {DboBaseObject_GetObjectType $obj} type] && $type == $placed} {
            set seen($obj) 1
            lappend parts $obj
        }
    }
    return $parts
}

proc ::PartPreview::DesignParts {} {
    set design ""
    if {[llength [info commands ::DesignPinNetExport::Design]]} {
        set design [::DesignPinNetExport::Design]
    } elseif {[llength [info commands IsSchematicViewActive]] && ![catch {IsSchematicViewActive} active] && $active} {
        set page [GetActivePage]
        if {$page ne "" && $page ne "NULL"} {
            set lib [$page GetContainingLib]
            if {[llength [info commands DboLibToDboDesign]]} {
                set design [DboLibToDboDesign $lib]
            } else {
                set design $lib
            }
        }
    }
    if {($design eq "" || $design eq "NULL") && [llength [info commands GetActivePMDesign]]} {
        set design [GetActivePMDesign]
    }
    if {$design eq "" || $design eq "NULL"} {
        error "\u8BF7\u5148\u5728 Capture \u4E2D\u6253\u5F00\u539F\u7406\u56FE\u8BBE\u8BA1\uFF08.dsn\uFF09\u3002"
    }
    set placed 13
    if {[info exists ::DboBaseObject_PLACED_INSTANCE]} {set placed $::DboBaseObject_PLACED_INSTANCE}
    set parts {}
    array set seen {}
    foreach record [::QuickToolsDbo::SchematicPages $design] {
        foreach {schematic page} $record break
        foreach part [::QuickToolsDbo::Objects $page NewPartInstsIter NextPartInst delete_DboPagePartInstsIter] {
            if {$part eq "" || $part eq "NULL" || [info exists seen($part)]} {continue}
            if {![catch {DboBaseObject_GetObjectType $part} type] && $type == $placed} {
                set seen($part) 1
                lappend parts $part
            }
        }
    }
    return $parts
}

proc ::PartPreview::ScanProperties {{scope auto}} {
    foreach cmd {DboState DboTclHelper_sMakeCString DboTclHelper_sMakeDboValueType DboTclHelper_sMakeInt DboTclHelper_sGetConstCharPtr} {
        if {![llength [info commands $cmd]]} {
            error "\u8BF7\u5728 Capture \u4E2D\u6253\u5F00\u539F\u7406\u56FE\u540E\u4F7F\u7528\u6B64\u529F\u80FD\u3002"
        }
    }
    set resolved $scope
    set parts {}
    if {$scope eq "auto"} {
        set parts [SelectedParts]
        if {[llength $parts]} {
            set resolved selected
        } else {
            set parts [DesignParts]
            set resolved design
        }
    } elseif {$scope eq "selected"} {
        set parts [SelectedParts]
        if {![llength $parts]} {
            error "\u5F53\u524D\u672A\u9009\u4E2D\u5668\u4EF6\uFF0C\u8BF7\u5148\u9009\u4E2D\u5668\u4EF6\u6216\u5207\u6362\u4E3A\u201C\u626B\u63CF\u5168\u8BBE\u8BA1\u201D\u3002"
        }
    } elseif {$scope eq "design"} {
        set parts [DesignParts]
    } else {
        error "\u672A\u77E5\u7684\u626B\u63CF\u8303\u56F4\uFF1A$scope"
    }
    if {![llength $parts]} {
        error "\u5F53\u524D\u8BBE\u8BA1\u4E2D\u672A\u627E\u5230\u5DF2\u653E\u7F6E\u7684\u5668\u4EF6\u3002"
    }
    set propName ""
    set propVal ""
    set propType ""
    set editable ""
    array set names {}
    array set counts {}
    array set samples {}
    set code [catch {
        set propName [DboTclHelper_sMakeCString]
        set propVal [DboTclHelper_sMakeCString]
        set propType [DboTclHelper_sMakeDboValueType]
        set editable [DboTclHelper_sMakeInt]
        foreach part $parts {
            set iterStatus [DboState]
            set iter ""
            set iterCode [catch {
                set iter [$part NewEffectivePropsIter $iterStatus]
                if {![$iterStatus OK]} {set iter ""}
            } iterErr]
            catch {$iterStatus -delete}
            if {$iterCode || $iter eq "" || $iter eq "NULL"} {continue}
            array unset partSeen
            array set partSeen {}
            set nextErr [catch {
                set state [$iter NextEffectiveProp $propName $propVal $propType $editable]
                while {$state ne "" && $state ne "NULL"} {
                    set ok 0
                    catch {set ok [$state OK]}
                    catch {$state -delete}
                    if {!$ok} {break}
                    set rawName [string trim [Clean [DboTclHelper_sGetConstCharPtr $propName]]]
                    set rawVal [string trim [Clean [DboTclHelper_sGetConstCharPtr $propVal]]]
                    if {$rawName ne "" && $rawVal ne ""} {
                        set key [string tolower $rawName]
                        if {![info exists partSeen($key)]} {
                            set partSeen($key) 1
                            if {![info exists names($key)]} {
                                set names($key) $rawName
                                set counts($key) 0
                                set sample $rawVal
                                if {[string length $sample] > 64} {set sample "[string range $sample 0 60]..."}
                                set samples($key) $sample
                            }
                            incr counts($key)
                        }
                    }
                    set state [$iter NextEffectiveProp $propName $propVal $propType $editable]
                }
            } loopErr]
            catch {delete_DboEffectivePropsIter $iter}
        }
    } scanErr]
    FreeString $propName
    FreeString $propVal
    if {$propType ne "" && [llength [info commands DboTclHelper_sDeleteDboValueType]]} {
        catch {DboTclHelper_sDeleteDboValueType $propType}
    }
    if {$editable ne "" && [llength [info commands DboTclHelper_sDeleteInt]]} {
        catch {DboTclHelper_sDeleteInt $editable}
    }
    if {$code} {error $scanErr}
    set items {}
    foreach key [array names names] {
        set pName $names($key)
        lappend items [list $pName $counts($key) $samples($key) [IsSystemProperty $pName]]
    }
    return [list $resolved [llength $parts] $items]
}

proc ::PartPreview::CompareScanRows {a b} {
    set inA [lindex $a 5]
    set inB [lindex $b 5]
    if {$inA != $inB} {return [expr {$inA - $inB}]}
    set cA [lindex $a 2]
    set cB [lindex $b 2]
    if {$cA != $cB} {return [expr {$cB - $cA}]}
    return [string compare -nocase [lindex $a 1] [lindex $b 1]]
}

proc ::PartPreview::ConfiguredAliasSet {} {
    variable ConfigDraft
    array set setMap {}
    foreach row $ConfigDraft {
        foreach alias [lindex $row 2] {
            set setMap([string tolower [string trim $alias]]) 1
        }
    }
    return [array get setMap]
}

proc ::PartPreview::BuildScanRows {items} {
    array set configured [ConfiguredAliasSet]
    set rows {}
    foreach item $items {
        foreach {propName count sample isSystem} $item break
        set inConfig [info exists configured([string tolower $propName])]
        lappend rows [list 0 $propName $count $sample $isSystem $inConfig]
    }
    return [lsort -command ::PartPreview::CompareScanRows $rows]
}

proc ::PartPreview::ScanHeadingText {} {
    variable ScanScope; variable ScanParts
    if {$ScanScope eq "selected"} {
        return "\u6240\u9009\u5668\u4EF6\uFF08$ScanParts \u4E2A\uFF09"
    }
    return "\u5F53\u524D\u5168\u8BBE\u8BA1\uFF08$ScanParts \u4E2A\u5668\u4EF6\uFF09"
}

proc ::PartPreview::OnScanQuery {args} {
    variable ScanWindow
    if {[winfo exists $ScanWindow.table]} {PaintScan}
}

proc ::PartPreview::CleanupScan {path sw} {
    if {$path eq $sw} {
        catch {trace remove variable ::PartPreview::ScanQuery write ::PartPreview::OnScanQuery}
    }
}

proc ::PartPreview::OpenScan {{scope auto}} {
    variable ConfigWindow; variable ScanWindow; variable ScanRows; variable ScanScope
    variable ScanParts; variable ScanQuery; variable ScanShowSystem
    set oldCursor ""
    if {[winfo exists $ConfigWindow]} {
        catch {set oldCursor [$ConfigWindow cget -cursor]}
        catch {$ConfigWindow configure -cursor watch; update idletasks}
    }
    set failed [catch {set result [ScanProperties $scope]} reason]
    if {[winfo exists $ConfigWindow]} {
        catch {$ConfigWindow configure -cursor $oldCursor}
    }
    if {$failed} {
        if {[winfo exists $ConfigWindow]} {
            ::QuickTable::Status $ConfigWindow $reason 1
        } else {
            error $reason
        }
        return
    }
    foreach {ScanScope ScanParts items} $result break
    set ScanRows [BuildScanRows $items]
    set ScanQuery ""
    set ScanShowSystem 0
    set sw $ScanWindow
    catch {trace remove variable ::PartPreview::ScanQuery write ::PartPreview::OnScanQuery}
    ::QuickTable::Window $sw "\u4ECE\u539F\u7406\u56FE\u8BFB\u53D6\u5C5E\u6027"
    if {[winfo exists $ConfigWindow]} {wm transient $sw $ConfigWindow}
    bind $sw <Destroy> [list ::PartPreview::CleanupScan %W $sw]

    pack [::QuickTable::Label $sw.top.heading [ScanHeadingText] 1] -side left
    set switchText [expr {$ScanScope eq "selected" ? "\u626B\u63CF\u5168\u8BBE\u8BA1" : "\u626B\u63CF\u6240\u9009"}]
    pack [::QuickTable::Button $sw.top.sys "\u663E\u793A\u7CFB\u7EDF\u5C5E\u6027" ::PartPreview::ToggleSystemScan] -side right -padx 3
    pack [::QuickTable::Button $sw.top.scope $switchText ::PartPreview::SwitchScanScope] -side right -padx 3

    frame $sw.filter -bg #f4f8fc -padx 12 -pady 6
    label $sw.filter.lbl -text "\u7B5B\u9009" -font $::QuickTable::face -bg #f4f8fc -fg #17334f
    entry $sw.filter.entry -textvariable ::PartPreview::ScanQuery -font $::QuickTable::face -relief solid -bd 1 -bg white -fg #17334f
    pack $sw.filter.lbl -side left -padx {0 6}
    pack $sw.filter.entry -side left -fill x -expand 1 -padx {0 6}
    pack [::QuickTable::Button $sw.filter.clear "\u6E05\u7A7A" {set ::PartPreview::ScanQuery ""}] -side right
    pack $sw.filter -side top -fill x -padx 10 -pady {0 4}

    pack [::QuickTable::Button $sw.bar.append "\u8FFD\u52A0\u5230\u5F53\u524D\u9879\u522B\u540D" ::PartPreview::AppendScanAliases] -side left
    pack [::QuickTable::Button $sw.bar.add "\u6DFB\u52A0\u6240\u9009" ::PartPreview::CommitScan 1] -side right
    pack [::QuickTable::Button $sw.bar.cancel "\u53D6\u6D88" [list destroy $sw]] -side right -padx 5

    set cols [list [list "\u9009\u62E9" 6] [list "\u539F\u7406\u56FE\u5C5E\u6027\u540D" 22] \
        [list "\u975E\u7A7A\u6570" 10] [list "\u793A\u4F8B\u503C" 24 1] [list "\u72B6\u6001" 11]]
    pack [::QuickTable::Create $sw.table $cols ::PartPreview::FlipScan] -expand 1 -fill both
    ::QuickTable::CheckColumn $sw.table "\u9009\u62E9"
    bind $sw.table.body <space> {::PartPreview::FlipScan [::QuickTable::Index $::PartPreview::ScanWindow.table]; break}
    trace add variable ::PartPreview::ScanQuery write ::PartPreview::OnScanQuery
    PaintScan 0
    ::QuickTable::Show $sw 86 27 center 1
    focus $sw.filter.entry
}

proc ::PartPreview::SwitchScanScope {} {
    variable ScanScope
    set next [expr {$ScanScope eq "selected" ? "design" : "selected"}]
    Rescan $next
}

proc ::PartPreview::Rescan {scope} {
    variable ScanWindow; variable ScanRows; variable ScanScope; variable ScanParts
    set sw $ScanWindow
    if {![winfo exists $sw]} {return}
    set oldCursor ""
    catch {set oldCursor [$sw cget -cursor]}
    catch {$sw configure -cursor watch; update idletasks}
    set failed [catch {set result [ScanProperties $scope]} reason]
    catch {$sw configure -cursor $oldCursor}
    if {$failed} {
        ::QuickTable::Status $sw $reason 1
        return
    }
    foreach {ScanScope ScanParts items} $result break
    set ScanRows [BuildScanRows $items]
    $sw.top.heading configure -text [ScanHeadingText]
    $sw.top.scope configure -text [expr {$ScanScope eq "selected" ? "\u626B\u63CF\u5168\u8BBE\u8BA1" : "\u626B\u63CF\u6240\u9009"}]
    PaintScan 0
}

proc ::PartPreview::ToggleSystemScan {} {
    variable ScanWindow; variable ScanShowSystem
    set ScanShowSystem [expr {!$ScanShowSystem}]
    if {[winfo exists $ScanWindow.top.sys]} {
        $ScanWindow.top.sys configure -text [expr {$ScanShowSystem ? "\u9690\u85CF\u7CFB\u7EDF\u5C5E\u6027" : "\u663E\u793A\u7CFB\u7EDF\u5C5E\u6027"}]
    }
    PaintScan 0
}

proc ::PartPreview::PaintScan {{at -1}} {
    variable ScanWindow; variable ScanRows; variable ScanFiltered; variable ScanQuery
    variable ScanShowSystem; variable ScanParts
    set sw $ScanWindow
    if {![winfo exists $sw.table]} {return}
    if {$at < 0} {set at [::QuickTable::Index $sw.table]}
    set needle [string tolower [string trim $ScanQuery]]
    set ScanFiltered {}
    set tableRows {}
    set checkedTotal 0
    for {set i 0} {$i < [llength $ScanRows]} {incr i} {
        foreach {checked propName count sample isSystem inConfig} [lindex $ScanRows $i] break
        if {$checked} {incr checkedTotal}
        if {$isSystem && !$ScanShowSystem} {continue}
        if {$needle ne ""} {
            set hay "[string tolower $propName] [string tolower $sample]"
            if {[string first $needle $hay] < 0} {continue}
        }
        lappend ScanFiltered $i
        set statusText [expr {$inConfig ? "\u5DF2\u5728\u914D\u7F6E\u4E2D" : "\u672A\u6DFB\u52A0"}]
        lappend tableRows [list [expr {$checked ? "\u9009\u62E9" : ""}] $propName "$count / $ScanParts" $sample $statusText]
    }
    if {$at >= [llength $ScanFiltered]} {set at [expr {[llength $ScanFiltered]-1}]}
    if {$at < 0} {set at 0}
    ::QuickTable::SetCheckRows $sw.table $tableRows $at
    ::QuickTable::Status $sw "\u663E\u793A [llength $ScanFiltered] / [llength $ScanRows] \u4E2A\u5C5E\u6027    \u5DF2\u52FE\u9009 $checkedTotal \u9879\u3002"
}

proc ::PartPreview::FlipScan {visibleIndex} {
    variable ScanRows; variable ScanFiltered
    if {$visibleIndex < 0 || $visibleIndex >= [llength $ScanFiltered]} {return}
    set idx [lindex $ScanFiltered $visibleIndex]
    lset ScanRows $idx 0 [expr {![lindex $ScanRows $idx 0]}]
    PaintScan $visibleIndex
}

proc ::PartPreview::SelectedScanNames {} {
    variable ScanRows
    set names {}
    foreach row $ScanRows {
        if {[lindex $row 0]} {lappend names [lindex $row 1]}
    }
    return $names
}

proc ::PartPreview::CommitScan {} {
    variable ScanWindow; variable ConfigWindow; variable ConfigDraft
    set sw $ScanWindow
    set picked [SelectedScanNames]
    if {![llength $picked]} {
        ::QuickTable::Status $sw "\u8BF7\u5148\u52FE\u9009\u81F3\u5C11\u4E00\u4E2A\u8981\u6DFB\u52A0\u7684\u5C5E\u6027\u3002" 1
        return
    }
    array set existingLabels {}
    foreach row $ConfigDraft {
        set existingLabels([string tolower [string trim [lindex $row 1]]]) 1
    }
    set added 0; set skipped 0; set limitHit 0
    foreach propName $picked {
        if {[llength $ConfigDraft] >= 50} {set limitHit 1; break}
        set key [string tolower [string trim $propName]]
        if {[info exists existingLabels($key)]} {incr skipped; continue}
        set existingLabels($key) 1
        lappend ConfigDraft [list 1 $propName [list $propName] {}]
        incr added
    }
    destroy $sw
    if {[winfo exists $ConfigWindow]} {
        set target [expr {[llength $ConfigDraft]-1}]
        PaintDraft $target
        set msg "\u5DF2\u6DFB\u52A0 $added \u4E2A\u5C5E\u6027"
        if {$skipped} {append msg "\uFF0C\u8DF3\u8FC7 $skipped \u4E2A\u540C\u540D\u9879"}
        if {$limitHit} {append msg "\uFF08\u5DF2\u8FBE 50 \u9879\u4E0A\u9650\uFF09"}
        append msg "\u3002\u8BF7\u70B9\u51FB\u201C\u4FDD\u5B58\u914D\u7F6E\u201D\u4F7F\u5176\u751F\u6548\u3002"
        ::QuickTable::Status $ConfigWindow $msg [expr {$added == 0}]
        raise $ConfigWindow
    }
}

proc ::PartPreview::AppendScanAliases {} {
    variable ScanWindow; variable ConfigWindow; variable ConfigDraft
    set sw $ScanWindow
    set picked [SelectedScanNames]
    if {![llength $picked]} {
        ::QuickTable::Status $sw "\u8BF7\u5148\u52FE\u9009\u81F3\u5C11\u4E00\u4E2A\u8981\u8FFD\u52A0\u7684\u5C5E\u6027\u3002" 1
        return
    }
    if {![winfo exists $ConfigWindow.table]} {destroy $sw; return}
    set i [::QuickTable::Index $ConfigWindow.table]
    if {$i < 0 || $i >= [llength $ConfigDraft]} {
        ::QuickTable::Status $sw "\u8BF7\u5148\u5728\u5C5E\u6027\u914D\u7F6E\u7A97\u53E3\u4E2D\u9009\u4E2D\u4E00\u884C\u3002" 1
        return
    }
    set row [lindex $ConfigDraft $i]
    set label [lindex $row 1]
    set aliases [lindex $row 2]
    array set seen {}
    foreach a $aliases {set seen([string trim $a]) 1}
    set added 0
    foreach propName $picked {
        set item [string trim [Clean $propName]]
        if {$item eq "" || [info exists seen($item)]} {continue}
        if {[llength $aliases] >= 20} {break}
        set seen($item) 1
        lappend aliases $item
        incr added
    }
    set updated [list [lindex $row 0] $label $aliases [lindex $row 3]]
    set candidate [lreplace $ConfigDraft $i $i $updated]
    if {[catch {
        set enabledCount 0
        foreach r $candidate {if {[lindex $r 0] eq "1"} {incr enabledCount}}
        if {$enabledCount} {
            NormalizeConfig $candidate
        } else {
            set check $candidate
            lset check $i 0 1
            NormalizeConfig $check
        }
    } reason]} {
        ::QuickTable::Status $sw $reason 1
        return
    }
    set ConfigDraft $candidate
    destroy $sw
    PaintDraft $i
    ::QuickTable::Status $ConfigWindow "\u5DF2\u5411\u201C$label\u201D\u8FFD\u52A0 $added \u4E2A\u5019\u9009\u5C5E\u6027\u540D\u3002\u8BF7\u70B9\u51FB\u201C\u4FDD\u5B58\u914D\u7F6E\u201D\u4F7F\u5176\u751F\u6548\u3002" [expr {$added == 0}]
    raise $ConfigWindow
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
    set sortedPages [lsort -dictionary -index 0 $pages]
    set totalPages [llength $sortedPages]
    foreach pageRecord $sortedPages {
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
        puts "\u5168\u8BBE\u8BA1\u5F15\u811A-\u7F51\u7EDC\u8868\uFF1A\u6B63\u5728\u8BFB\u53D6\u7B2C $stats(pages)/$totalPages \u9875\uFF08$pageName\uFF09\uFF0C\u7D2F\u8BA1 $stats(parts) \u4E2A\u5668\u4EF6\u5355\u5143\u3001$stats(pins) \u4E2A\u5F15\u811A\u3002"
        catch {update idletasks}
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
    return [::QuickDialogs::Native tk_getSaveFile -title $Title -initialdir $directory -initialfile $initial \
        -defaultextension .xlsx -filetypes [list [list "Excel \u5DE5\u4F5C\u7C3F" .xlsx] [list "\u6240\u6709\u6587\u4EF6" *]]]
}
proc ::DesignPinNetExport::Run {args} {
    if {[llength [info commands ::QuickPick::Interrupt]]} {::QuickPick::Interrupt}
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
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $Title -message "\u5BFC\u51FA\u5931\u8D25\u3002\n\n$message"}
    } elseif {$output eq ""} {
        puts "\u5DF2\u53D6\u6D88\u5BFC\u51FA\u5168\u8BBE\u8BA1\u5F15\u811A-\u7F51\u7EDC\u8868\u3002"
    } else {
        puts "\u5168\u8BBE\u8BA1\u5F15\u811A-\u7F51\u7EDC\u8868\u5BFC\u51FA\u5B8C\u6210\uFF1A\u5171 $stats(pages) \u9875\u3001$stats(parts) \u4E2A\u5668\u4EF6\u5355\u5143\u3001$stats(pins) \u4E2A\u5F15\u811A\u3002\u65E0\u5F15\u811A\u5355\u5143 $stats(noPins) \u4E2A\uFF0C\u8DF3\u8FC7\u5176\u4ED6\u5BF9\u8C61 $stats(skipped) \u4E2A\u3002\u6587\u4EF6\uFF1A$output"
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title $Title \
            -message "\u5BFC\u51FA\u5B8C\u6210\u3002\n\n\u9875\u6570\uFF1A$stats(pages)\n\u5668\u4EF6\u5355\u5143\uFF1A$stats(parts)\n\u5F15\u811A\u6570\uFF1A$stats(pins)\n\u65E0\u5F15\u811A\u7684\u5355\u5143\uFF08\u672A\u5199\u5165\u8868\u683C\uFF09\uFF1A$stats(noPins)\n\u8DF3\u8FC7\u7684\u5176\u4ED6\u5BF9\u8C61\uFF1A$stats(skipped)\n\n\u6587\u4EF6\uFF1A$output"}
    }
}
# END MODULE: 06 ALL-DESIGN PIN-NET EXPORT

# ============================================================================
# BEGIN MODULE: 07 SCHEMATIC NET NAVIGATOR
# Development source: src/OrCADNetNavigator.tcl
# ============================================================================
# Only follow actual DboSchematicNet membership. A label is never a join key.
namespace eval ::NetNavigator {
    variable window .orcadNetNavigator
    variable owned 0
    variable current
    variable results
    variable filter all
    variable lastGeometry ""
    variable currentArea ""
    variable index -1
    variable recent
    if {![info exists recent]} {set recent {}}
    variable search ""
    variable timer ""
    variable busy 0
}
proc ::NetNavigator::Kind {object} {
    set type [DboBaseObject_GetObjectType $object]
    set wire 20; set off 38
    if {[info exists ::DboBaseObject_WIRE_SCALAR]} {set wire $::DboBaseObject_WIRE_SCALAR}
    if {[info exists ::DboBaseObject_OFF_PAGE_CONNECTOR]} {set off $::DboBaseObject_OFF_PAGE_CONNECTOR}
    if {$type == $wire} {return wire}
    if {$type == $off} {return off}
    if {[info exists ::DboBaseObject_PORT_INSTANCE_SCALAR] &&
        $type == $::DboBaseObject_PORT_INSTANCE_SCALAR} {return pin}
    return ""
}
proc ::NetNavigator::Selection {} {
    if {![IsSchematicViewActive]} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u7ED8\u56FE\u533A\u3002"}
    set list [GetSelectedObjects]
    if {[llength $list]!=1 || [Kind [lindex $list 0]] eq ""} {
        error "\u8BF7\u9009\u62E9\u4E00\u6839\u5BFC\u7EBF\u3001\u4E00\u4E2A\u8DE8\u9875\u7B26\u672C\u4F53\u6216\u4E00\u4E2A\u53EF\u8BC6\u522B\u7684\u5355\u7EBF\u5F15\u811A\u3002"
    }
    return [lindex $list 0]
}
proc ::NetNavigator::Enabler {args} {return [expr {![catch {Selection}]}]}
proc ::NetNavigator::PageNumber {page} {
    set state [DboState]
    set failed [catch {::PageReferenceFix::GetCurrentPageNumber $page $state} number]
    catch {$state -delete}
    if {$failed || $number == 0} {return "-"}
    return $number
}
# Read connected pins from their owning parts. Never ask a flattened proxy
# net to construct a page-pin iterator. A local cache lives for one query.
namespace eval ::QuickNetData {}
proc ::QuickNetData::Optional {object method} {
    set state [DboState]
    set failed [catch {
        set item [$object $method $state]
        if {![::QuickToolsDbo::Null $item] || (![$state Succeeded] && [$state Code]!=1021 && [$state Code]!=1043)} {
            ::QuickToolsDbo::Check $state $method
        }
    } why]
    catch {$state -delete}
    if {$failed} {error $why}
    return $item
}
proc ::QuickNetData::Net {pin} {
    set net [Optional $pin GetNet]
    if {![::QuickToolsDbo::Null $net]} {return $net}
    set wire [Optional $pin GetWire]
    if {[::QuickToolsDbo::Null $wire]} {return ""}
    set net [::QuickToolsDbo::Read $wire GetNet]
    if {[::QuickToolsDbo::Null $net]} {error "\u5F15\u811A\u8FDE\u63A5\u7684\u5BFC\u7EBF\u6CA1\u6709\u53EF\u8BFB\u7F51\u7EDC\u3002"}
    return $net
}
proc ::QuickNetData::Page {page cacheName {byGroup 0}} {
    upvar 1 $cacheName cache
    if {[info exists cache(page,$page)]} {return}
    foreach part [::QuickParts::Parts $page] {
        foreach pin [::QuickToolsDbo::Objects $part NewPinsIter NextPin delete_DboPartInstPinsIter] {
            set net [Net $pin]
            if {[::QuickToolsDbo::Null $net]} {continue}
            set key $net
            if {$byGroup} {
                set key [$net GetSchematicNet]
                if {[::QuickToolsDbo::Null $key]} {error "\u65E0\u6CD5\u6838\u5B9E\u5DF2\u8FDE\u63A5\u5F15\u811A\u6240\u5728\u7684\u539F\u7406\u56FE\u7F51\u7EDC\u3002"}
            }
            lappend cache(pins,$key) $pin
        }
    }
    set cache(page,$page) 1
}
proc ::QuickNetData::LocalPins {net cacheName} {
    upvar 1 $cacheName cache
    Page [$net GetOwner] cache
    if {[info exists cache(pins,$net)]} {return $cache(pins,$net)}
    return {}
}
proc ::NetNavigator::Rows {net {cacheName ""}} {
    if {$cacheName ne ""} {upvar 1 $cacheName localIndex}
    set page [$net GetOwner]
    set pageName [::QuickToolsDbo::String $page GetName]
    set number [PageNumber $page]
    set rows {}
    foreach pin [::QuickNetData::LocalPins $net localIndex] {
        set part [$pin GetOwner]
        set ref [::PageReferenceFix::GetReference $part]
        if {$ref eq ""} {set ref "\u672A\u6807\u6CE8"}
        set pinNo [::QuickToolsDbo::String $pin GetPinNumber]
        set pinName [::QuickToolsDbo::String $pin GetPinName]
        set pinId ""
        catch {set pinId [::QuickToolsDbo::Read $pin GetId]}
        lappend rows [list $number $pageName $ref $pinNo $pinName [::QuickToolsDbo::Read $part GetId] pins $pinId]
    }
    set connectors [::QuickToolsDbo::Objects $net NewOffPageConnectorsIter NextOffPageConnector delete_DboNetOffPageConnectorsIter]
    foreach connector $connectors {
        set name [::QuickToolsDbo::String $connector GetName]
        lappend rows [list $number $pageName "\u8DE8\u9875\u7B26" "-" $name [::QuickToolsDbo::Read $connector GetId] network]
    }
    if {![llength $connectors]} {
        set wires [::QuickToolsDbo::Objects $net NewWiresIter NextWire delete_DboNetWiresIter]
        if {[llength $wires]} {
            set id [::QuickToolsDbo::Read [lindex $wires 0] GetId]
            lappend rows [list $number $pageName "\u5BFC\u7EBF" "-" [::QuickToolsDbo::String $net GetNetName] $id network]
        }
    }
    return $rows
}
# Validate every anchor using fresh host objects, including history lookups.
proc ::NetNavigator::Query {object {kind wire}} {
    if {[catch {::QuickToolsDbo::Read $object GetNet} source] || [::QuickToolsDbo::Null $source]} {
        error "\u65E0\u6CD5\u8BFB\u53D6\u8BE5\u5BF9\u8C61\u7684\u7F51\u7EDC\uFF0C\u8BF7\u68C0\u67E5\u8FDE\u63A5\u6216\u9009\u62E9\u76F8\u8FDE\u7684\u5BFC\u7EBF\u3002"
    }
    set group [$source GetSchematicNet]
    if {[::QuickToolsDbo::Null $group]} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u7F51\u7EDC\u3002"}
    set name [::QuickToolsDbo::String $source GetNetName]
    set page [$source GetOwner]
    set schematic [::QuickToolsDbo::String [$page GetOwner] GetName]
    set pageName [::QuickToolsDbo::String $page GetName]
    set id [::QuickToolsDbo::Read $object GetId]
    set partId ""; set pinNo ""; set pinName ""; set groupId ""
    if {$kind eq "pin"} {
        set partId [::QuickToolsDbo::Read [$object GetOwner] GetId]
        set pinNo [::QuickToolsDbo::String $object GetPinNumber]
        set pinName [::QuickToolsDbo::String $object GetPinName]
    }
    catch {set groupId [::QuickToolsDbo::Read $group GetId]}
    set origin [list [$page GetContainingLib] $schematic $pageName $id $name $kind $partId $pinNo $pinName $groupId]
    set rows {}
    foreach net [::QuickToolsDbo::Objects $group NewNetsIter NextNet delete_DboSchematicNetNetsIter] {
        foreach row [Rows $net pinCache] {
            if {![info exists seen($row)]} {set seen($row) 1; lappend rows $row}
        }
    }
    if {![llength $rows]} {error "\u5F53\u524D\u539F\u7406\u56FE\u4E2D\u672A\u627E\u5230\u53EF\u5B9A\u4F4D\u7684\u8FDE\u63A5\u70B9\u3002"}
    foreach field {3 2 1 0} {set rows [lsort -dictionary -index $field $rows]}
    return [list $origin $rows]
}
proc ::NetNavigator::ById {page method id} {
    set state [DboState]
    set failed [catch {
        set object [$page $method $id $state]
        ::QuickToolsDbo::Check $state $method
    } reason]
    catch {$state -delete}
    if {$failed || [::QuickToolsDbo::Null $object]} {error "\u539F\u5BF9\u8C61\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u3002"}
    return $object
}
proc ::NetNavigator::Reload {origin} {
    foreach {lib schematic sourceName id name kind partId pinNo pinName} $origin break
    set active [GetActivePage]
    if {[::QuickToolsDbo::Null $active] || [$active GetContainingLib] ne $lib} {
        error "\u8BF7\u8FD4\u56DE\u539F\u8BBE\u8BA1\uFF0C\u6216\u91CD\u65B0\u6253\u5F00\u7F51\u7EDC\u5BFC\u822A\u3002"
    }
    set design [::QuickParts::Design $active]
    set source ""
    foreach pair [::QuickToolsDbo::SchematicPages $design] {
        foreach {sch page} $pair break
        if {[::QuickToolsDbo::String $page GetName] eq $sourceName &&
            [::QuickToolsDbo::String $sch GetName] eq $schematic} {
            set source $page
            break
        }
    }
    if {$source eq ""} {error "\u539F\u9875\u9762\u5DF2\u66F4\u6539\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u7F51\u7EDC\u3002"}
    set object ""
    switch -- $kind {
        wire {set object [ById $source GetWire $id]}
        off {set object [$source GetOffPageConnectorFromID $id]}
        pin {
            set part [ById $source GetPartInst $partId]
            foreach pin [::QuickToolsDbo::Objects $part NewPinsIter NextPin delete_DboPartInstPinsIter] {
                if {[::QuickToolsDbo::Read $pin GetId] eq $id &&
                    [::QuickToolsDbo::String $pin GetPinNumber] eq $pinNo &&
                    [::QuickToolsDbo::String $pin GetPinName] eq $pinName} {set object $pin; break}
            }
        }
    }
    if {[::QuickToolsDbo::Null $object]} {error "\u7F51\u7EDC\u8D77\u70B9\u4E0D\u5B58\u5728\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u3002"}
    set latest [Query $object $kind]
    if {[lindex $latest 0] ne $origin} {error "\u7F51\u7EDC\u8D77\u70B9\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u3002"}
    return $latest
}
proc ::NetNavigator::Resolve {origin row} {
    if {[lsearch -exact [lindex [Reload $origin] 1] $row]<0} {
        error "\u8FDE\u63A5\u4FE1\u606F\u5DF2\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u7F51\u7EDC\u5237\u65B0\u3002"
    }
}
proc ::NetNavigator::TryPin {row} {
    if {[lindex $row 6] ne "pins" || [lindex $row 7] eq "" ||
        ![info exists ::DboBaseObject_PORT_INSTANCE_SCALAR]} {return 0}
    # Some Capture builds resolve a pin ID to its part, or to nothing.
    # Require the pin and its owner to match before reporting an exact hit.
    if {[catch {
        ::QuickParts::ApplyIds [list [lindex $row 7]]
        set selected [lindex [GetSelectedObjects] 0]
        set okay [expr {[Kind $selected] eq "pin" &&
            [::QuickToolsDbo::Read [$selected GetOwner] GetId] eq [lindex $row 5] &&
            [::QuickToolsDbo::String $selected GetPinNumber] eq [lindex $row 3] &&
            [::QuickToolsDbo::String $selected GetPinName] eq [lindex $row 4]}]
    }]} {return 0}
    return $okay
}
proc ::NetNavigator::Navigate {origin row} {
    Resolve $origin $row
    set schematic [lindex $origin 1]
    set pageName [lindex $row 1]
    set key [list $schematic $pageName]
    if {[::QuickParts::PageKey [GetActivePage]] ne $key} {OPage $schematic $pageName}
    set active [GetActivePage]
    if {[::QuickToolsDbo::Null $active] || [$active GetContainingLib] ne [lindex $origin 0] ||
        [::QuickParts::PageKey $active] ne $key} {error "\u672A\u80FD\u6FC0\u6D3B\u76EE\u6807\u9875\u9762 $pageName\u3002"}
    ::QuickPick::Interrupt
    ::ReferenceCopy::CancelPending
    set old [::QuickParts::Ids]
    set result "\u5DF2\u5B9A\u4F4D\u5230 $pageName  [lindex $row 2]"
    if {[catch {
        if {[TryPin $row]} {
            append result " \u00B7 \u5F15\u811A [lindex $row 3]  [lindex $row 4]"
        } else {
            ::QuickParts::ApplyIds [list [lindex $row 5]]
            if {[lindex $row 6] eq "pins"} {append result "\uFF08\u5DF2\u9009\u5668\u4EF6\uFF0C\u76EE\u6807\u5F15\u811A [lindex $row 3]\uFF09"}
        }
    } reason]} {
        if {[catch {::QuickParts::ApplyIds $old}]} {append reason " \u539F\u9009\u533A\u672A\u80FD\u5B8C\u6574\u6062\u590D\u3002"}
        error $reason
    }
    if {[catch {ZoomSelection}]} {append result " \u00B7 \u81EA\u52A8\u7F29\u653E\u4E0D\u53EF\u7528"}
    return $result
}
proc ::NetNavigator::AdoptionEnabled {} {
    if {[info exists ::env(ORCAD_CAPTCL_ADOPT_CHILD)] &&
        [lsearch -exact {false 0} [string tolower $::env(ORCAD_CAPTCL_ADOPT_CHILD)]] >= 0} {return 0}
    return 1
}

proc ::NetNavigator::OwnerResult {channel w id {ownerVariable ::NetNavigator::owned} {kind navigator}} {
    upvar #0 $ownerVariable owned
    catch {read $channel}
    if {![eof $channel]} {return}
    fileevent $channel readable {}
    fconfigure $channel -blocking 1
    set failed [catch {close $channel} message]
    if {![winfo exists $w] || [winfo id $w] ne $id} {return}
    set owned [expr {!$failed}]
    if {$kind ne "navigator"} {
        set label [expr {$kind eq "finder" ? "Find" : "NetReview"}]
        catch {::QuickToolbar::Trace "$label owner verified=$owned by helper"}
    } elseif {$failed} {
        puts "\u7F51\u7EDC\u5BFC\u822A\u672A\u80FD\u786E\u8BA4\u7A97\u53E3\u5DF2\u5173\u8054\u5230 Capture\u3002$message"
    }
}

proc ::NetNavigator::Attach {w {ownerVariable ::NetNavigator::owned} {kind navigator}} {
    upvar #0 $ownerVariable owned
    set owned 0
    if {![AdoptionEnabled]} {return}
    switch -- $kind {
        navigator {set command --own-navigator}
        finder {set command --own-finder; set label Find}
        netreview {set command --own-net-review; set label NetReview}
        default {error "Unknown Capture popup type"}
    }
    if {[llength [info commands ::SetAppWindowAsParent]] && [llength [info commands ::GetParent]]} {
        if {[catch {
            set frame [::GetParent [winfo id $w]]
            if {$frame == 0} {error "\u627E\u4E0D\u5230\u5BFC\u822A\u7A97\u53E3\u7684\u5916\u6846\u3002"}
            ::SetAppWindowAsParent $frame
            set owner [::GetParent $frame]
            set owned [expr {$owner ne "" && $owner != 0}]
        } message] && $kind eq "navigator"} {puts "\u7F51\u7EDC\u5BFC\u822A\u65E0\u6CD5\u901A\u8FC7 Capture \u5173\u8054\u7A97\u53E3\uFF0C\u5C06\u5C1D\u8BD5\u4F7F\u7528\u8F85\u52A9\u7A0B\u5E8F\u3002$message"}
    }
    if {$owned} {
        if {$kind ne "navigator"} {catch {::QuickToolbar::Trace "$label owner verified=1 by Capture"}}
        return
    }
    # Let the UI pump messages while Windows establishes the owner relationship.
    set helper [file join $::OrCADWheel::Directory OrCADWheelZoom.exe]
    set id [winfo id $w]
    if {[catch {
        set channel [open [linsert [list $helper $command [pid] [expr {wide($id)}]] 0 |] r]
        fconfigure $channel -blocking 0
        fileevent $channel readable [list ::NetNavigator::OwnerResult $channel $w $id $ownerVariable $kind]
    } message]} {
        if {$kind ne "navigator"} {
            catch {::QuickToolbar::Trace "$label owner helper unavailable"}
            return
        }
        puts "\u7F51\u7EDC\u5BFC\u822A\u65E0\u6CD5\u5C06\u7A97\u53E3\u5173\u8054\u5230 Capture\u3002$message"
    }
}

proc ::NetNavigator::RaiseAfterJump {w id} {
    if {[winfo exists $w] && [winfo id $w] eq $id && [wm state $w] eq "normal"} {
        raise $w
    }
}

# Type and search filters work together. Match every literal token.
proc ::NetNavigator::FilterRows {rows mode {query ""}} {
    set query [string tolower [string trim $query]]
    if {$mode eq "all" && $query eq ""} {return $rows}
    set terms [regexp -all -inline {\S+} $query]
    set matches {}
    foreach row $rows {
        if {$mode ne "all" && [lindex $row 6] ne $mode} {continue}
        if {[llength $terms]} {
            set fields [string tolower [join [lrange $row 0 4] " "]]
            set match 1
            foreach term $terms {if {[string first $term $fields]<0} {set match 0; break}}
            if {!$match} {continue}
        }
        lappend matches $row
    }
    return $matches
}
proc ::NetNavigator::Stats {rows} {
    set refs {}; set pins 0
    foreach row $rows {
        set pages([lindex $row 1]) 1
        if {[lindex $row 6] ne "pins"} {continue}
        incr pins
        set ref [lindex $row 2]
        set key [string toupper $ref]
        if {$key eq "" || $key eq "\u672A\u6807\u6CE8" || [string first "?" $key]>=0} {continue}
        if {![info exists seen($key)]} {lappend refs $ref; set seen($key) 1}
    }
    return [list [array size pages] $pins [lsort -dictionary $refs]]
}
proc ::NetNavigator::Remember {origin} {
    variable recent
    set updated [list $origin]
    foreach prior $recent {
        if {[lindex $prior 0] ne [lindex $origin 0] || $prior eq $origin} {continue}
        if {[lindex $origin 9] ne "" && [lindex $origin 9] ne "0" &&
            [lindex $prior 1] eq [lindex $origin 1] && [lindex $prior 9] eq [lindex $origin 9]} {continue}
        lappend updated $prior
        if {[llength $updated]>=10} {break}
    }
    set recent $updated
}
proc ::NetNavigator::Popup {w} {
    tk_popup $w.menu [winfo rootx $w] [expr {[winfo rooty $w]+[winfo height $w]}]
}
proc ::NetNavigator::History {} {
    variable window; variable recent
    set m $window.top.head.recent.menu
    $m delete 0 end
    foreach origin $recent {
        set name [::QuickTable::Clean "[lindex $origin 4]    \u00B7    [lindex $origin 1] / [lindex $origin 2]"]
        $m add command -label $name -command [list ::NetNavigator::Recall $origin]
    }
    $m add separator
    $m add command -label "\u6E05\u7A7A\u6700\u8FD1\u8BB0\u5F55" -command ::NetNavigator::Forget
}
proc ::NetNavigator::Forget {} {
    variable recent; variable window
    set recent {}
    if {[winfo exists $window]} {History}
}
proc ::NetNavigator::Recall {origin} {
    variable window
    if {[catch {Display [Reload $origin]} reason]} {::QuickTable::Status $window $reason 1}
}
proc ::NetNavigator::Copy {what} {
    variable results; variable window
    if {$what eq "all"} {
        set refs [lindex [Stats [lindex $results 1]] 2]
        if {![llength $refs]} {::QuickTable::Status $window "\u5F53\u524D\u7F51\u7EDC\u6CA1\u6709\u5DF2\u6807\u6CE8\u7684\u5668\u4EF6\u4F4D\u53F7\u3002" 1; return}
        set text [join $refs ", "]; set hint "\u5DF2\u590D\u5236\u5168\u7F51 [llength $refs] \u4E2A\u4F4D\u53F7\u3002"
    } else {set text [lindex $results 0 4]; set hint "\u5DF2\u590D\u5236\u7F51\u7EDC\u540D\u3002"}
    if {$text eq ""} {::QuickTable::Status $window "\u8BE5\u7F51\u7EDC\u6CA1\u6709\u540D\u79F0\u3002" 1; return}
    if {[catch {::ReferenceCopy::CopyText $text} reason]} {
        ::QuickTable::Status $window $reason 1
    } else {::QuickTable::Status $window $hint}
}
proc ::NetNavigator::Select {i} {
    variable index; variable window; variable current
    set index $i
    set row [lindex $current 1 $i]
    ::QuickTable::Status $window "[lindex $row 1]   \u00B7   [lindex $row 2]   [lindex $row 3]   [lindex $row 4]"
}
proc ::NetNavigator::Jump {{i ""}} {
    variable window; variable current; variable index; variable owned; variable busy
    if {$busy} {return}
    if {$::NetNavigator::timer ne ""} {Refresh; return}
    if {$i eq ""} {set i $index}
    if {$i<0 || $i>=[llength [lindex $current 1]]} {return}
    set id [winfo id $window]
    set busy 1
    set failed [catch {Navigate [lindex $current 0] [lindex $current 1 $i]} result]
    set busy 0
    if {$failed} {::OrCADQuickTools::Log "\u7F51\u7EDC\u5B9A\u4F4D\u5931\u8D25\u3002$result"}
    if {[winfo exists $window] && [winfo id $window] eq $id} {
        ::QuickTable::Status $window $result $failed
        if {!$owned} {after idle [list ::NetNavigator::RaiseAfterJump $window $id]}
    }
}
proc ::NetNavigator::CancelTimer {} {
    variable timer
    if {$timer ne ""} {after cancel $timer; set timer ""}
}
proc ::NetNavigator::SearchChanged {args} {
    variable timer; variable window; variable index
    CancelTimer
    if {[winfo exists $window.list]} {
        set index -1
        set timer [after 85 ::NetNavigator::Refresh]
    }
}
proc ::NetNavigator::Move {step} {
    variable timer; variable window
    if {$timer ne ""} {Refresh}
    ::QuickTable::Move $window.list $step 1
}
proc ::NetNavigator::Enter {} {
    variable timer
    if {$timer ne ""} {Refresh}
    Jump
}
proc ::NetNavigator::Refresh {} {
    variable window; variable results; variable current; variable index
    variable filter; variable search
    CancelTimer
    set w $window
    if {![winfo exists $w.list]} {return}
    foreach {origin allRows} $results break
    set rows [FilterRows $allRows $filter $search]
    set current [list $origin $rows]; set index -1
    set cells {}
    foreach row $rows {lappend cells [lrange $row 0 4]}
    ::QuickTable::SetRows $w.list $cells
    $w.top.filters.count configure -text "[llength $rows] / [llength $allRows]"
    if {![llength $rows]} {
        ::QuickTable::Status $w "\u6CA1\u6709\u5339\u914D\u7684\u8FDE\u63A5\u70B9\uFF0C\u8BF7\u6E05\u7A7A\u641C\u7D22\u6216\u5207\u6362\u5230\u300C\u5168\u90E8\u300D\u3002"
    }
    set state [expr {[llength $rows] ? "normal" : "disabled"}]
    foreach b {prev next} {$w.bar.$b configure -state $state}
}
proc ::NetNavigator::Dispose {path} {
    variable window; variable results; variable current
    if {$path ne $window} {return}
    CancelTimer
    catch {trace remove variable ::NetNavigator::search write ::NetNavigator::SearchChanged}
    set current {}; set results {}
}
proc ::NetNavigator::Close {} {
    variable window; variable lastGeometry; variable currentArea
    if {[wm state $window] eq "normal"} {
        set lastGeometry [list $currentArea [winfo width $window] [winfo height $window] \
            [winfo x $window] [winfo y $window]]
    }
    destroy $window
}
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
    variable currentArea; variable lastGeometry
    set font $::QuickTable::face
    set unit [font measure $font 0]
    set line [expr {[font metrics $font -linespace]+10}]
    update idletasks
    set base [winfo reqheight $w]
    foreach {minW minH geometry} [Layout $area $lastGeometry $unit $line $base] break
    set maxW [expr {[lindex $area 2]-[lindex $area 0]-4*$unit}]
    set maxH [expr {[lindex $area 3]-[lindex $area 1]-8*$unit}]
    set minW [Clamp [::QuickTable::Max $minW [winfo reqwidth $w]] 1 $maxW]
    set minH [Clamp [expr {$base+3*$line}] 1 $maxH]
    regexp {^([0-9]+)x([0-9]+)\+(-?[0-9]+)\+(-?[0-9]+)$} $geometry _ width height x y
    set width [::QuickTable::Max $minW $width]
    set height [::QuickTable::Max $minH $height]
    set x [Clamp $x [lindex $area 0] [expr {[lindex $area 2]-4*$unit-$width}]]
    set y [Clamp $y [lindex $area 1] [expr {[lindex $area 3]-8*$unit-$height}]]
    wm minsize $w $minW $minH
    wm geometry $w [format "%dx%d+%d+%d" $width $height $x $y]
    set currentArea $area
}
proc ::NetNavigator::Build {w} {
    ::QuickTable::Window $w "\u7F51\u7EDC\u5BFC\u822A"
    if {[AdoptionEnabled] && [llength [info commands ::GetParent]] &&
        [llength [info commands ::SetAppWindowAsParent]]} {wm attributes $w -toolwindow 1}
    set font $::QuickTable::face
    set t $w.top
    foreach f {head filters find} {
        frame $t.$f -bg white
        pack $t.$f -fill x -pady 2
    }
    set h $t.head
    ::QuickTable::Button $h.recent "\u6700\u8FD1 \u25BE" [list ::NetNavigator::Popup $h.recent]
    menu $h.recent.menu -tearoff 0 -font $font
    pack $h.recent -side right
    ::QuickTable::Label $h.net "" 1
    $h.net configure -width 1 -fg #155c9d
    pack $h.net -fill x -expand 1 -side left
    set f $t.filters
    foreach {mode caption} [list all "\u5168\u90E8" pins "\u5F15\u811A" network "\u7F51\u7EDC"] {
        radiobutton $f.$mode -text $caption -value $mode -variable ::NetNavigator::filter \
            -indicatoron 0 -relief flat -borderwidth 0 -font $font -padx 8 -pady 3 \
            -bg #f3f5f8 -fg #193554 -selectcolor #cee4ff -activebackground #e0efff \
            -cursor hand2 -command ::NetNavigator::Refresh
        pack $f.$mode -side left -padx 1
    }
    pack [::QuickTable::Label $f.count ""] -side right
    pack [::QuickTable::Label $f.stats ""] -side left -padx 6
    set f $t.find
    pack [::QuickTable::Label $f.label "\u641C\u7D22"] -side left -padx {0 5}
    entry $f.query -textvariable ::NetNavigator::search -width 12 -font $font -relief flat \
        -highlightthickness 1 -highlightcolor #166ab7 -highlightbackground #b5c7db
    pack $f.query -side left -fill both -expand 1
    pack [::QuickTable::Button $f.clear "\u6E05\u7A7A" {set ::NetNavigator::search ""; ::NetNavigator::Refresh}] -side right -padx {5 0}
    set cols [list [list "\u9875\u7801" 6] [list "\u9875\u9762" 12 2] [list "\u4F4D\u53F7/\u7C7B\u578B" 10 1] [list "\u5F15\u811A" 6] [list "\u5F15\u811A\u540D/\u7F51\u7EDC" 14 2]]
    ::QuickTable::Create $w.list $cols ::NetNavigator::Jump ::NetNavigator::Select
    pack $w.list -fill both -expand 1 -padx 10
    foreach {id caption step} [list prev "\u4E0A\u4E00\u5904" -1 next "\u4E0B\u4E00\u5904" 1] {
        pack [::QuickTable::Button $w.bar.$id $caption [list ::NetNavigator::Move $step]] -side left -padx 2
    }
    pack [::QuickTable::Button $w.bar.refs "\u590D\u5236\u5168\u7F51\u4F4D\u53F7" {::NetNavigator::Copy all}] -side right -padx 2
    pack [::QuickTable::Button $w.bar.net "\u590D\u5236\u7F51\u7EDC\u540D" {::NetNavigator::Copy net}] -side right -padx 2
    bind $w <Control-f> [list focus $f.query]
    bind $w <F3> {::NetNavigator::Move 1; break}
    bind $w <Shift-F3> {::NetNavigator::Move -1; break}
    bind $f.query <Return> {::NetNavigator::Enter; break}
    bind $f.query <Down> [list focus $w.list.body]
    bind $w <Escape> ::NetNavigator::Close
    bind $w <Destroy> +[list ::NetNavigator::Dispose %W]
    wm protocol $w WM_DELETE_WINDOW ::NetNavigator::Close
    trace add variable ::NetNavigator::search write ::NetNavigator::SearchChanged
}
proc ::NetNavigator::Display {data} {
    variable results; variable window; variable filter; variable currentArea; variable search
    ::QuickPalette::EnsureTk
    set w $window
    set newWindow [expr {![winfo exists $w]}]
    if {$newWindow} {Build $w}
    set filter all; set search ""
    set results $data
    foreach {origin rows} $data break
    Remember $origin
    History
    wm title $w "\u7F51\u7EDC\u5BFC\u822A  \u00B7  [lindex $origin 1]"
    foreach {pages pins refs} [Stats $rows] break
    $w.top.head.net configure -text [::QuickTable::Clean [lindex $origin 4]]
    $w.top.filters.stats configure -text "$pages \u9875 \u00B7 $pins \u5F15\u811A \u00B7 [llength $refs] \u4F4D\u53F7"
    Refresh
    ::QuickTable::Status $w "Ctrl+F \u641C\u7D22\u4F4D\u53F7\u3001\u9875\u540D\u3001\u5F15\u811A\u53F7\u6216\u540D\u79F0\uFF0C\u53CC\u51FB\u6216\u56DE\u8F66\u5B9A\u4F4D\u3002"
    set area [WorkArea $w]
    if {$newWindow || $area ne $currentArea} {Place $w $area}
    if {[wm state $w] ne "normal"} {wm deiconify $w}
    if {$newWindow} {Attach $w}
    raise $w
    focus $w.list.body
}
proc ::NetNavigator::Run {args} {
    if {[llength [info commands ::QuickPick::Interrupt]]} {::QuickPick::Interrupt}
    if {[catch {
        set object [Selection]
        ::QuickParts::Design [GetActivePage]
        set data [Query $object [Kind $object]]
        Display $data
    } message]} {
        if {[llength [info commands ::QuickPick::Cancel]]} {::QuickPick::Cancel}
        puts "\u7F51\u7EDC\u5BFC\u822A\u6253\u5F00\u5931\u8D25\u3002$::errorInfo"
        ::QuickDialogs::Native tk_messageBox -icon warning -type ok -title "\u7F51\u7EDC\u5BFC\u822A" -message "\u65E0\u6CD5\u6253\u5F00\u7F51\u7EDC\u5BFC\u822A\u3002\n$message"
    }
}
# END MODULE: 07 SCHEMATIC NET NAVIGATOR

# ============================================================================
# BEGIN MODULE: 08 SELECTION REFERENCE COPY
# Development source: src/OrCADReferenceCopy.tcl
# ============================================================================
# Session-only selection tools for Capture 16.6 / 17.4, Tcl 8.4.
# The PartPreview command listener dispatches to us. No polling or design writes.
namespace eval ::ReferenceCopy {
    foreach {name value} {Mode off Press {} Pending {} Box 0 Busy 0 Owner {} Collected {}
                          LastEvent {} Expire {}} {
        if {![info exists $name]} {variable $name $value}
    }
    unset name value
}

proc ::ReferenceCopy::CancelPending {} {
    variable Pending; variable Press; variable Box
    if {$Pending ne ""} {after cancel $Pending; set Pending ""}
    set Press {}; set Box 0
    ForgetEvent
}

proc ::ReferenceCopy::ForgetEvent {} {
    variable LastEvent; variable Expire
    if {$Expire ne ""} {after cancel $Expire; set Expire ""}
    set LastEvent {}
}

proc ::ReferenceCopy::ToggleReplace {args} {Toggle replace}
proc ::ReferenceCopy::ToggleAdd {args} {Toggle add}

proc ::ReferenceCopy::Toggle {requested} {
    if {[llength [info commands ::QuickPick::Interrupt]]} {::QuickPick::Interrupt}
    variable Mode; variable Owner; variable Collected
    CancelPending
    if {$Mode eq $requested} {
        set Mode off; set Owner {}; set Collected {}
        ::OrCADQuickTools::Log "\u5DF2\u5173\u95ED\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF0C\u526A\u8D34\u677F\u5185\u5BB9\u4FDD\u7559\u3002"
        return
    }
    if {![info exists ::PartPreview::Registered] || !$::PartPreview::Registered} {
        ::OrCADQuickTools::Log "\u65E0\u6CD5\u5F00\u542F\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF0CCapture \u9F20\u6807\u4E8B\u4EF6\u672A\u6CE8\u518C\u3002"
        return
    }
    if {![llength [info commands ::clipboard]]} {
        if {[catch {package require Tk} reason]} {
            ::OrCADQuickTools::Log "\u65E0\u6CD5\u5F00\u542F\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF0C\u65E0\u6CD5\u52A0\u8F7D Tk \u526A\u8D34\u677F\u3002\n$reason"
            return
        }
        catch {wm withdraw .}
    }
    set Mode $requested; set Owner {}; set Collected {}
    if {$Mode eq "add"} {
        ::OrCADQuickTools::Log "\u4F4D\u53F7\u63D0\u53D6\u5DF2\u5F00\u542F\uFF08\u7D2F\u52A0\uFF09\u3002\u540C\u4E00\u8BBE\u8BA1\u5185\u53EF\u8DE8\u9875\u6846\u9009\uFF0C\u6BCF\u6B21\u590D\u5236\u5168\u90E8\u7ED3\u679C\u3002\u518D\u6309\u540C\u4E00\u5FEB\u6377\u952E\u5173\u95ED\u5E76\u6E05\u7A7A\u7D2F\u8BA1\u5217\u8868\u3002"
    } else {
        ::OrCADQuickTools::Log "\u4F4D\u53F7\u63D0\u53D6\u5DF2\u5F00\u542F\uFF08\u8986\u76D6\uFF09\u3002\u6BCF\u6B21\u6846\u9009\u540E\u590D\u5236\u672C\u6B21\u4F4D\u53F7\uFF0C\u518D\u6309\u540C\u4E00\u5FEB\u6377\u952E\u5173\u95ED\u3002"
    }
}

proc ::ReferenceCopy::Pointer {} {
    if {[catch {winfo pointerxy .} point] || [llength $point] != 2} {return {}}
    foreach {x y} $point break
    if {![string is integer -strict $x] || ![string is integer -strict $y] ||
        ($x == -1 && $y == -1)} {return {}}
    return $point
}

# Only keep a page token for comparison, never dereference an old handle.
# Coalesce SelectBlock and OnLButtonUp when Capture reports both for one drag.
proc ::ReferenceCopy::OnCommand {command} {
    variable Press; variable Pending; variable Box; variable LastEvent
    if {[catch {IsSchematicViewActive} active] || !$active ||
        [catch {GetActivePage} page] || [::QuickToolsDbo::Null $page]} {
        CancelPending
        return 0
    }
    if {$command eq "OnLButtonDown"} {
        CancelPending
        set Press [list $page [Pointer]]
        return 0
    }
    if {[llength $Press] && [lindex $Press 0] ne $page} {
        CancelPending
        return 0
    }
    if {$command eq "SelectBlock"} {
        set Box 1
    } elseif {[llength $Press] && !$Box} {
        set start [lindex $Press 1]; set end [Pointer]
        if {[llength $start] && [llength $end]} {
            foreach {x y} $start break
            foreach {u v} $end break
            if {abs($u-$x) < 4 && abs($v-$y) < 4} {
                CancelPending
                return 0
            }
            set Box 1
        }
    }
    # Keep the original page until idle, even if a second event arrives.
    set Press [list $page {}]
    if {$Pending ne ""} {after cancel $Pending}
    set Pending [after idle [list ::ReferenceCopy::Flush $page $Box $command]]
    return [expr {$Box || [lindex $LastEvent 0] eq "SelectBlock"}]
}

proc ::ReferenceCopy::Flush {expectedPage box command} {
    variable Mode; variable Pending; variable Press; variable Box; variable Busy
    set Pending ""; set Press {}; set Box 0
    if {$Mode eq "off" || $Busy} {return}
    set Busy 1
    set failed [catch {Collect $expectedPage $box $command} reason]
    set Busy 0
    if {$failed} {::OrCADQuickTools::Log "\u63D0\u53D6\u4F4D\u53F7\u5931\u8D25\u3002\n$reason"}
}

proc ::ReferenceCopy::Collect {expectedPage box command} {
    variable Mode; variable Owner; variable Collected
    variable LastEvent; variable Expire
    if {![IsSchematicViewActive]} {return}
    set page [GetActivePage]
    if {[::QuickToolsDbo::Null $page] || $page ne $expectedPage} {return}
    set selection [GetSelectedObjects]
    # Some builds dispatch the other half of the same gesture after idle.
    # Compare tokens only; never invoke any handle from an earlier event.
    if {[llength $LastEvent] && [lindex $LastEvent 0] ne $command &&
        [lindex $LastEvent 1] eq $page && [lindex $LastEvent 2] eq $selection} {
        ForgetEvent
        return
    }
    # Some Capture builds report release only. Never treat a lone click as a
    # box without a drag or SelectBlock, but still handle a multi-selection.
    if {!$box && [llength $selection] < 2} {return}
    set modeAtStart $Mode
    if {$Mode eq "add"} {
        # Identity comes from the drawing, not a stale project-tree selection.
        set design [$page GetContainingLib]
        if {[::QuickToolsDbo::Null $design]} {
            error "\u65E0\u6CD5\u786E\u8BA4\u5F53\u524D\u8BBE\u8BA1\uFF0C\u672C\u6B21\u672A\u7D2F\u52A0\uFF0C\u526A\u8D34\u677F\u672A\u53D8\u3002"
        }
    }
    array set seen {}
    array set refs {}
    set unnumbered 0; set invalid 0
    foreach object $selection {
        if {[info exists seen($object)] || ![::OrCADQuickTools::IsPlacedPart $object]} {continue}
        set seen($object) 1
        set ref [string trim [::PageReferenceFix::GetReference $object]]
        if {$ref eq "" || [regexp {[,\x00-\x1f\x7f]} $ref]} {incr invalid; continue}
        if {[string first ? $ref] >= 0} {incr unnumbered; continue}
        set key [string toupper $ref]
        if {![info exists refs($key)]} {set refs($key) $ref}
    }
    if {!$box && [array size seen] < 2} {return}
    if {$Mode ne $modeAtStart || ![IsSchematicViewActive] || [GetActivePage] ne $page ||
        [GetSelectedObjects] ne $selection} {return}
    set note ""
    if {$unnumbered} {append note " \u5DF2\u8DF3\u8FC7 $unnumbered \u4E2A\u672A\u7F16\u53F7\u5668\u4EF6\u3002"}
    if {$invalid} {append note " \u6709 $invalid \u4E2A\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u6216\u683C\u5F0F\u65E0\u6548\u3002"}
    if {![array size refs]} {
        if {$box || $note ne ""} {::OrCADQuickTools::Log "\u6CA1\u6709\u53EF\u590D\u5236\u7684\u4F4D\u53F7\uFF0C\u526A\u8D34\u677F\u672A\u53D8\u3002$note"}
        return
    }
    set count [array size refs]
    if {$Mode eq "add"} {
        if {[$page GetContainingLib] ne $design} {return}
        if {$Owner ne $design} {
            if {$Owner ne ""} {append note " \u5DF2\u5207\u6362\u8BBE\u8BA1\uFF0C\u91CD\u65B0\u7D2F\u52A0\u3002"}
            set Owner $design; set Collected {}
        }
        # Persist only plain text. Whole designators are keys, including suffixes.
        set previous [expr {[llength $Collected] / 2}]
        array set refs $Collected
        set Collected [array get refs]
        set total [array size refs]
        set summary "\u4F4D\u53F7\u63D0\u53D6\uFF08\u7D2F\u52A0\uFF09 \u672C\u6B21 $count \u4E2A\uFF0C\u65B0\u589E [expr {$total - $previous}] \u4E2A\uFF0C\u7D2F\u8BA1 $total \u4E2A\u4F4D\u53F7\u3002$note"
    } else {
        set summary "\u4F4D\u53F7\u63D0\u53D6\uFF08\u8986\u76D6\uFF09 \u672C\u6B21 $count \u4E2A\u4F4D\u53F7\u3002$note"
    }
    set values {}
    foreach key [lsort -dictionary [array names refs]] {lappend values $refs($key)}
    set text [join $values ,]
    ForgetEvent
    set LastEvent [list $command $page $selection]
    set Expire [after 150 ::ReferenceCopy::ForgetEvent]
    if {[catch {CopyText $text} reason]} {
        ::OrCADQuickTools::Log "$summary\n$text\n\u590D\u5236\u5230\u526A\u8D34\u677F\u5931\u8D25\uFF0C\u8BF7\u4ECE\u65E5\u5FD7\u590D\u5236\u3002$reason"
    } else {
        ::OrCADQuickTools::Log "$summary\n$text\n\u5DF2\u590D\u5236\u5230\u526A\u8D34\u677F\u3002"
    }
}

proc ::ReferenceCopy::CopyText {text} {
    ::clipboard clear
    ::clipboard append -- $text
    if {[::clipboard get] ne $text} {error "\u526A\u8D34\u677F\u56DE\u8BFB\u5185\u5BB9\u4E0E\u4F4D\u53F7\u5217\u8868\u4E0D\u4E00\u81F4\u3002"}
}
# END MODULE: 08 SELECTION REFERENCE COPY

# ============================================================================
# BEGIN MODULE: 09 NATIVE TOOLBAR ICONS
# Development source: src/OrCADToolbarIcons.tcl
# ============================================================================
# Embedded anti-aliased toolbar icons. Regenerate with node build_toolbar_icons.cjs.
# Both sizes are rendered separately. Palette is 24-bit BGR on D4D4D4 for the
# native toolbar. PhotoPalette is RGB on F5F8FC with transparent margins for Tk.
# BEGIN VECTOR ASSETS
namespace eval ::QuickToolbarIcons {
    variable Keys {help ncadd ncremove offpage pins allpins title page allpages numbers accumulate fix replace navigate locate similar settings inspect refmap bom}
    variable Palette {
        . D4D4D4 A FFFFFE B 6A4929 C ACA094 D E4791C E 6144DB
        F C85379 G 719700 H DBD3CB I FFEDDC J 937E6A K E19D62
        L 95B141 M DAB290 N 7A5D40 O 9280DC P BBB2AA Q D98AA1
        R CAD8A0 S AEBD84 T D1CECB U 9E8D7D V EAB0C0 W E58B3D
        X C7BBAF Y 81A220 Z F7CFAC a ABA0D7 b 886E54 c 9CB25B
        d BD6D27 e D8BFAA f C8B19B g CD6486 h F2B683 i EFC0CD
        j FEE5EA k CE90A4 l C3BFB8 m A38C77 n E4E3E3 o D8C5B3
        p B6A595 q D0A4B2 r EDEAF9 s EDEFE2 t F5D2DB u 725436
        v CF7592 w F5C49A x B39981 y 6E7314 z E5832E 0 994E51
        1 7B64DE 2 BAC49C 3 FAE3CE 4 EFAB70 5 B3A89E 6 E6954E
        7 9BB54F 8 ACC26C 9 A59789 _ DAE4BC - CFC9C3 + 82654A
        ! DCA77A % E4A0B1 * 89A633 = B16C76 , 7D7F30 / D1B6BF
        : 907962 @ 799C0F ? EBD8C8 ~ BED089 ^ FAD9BC
    }
    variable PhotoPalette {
        . F5F8FC A FFFFFF B 29496A C A9B6C5 D 1D79E4 E DB4461
        F 7953C8 G 009771 H CBD3DB I DCEDFF J 778CA2 K 6DA8ED
        L 41B296 M A5C9F3 N 435F7D O E68B9E P C4CED9 Q A48DDC
        R A0D8CA S 98D3C7 T EBF0F7 U 8D9FB1 V C0B0EA W 3F8DE7
        X AFBBC7 Y 23A585 Z ACCFF7 a EBB6C3 b 59738E c 69C1AD
        d 286FBF e C4DBF6 f 9BB1C8 g 8766CF h 83B7F2 i CDC0F0
        j EAE5FE k B4A1E1 l D4DDE5 m 778DA3 n F7F9FD o B3C5D8
        p 95A5B6 q C6BAE9 r F9EAED s E2EFEE t DCD3F6 u 375574
        v 977BD5 w 9AC4F5 x 829AB4 y 14736E z 2F84E6 0 514E99
        1 E1687F 2 B4DED7 3 CFE3FA 4 70ABEF 5 B3C0CD 6 5198EB
        7 52B89F 8 6FC4AF 9 9BABBC _ BCE4DA - E0E9F2 + 4E6987
        ! 8BBAF0 % B1A0E4 * 38AD91 = 7E74B9 , 328280 / D8D2F0
        : 687F98 @ 109E7A ? C8D8EB ~ 89D0BE ^ BCD9FA
    }
    variable Pixels
    array set Pixels {
        help,16 {
            ................ ....-!WDDW!-.... ...MzzhwwhzzM... ..MD4I^hhZI4DM..
            .-z4IZDDDDwI4z-. .!zIIWW3IWWIIz!. .WhII6wII6WIIhW. .DwIIII3WDwIIwD.
            .DwIIII4DZIIIwD. .WhIIII44IIIIhW. .!zIIII^^IIIIz!. .-z4IIIWWIII4z-.
            ..MD4II^^II4DM.. ...MzzhwwhzzM... ....-!WDDW!-.... ................
        }
        help,24 {
            ........................ .........TeMMeT......... .......M6DDDDDD6M....... .....-6DD6hwwh6DD6-.....
            ....-zD43IIIIII34Dz-.... ...-zDwII346WK^IIwDz-... ...6DwII^zDDDDDwIIwD6... ..MD4IIIWDzhhWDz3II4DM..
            ..6D3IIZDD^II3DDZII3D6.. .TD6IIIwD6III3zDZIII6DT. .eDhIIIIw^II^WDz3IIIhDe. .MDwIIIIIII^zDDwIIIIwDM.
            .MDwIIIIIIIWDz^IIIIIwDM. .eDhIIIIII3DD^IIIIIIhDe. .TD6IIIIIII66IIIIIII6DT. ..6D3IIIIIIIIIIIIII3D6..
            ..MD4IIIII3WW3IIIII4DM.. ...6DwIIII^DD^IIIIwD6... ...-zDwIIIIwwIIIIwDz-... ....-zD43IIIIII34Dz-....
            .....-6DD6hwwh6DD6-..... .......M6DDDDDD6M....... .........TeMMeT......... ........................
        }
        ncadd,16 {
            ................ ..lPPPPPPPPl.... .5BBBBBBBBBB5... .NpAAAAAAAApN...
            .BHh6AwzAAAHB... .BHIzWDwAAAHB... .BHAhDWAAAAHB... .BHZDhz6An2S2...
            .BHZZAIhlYGGGLT. .BHAAAAnYG*sGGc. .BHAAAA2G*8ALY@. .bbHHHHSGsAAA~GT
            .lbBBBB2GGLAGGY. ........LGY~GGS. ........Tc@GYS.. ...........T....
        }
        ncadd,24 {
            ........................ ........................ ....PCCCCCCCCCCCP....... ..PNBBBBBBBBBBBBBNP.....
            ..NupXXXXXXXXXXXpuN..... .PBpAAAAAAAAAAAAApBP.... .CBXAWWjAjWzAAAAAXBC.... .CBXA6DW3WDWAAAAAXBC....
            .CBXAA6DDDWjAAAAAXBC.... .CBXAAIDDD3AAAAAAXBC.... .CBXAjWDDDWjAAAnn-UP.... .CBXA6DWI6DWAnTSccST....
            .CBXA66jAA6WnS@GGGG@S... .CBXAAAAAAAnSGGG77GGGS.. .CBXAAAAAAAT@GGGssGGG@T. .CBXAAAAAAnSGGGGssGGGGS.
            .PBpAAAAAAncG7ssAAss7Gc. ..NupXXXXX-cG7ssAAss7Gc. ..PNBBBBBBUSGGGGssGGGGS. ....PCCCCCPT@GGGssGGG@T.
            ............SGGG77GGGS.. .............S@GGGG@S... ..............TSccST.... ........................
        }
        ncremove,16 {
            ................ ..lPPPPPPPPl.... .5BBBBBBBBBB5... .NpAAAAAAAApN...
            .BHh6AwzAAAHB... .BHIzWDwAAAHB... .BHAhDWAAAAHB... .BHZDhz6Anaaa...
            .BHZZAIhT1EEE1T. .BHAAAAn1EEEEEO. .BHAAAAaE11111E. .bbHHHHaErAAAaET
            .lbBBBBaEEEEEE1. ........1EEEEEa. ........TOEE1a.. ...........T....
        }
        ncremove,24 {
            ........................ ........................ ....PCCCCCCCCCCCP....... ..PNBBBBBBBBBBBBBNP.....
            ..NupXXXXXXXXXXXpuN..... .PBpAAAAAAAAAAAAApBP.... .CBXAWWjAjWzAAAAAXBC.... .CBXA6DW3WDWAAAAAXBC....
            .CBXAA6DDDWjAAAAAXBC.... .CBXAAIDDD3AAAAAAXBC.... .CBXAjWDDDWjAAAnn-UP.... .CBXA6DWI6DWAnTaOOaT....
            .CBXA66jAA6WnaEEEEEEa... .CBXAAAAAAAnaEEEEEEEEa.. .CBXAAAAAAATEEEEEEEEEET. .CBXAAAAAAnaEEEEEEEEEEa.
            .PBpAAAAAAnOEOrrrrrrOEO. ..NupXXXXX-OEOrrrrrrOEO. ..PNBBBBBBUaEEEEEEEEEEa. ....PCCCCCPTEEEEEEEEEET.
            ............aEEEEEEEEa.. .............aEEEEEEa... ..............TaOOaT.... ........................
        }
        offpage,16 {
            ................ .eeeeeeeee...... eDDDDDDDDD!..... eD.......!D!....
            eD........!DDDDe eD.......-zKeee. eDKKKKKKKzK..... -KKKKKKKK!......
            ......UJJJJJJJJ- .....:uJJJJJJJBP .PPP:ul.......BP PBBBBU........BP
            ....9B9.......BP .....9BBBBBBBBBP ......PPPPPPPPP. ................
        }
        offpage,24 {
            ........................ ........................ .eMMMMMMMMMMMMe......... .WDDDDDDDDDDDDDe........
            .zzMMMMMMMMMMMDDe....... .zz...........eDDe...... .zz............eDDzzzzK. .zz............eDDzzzzK.
            .zz...........eDDe...... .zzMMMMMMMMMMMDDe....... .WDDDDDDDDDDDDDe........ .eMMMMMMMMMMMMe.........
            .........lCCCCCCCCCCCCl. ........PuBBBBBBBBBBBBN. .......Puu9CCCCCCCCCCuN. ......PuuP...........NN.
            .JNNNNBuP............NN. .JNNNNBuP............NN. ......PuuP...........NN. .......Puu9CCCCCCCCCCuN.
            ........PuBBBBBBBBBBBBN. .........lCCCCCCCCCCCCl. ........................ ........................
        }
        pins,16 {
            ....--.P.P...... ....JJPB.BP..... ...UBBBBBBN5.... .-CBfooooomNP...
            .UBBIJoIIIoBBP.. ..PBIJoIIIoB.... .UBBIIIIIIH:+P.. .-9BIIII322222..
            .5bBIII3@@YYY@7. .5bB3II2@AAAA_Y. ...NBBb2GYYYY@Y. ....bbl2YsY_sRY.
            ....55.2YAYsA_Y. .......2@_@R_~Y. ........7YYYYYS. ................
        }
        pins,24 {
            ........................ ......l+l.JJ.l+l........ ......CBC.NN.CBC........ .....C+BuNBBNuB+C.......
            ....CBuNNNNNNNNuBC...... ..lC+u3IIIIIIII3u+Cl.... ..+BBNI?m?IIIIIINBB+.... ..lCuNImBmIIIIIINuCl....
            ....NNI?m?IIIIIINN...... ..JNBNIIIIIIIIIINBNJ.... ..JNBNIIIIIIIInT..l5.... ....NNIIIIIII2SSSSSS2...
            ..lCuNIIIIII*GGGGGGGG*.. ..+BBNIIIII2GLRRRRRRLG2. ..lC+u3IIInSGRAAAAAARGS. ....CBuNNNlSGYLLLLLLYGS.
            .....C+BuN.SGYL@@LLLYGS. ......CBC..SGRALLAAARGS. ......l+l..SGRALLAAARGS. ...........SGRALLAAARGS.
            ...........2GLRYYRRRLG2. ............*GGGGGGGG*.. .............2SSSSSS2... ........................
        }
        allpins,16 {
            ......///////... .....gFFFFFFFk.. ...kvFgjgijjVF.. ../gFFFQFQtjiF..
            .-FvQQQQQgvjiF.. kFFjVjjjjiFF%F.. -qFjFVjjjiviiF.. qvFjjjjjt22225..
            qvFjjjjt@@YYY@7. -qFjjjj2@AAAA_Y. kFFjjjj2GYYYY@Y. .-FvQQq2YsY_sRY.
            ../ggvg2YAYsA_Y. ...kk/g2@_@R_~Y. ........7YYYYYS. ................
        }
        allpins,24 {
            ........................ ........qvggggggggvq.... .......qFFggggggggFFq... .....kkvFgtjQQjjjjtFv...
            .....gggFFVjggjjjjjgg... ...-QFFFFFggFFQtjjjgg... ...gFgggggggggFgjjjgg... .qkF%jjjjjjjjj%F%Vjgg...
            qFFFVj%%jjjjjjVFFFVgg... .qQFVjFFjjjjjjVFQVjgg... ..qFVj%%jjjjjj-/..nqv... /ggFVjjjjjjjj2SSSSSS2...
            /ggFVjjjjjjj*GGGGGGGG*.. ..qFVjjjjjj2GLRRRRRRLG2. .qQFVjjjjjnSGRAAAAAARGS. qFFFVjjjjjnSGYLLLLLLYGS.
            .qkF%jjjjj.SGYL@@LLLYGS. ...gFggggg.SGRALLAAARGS. ...-QFFggF/SGRALLAAARGS. .....gg.qFqSGRALLAAARGS.
            .....kk./g/2GLRYYRRRLG2. ............*GGGGGGGG*.. .............2SSSSSS2... ........................
        }
        title,16 {
            ................ ................ .PJJJJJJJJJJJJP. lB:mmmmmmmmmm:Bl
            PBAAAAAAAAAAAABP PBAp:::::rAAAABP PBAAsssssAAAAABP PBAXmpAAAAAAAABP
            PBAso?AhDDDDDDdP PBAAAAADhwzZZZDe PBAAAAADZ^zIIIDe PBAAAAADZ^zIIIDe
            lB:mmmmD66DKKKDe .PJJJJJmKKKKKK!. ................ ................
        }
        title,24 {
            ........................ ........................ ........................ ...5CCCCCCCCCCCCCCCC5...
            .lNBBBBBBBBBBBBBBBBBBNl. .:BpXXXXXXXXXXXXXXXXpB:. .NNAAAAAAAAAAAAAAAAAANN. .NNAAsHHHHHHHsAAAAAAANN.
            .NNAA++++++++mAAAAAAANN. .NNAAsHHHHHHHsAAAAAAANN. .NNAAAssAAAAAAAAAAAAANN. .NNAAb++xAAAAAAAAAAAANN.
            .NNAAoffHAAwWWWWWWWWWdN. .NNAAAAAAA3DzzzDzzzzzDz. .NNAAAAAAAZDwIZDZIIIIzz. .NNAAAAAAAZDwIZDZIIIIzz.
            .NNAAAAAAAZDwIZDZIIIIzz. .NNAAAAAAAZDwIZDZIIIIzz. .:BpXXXXXXxDKw4D4wwwwzW. .lNBBBBBBBBDDDDDDDDDDDM.
            ...5CCCCCCCCMMMMMMMMMe.. ........................ ........................ ........................
        }
        page,16 {
            ................ ..P+BBBBBBB:T... ..+:HHHHHHoNU... ..BHAAAAAAAmJ...
            ..BHs::::xAmJ... ..BHAXXXXHAmJ... ..BHAHHsAAAUJ... ..BHsNN:AneMe...
            ..BHAAAA-zDDD6T. ..BHAAAnzDDDWh!. ..BHAAAeD6DWjZD. ..BHAAAMzAwI^DDT
            ..uXAAAeD6A3zDW. ..UuNNN96DWzDDM. ...PCCCCT!DDWM.. ...........T....
        }
        page,24 {
            ........................ .....PCCCCCCCCCCP....... ...TbBBBBBBBBBBBBbT..... ...UBmXXXXXXXXXXmBU.....
            ...+NAAAAAAAAAAAAN+..... ...NNAAAAAAAAAAAANN..... ...NNAAoppppppoAANN..... ...NNAAbBBBBBBbAANN.....
            ...NNAAAssssssAAANN..... ...NNAAAAAAAAAAAANN..... ...NNAAxNNNxAAAnn59..... ...NNAAxNNNxAnTMKKMT....
            ...NNAAAAAAAnMzDDDDzM... ...NNAAAAAAnMDDDDDDDDM.. ...NNAAAAAATzDDDDDz3wzT. ...NNAAAAAnMDDDDDz3AZDM.
            ...NNAAAAAnKDh3WD^A3DDK. ...NNAAAAAnKDhAj^A3zDDK. ...NNAAAAAnMDDwAAIzDDDM. ...JBfsssssTzDDw3zDDDzT.
            ...lNBBBBBB5MDDDDDDDDM.. ....T9UUUUU9.MzDDDDzM... ..............TMKKMT.... ........................
        }
        allpages,16 {
            .....-//////-... ....qFFFFFFFFq.. ..T/gQiiiitj%g.. ./FFFFFFFFF%iF..
            .QvAAAAAAAVFiF.. .QQAAAAAAAtFiF.. .QQAvFFFFjtgiF.. .QQAAjjjjn/q/k..
            .QQAVQ%j-gFFFvT. .QQAVQ%TgFFFg%k. .QQAAAA/FvFgjiF. .QQAAAAqgAijiFFT
            .QQAAAA/FvAtFFg. ./FggggqvFgFFFq. ../qqqqqTkFFgq.. ...........T....
        }
        allpages,24 {
            ........................ ......./vgggggggggv/.... ....../FFgggggggggFF/... ......vFtjjjjjjjjjtFv...
            .../vgFFgggggggvijjgg... ../FFggggggggggFFijgg... ..vFjAAAAAAAAAAjFvjgg... ..ggAAAAAAAAAAAAggjgg...
            ..ggAAAAAAAAAAAAggjgg... ..ggAAvFFFFFFvAAggjgg... ..ggAAiQQQQQQiAnqqnvg... ..ggAAAAAAAAAnTqkkqT/...
            ..ggAAjiiijAnqFFFFFFq... ..ggAAvFFFvnqFFFFFFFFq.. ..ggAAjiiitTFFFFFFgtVFT. ..ggAAAAAAnqFFFFFFtAiFq.
            ..ggAAAAAAnkF%jgFtAtFFk. ..ggAAAAAAnkFVAjtAtFFFk. ..ggAAAAAAnqFFVAAjgFFFq. ..QFVjjjjjjTFFFVjgFFFFT.
            ..-gFFFFFFFqqFFFFFFFFq.. ...Tqkkkkkkk.qFFFFFFq... ..............TqkkqT.... ........................
        }
        numbers,16 {
            ................ ..lNBBBBBBBBNl.. ..+:HHHHHHHH:+.. ..BHAAAAAAAAHB..
            ..BHAA^4A4ZAHB.. ..BHAAhKAWZAHB.. ..BH^WzzWDz^HB.. ..BHA3zhwD3AHB..
            ..BHA3Dwhz3AHB.. ..BH^zDWzzW^HB.. ..BHAZWAKhAAHB.. ..BHAZ4A4^AAHB..
            ..BHAAAAAAAAHB.. ..+:HHHHHHHH:+.. ..lNBBBBBBBBNl.. ................
        }
        numbers,24 {
            ........................ .....P9UUUUUUUUUU9P..... ....bBBBBBBBBBBBBBBb.... ...UBmHHHHHHHHHHHHmBU...
            ...+uAAAAAAAAAAAAAAu+... ...NNAAAAAAAAAAAAAANN... ...NNAAAAA6wAA6wAAANN... ...NNAAAA3D4A3D4AAANN...
            ...NNAAAAZDwAZDwAAANN... ...NNAA6WzDzWzDz6AANN... ...NNAA6WDDzWDDz6AANN... ...NNAAAAWDAAWDAAAANN...
            ...NNAAAADWAADWAAAANN... ...NNAA6zDDWzDDW6AANN... ...NNAA6zDzWzDzW6AANN... ...NNAAAwDZAwDZAAAANN...
            ...NNAAA4D3A4D3AAAANN... ...NNAAAw6AAw6AAAAANN... ...NNAAAAAAAAAAAAAANN... ...+uAAAAAAAAAAAAAAu+...
            ...UBmHHHHHHHHHHHHmBU... ....bBBBBBBBBBBBBBBb.... .....P9UUUUUUUUUU9P..... ........................
        }
        accumulate,16 {
            .....-PPP....... ....PuNNNN...... ..CuBxIIINB+l... .lBppNxxxuo:+...
            .PBAAXpppHAHB... .PBAAAAAAAAHB... .PBAsHHHHAAHB... .PBAo:::J-2S2...
            .PBAAAAAlYGGGLT. .PBAX::-YG*sGGc. .PBArHH2G*8ALY@. .PBAAAASGsAAA~GT
            .PBAAAAlGGLAGGY. .Tubmmm5LGY~GGS. ..lJJJJJ-c@GYS.. ...........T....
        }
        accumulate,24 {
            ........................ .......P:bbbb:P......... ......-uubbbbuu-........ ....U+uBfIIIIfBu+U......
            ...:BuNBfIIIIfBNuB:..... ..lBmAsuubbbbuusAmBl.... ..CBXAAH::::::HAAXBC.... ..CBXAAAAAAAAAAAAXBC....
            ..CBXAAAAAAAAAAAAXBC.... ..CBXAAAAAAAAAAAAXBC.... ..CBXA?b+++++xAnn-UP.... ..CBXAsmmmmmmPTSccST....
            ..CBXAAAAAAAnS@GGGG@S... ..CBXAAHoosnSGGG77GGGS.. ..CBXAH+++JT@GGGssGGG@T. ..CBXAAHoo-SGGGGssGGGGS.
            ..CBXAAAAAncG7ssAAss7Gc. ..CBXAAAAAncG7ssAAss7Gc. ..CBXAAAAAnSGGGGssGGGGS. ..lBmAAAAAAT@GGGssGGG@T.
            ...:BuNNNNN5SGGG77GGGS.. ....U+NNNNN+-S@GGGG@S... ..............TSccST.... ........................
        }
        fix,16 {
            ................ ................ .NBBBBBB:....... .B9PPPP5u:......
            .BPlJ5..lu:..... .BPJmu...lNPK-.. .BP5uJ....T6Dz-. .BP......T6z-Kz-
            .B5.....T6WWKKz- .:ul...T6W--Dz-. ..:ul.T6W-.Kz-.. ...:ul!z-.Kz-...
            ....:+6K.Kz-.... .....TzzDDe..... ......!!MT...... ................
        }
        fix,24 {
            ........................ ........................ ........................ .lNNNNNNNNNNJ...........
            .CBuNNNNNNNuB:.......... .CBC........:B:......... .CBC..CC.....:B:........ .CBC.:BB:.....:BJ.......
            .CBC.uxxu......JJ-WK.... .CBC.:BB:.......-WDDK... .CBC..CC.......-WD!KDK.. .CBC..........-WD6..KDK.
            .CBC.........-WDWDK.KDK. .5B:........-WD!.KDWDK.. ..:B:......-WD!...zDK... ...:B:....-WD!...KDK....
            ....:B:...WD!...KDK..... .....:B:.eDK...KD6...... ......:BUMDM..KD6T...... .......UPKDeMKD6T.......
            .........6DDDD6T........ .........K6KMe.......... ........................ ........................
        }
        replace,16 {
            .....-PPP....... ....PuNNNN...... ..CuBxIIINB+l... .lBppNxxxuo:+...
            .PBAAXpppHAHB... .PBAAAAAAAAHB... .PBAsHHHHAAHB... .PBAo:::J-eMe...
            .PBAAAAA-zDDD6T. .PBAX::-zDz^WD!. .PBArHHMD66IjWD. .PBAAAAMWIIjAZDT
            .PBAAAAeDDzIZzW. .Tubmmm56DD4DDM. ..lJJJJJ-!DDWM.. ...........T....
        }
        replace,24 {
            ........................ .......P:bbbb:P......... ......-uubbbbuu-........ ....U+uBfIIIIfBu+U......
            ...:BuNBfIIIIfBNuB:..... ..lBmAsuubbbbuusAmBl.... ..CBXAAH::::::HAAXBC.... ..CBXAAAAAAAAAAAAXBC....
            ..CBXAAAAAAAAAAAAXBC.... ..CBXAAAAAAAAAAAAXBC.... ..CBXA?b+++++xAnn-UP.... ..CBXAsmmmmmmPTMKKMT....
            ..CBXAAAAAAAnMzDDDDzM... ..CBXAAHoosnMDDDDzDDDM.. ..CBXAH+++JTzDDDwAKDDzT. ..CBXAAHoo-MDDDD6AA4DDM.
            ..CBXAAAAAnKDZIIIAAA4DK. ..CBXAAAAAnKDZIIIAAA4DK. ..CBXAAAAAnMDDDD6AA4DDM. ..lBmAAAAAATzDDDwAKDDzT.
            ...:BuNNNNN5MDDDDzDDDM.. ....U+NNNNN+-MzDDDDzM... ..............TMKKMT.... ........................
        }
        navigate,16 {
            ................ .9NNNP....:NN:.. .NmfN:PPP9BffBP. .NfIbBBBBBBIIBP.
            .NNbuU...lBbbBl. .P:BUT.TMMxJJC.. ..PB..ezDzDK.... ..PB.Tz63IwDM...
            ..PB.MD3III46... ..9BlMzIIII4W... .:BBBxDwII3zK... .NfIbJKD44zDK...
            .NfIbJ.M6WKKDK.. .:BBBC......KDK. ..PPl........KDT ..............T.
        }
        navigate,24 {
            ........................ ...PPPP.........PPPP.... ..bBBBBb.......bBBBBb... .PBbxxbBP.....PBbxxbBP..
            .PBxIIxBuNNNNNuBxIIxBP.. .PBxIIxBuNNNNNuBxIIxBP.. .PBbxxbBP.....PBbxxbBP.. ..bBBBBb.......bBBBBb...
            ...PuuP....-!KKMPPPP.... ....NN....!DDDDDze...... ....NN...!DDKwhWDDe..... ....NN..-DDZIIIIKD6.....
            ....NN..!DKIIIII3DDT.... ....NN..KDwIIIIII6De.... ...PuuP.KDhIIIIIIWDe.... ..bBBBBbMDWIIIII^DD.....
            .PBbxxbBPzDK3II^zDK..... .PBxIIxBPeDDD6WDDDDe.... .PBxIIxBP.e6DDDDKDDDe... .PBbxxbBP...Tee..eDDDe..
            ..bBBBBb..........eDDDe. ...PPPP............eDDK. ....................eKe. ........................
        }
        locate,16 {
            .......ee....... .......KK....... .....CbddbC..... ...-bBmWWmBb-...
            ...bN?IwwI?Nb... ..CB?IIZZII?BC.. ..bmII6DD6IImb.. eKdWwZD33DZwWdKe
            eKdWwZD33DZwWdKe ..bmII6DD6IImb.. ..CB?IIZZII?BC.. ...bN?IwwI?Nb...
            ...-bBmWWmBb-... .....CbddbC..... .......KK....... .......ee.......
        }
        locate,24 {
            ...........TT........... ...........66........... ...........zz........... ........lUbDDbUl........
            ......-:BBuDDuBB:-...... .....luB:oIzzIo:Bul..... ....-uBfIII44IIIfBu-.... ....:BfIIIIIIIIIIfB:....
            ...lB:IIII^hh^IIII:Bl... ...UBoIIIhDDDDhIIIoBU... ...buIII^DD44DD^IIIub... T6zDDz4IhD4AA4DhI4zDDz6T
            T6zDDz4IhD4AA4DhI4zDDz6T ...buIII^DD44DD^IIIub... ...UBoIIIhDDDDhIIIoBU... ...lB:IIII^hh^IIII:Bl...
            ....:BfIIIIIIIIIIfB:.... ....-uBfIII44IIIfBu-.... .....luB:oIzzIo:Bul..... ......-:BBuDDuBB:-......
            ........lUbDDbUl........ ...........zz........... ...........66........... ...........TT...........
        }
        similar,16 {
            ................ .T9UUUUUU9T..... .bubbbbbbub..... .BoIIIIIIoB.....
            .BoIII333ou--T.. .BoII%FFFFFFFFq. .BoIIF%tttttt%F. .BoIIFijjjjjjiF.
            .BoIIFi%FFFF%iF. .Bp??FitiiiitiF. .UBBBFiVQQQQViF. ..-llFiVQQQQViF.
            .....FijjjjjjiF. .....vgvvvvvvgv. .....TkQQQQQQkT. ................
        }
        similar,24 {
            ........................ ........................ ..T9JJJJJJJJJJ9T........ ..+BBBBBBBBBBBB+........
            .5BxIIIIIIIIIIxB5....... .UBoIIIIIIIIIIoBU....... .UBoIIIIIIIIIIoBU....... .UBoIIIIIV%%%%Q0=kkkq...
            .UBoIIIIvFFFFFFFFFFFFv.. .UBoIIIiFQttttttttttQF/. .UBoIII%FijjjjjjjjjjiFk. .UBoIII%FijjjjjjjjjjiFk.
            .UBoIII%FijQggggggQjiFk. .UBoIII%FijQggggggQjiFk. .5BxIII%FijjjjjjjjjjiFk. ..+BBBB0FijtVVVVVVtjiFk.
            ..T9JJJ=FijgFFFFFFgjiFk. .......kFijtVVVVVVtjiFk. .......kFijjjjjjjjjjiFk. .......qF%jjjjjjjjjj%Fq.
            .......TgFFFFFFFFFFFFgT. ........-kvvvvvvvvvvk-.. ........................ ........................
        }
        settings,16 {
            ................ ......UBBU...... ...9:P+99+P:9... ..9u:BJ--JB:u9..
            ..::........::.. ..PB..!WW!..BP.. .U+J.!DhhD!.J+U. .B9-.WhIIhW.-9B.
            .B9-.WhIIhW.-9B. .U+J.!DhhD!.J+U. ..PB..!WW!..BP.. ..::........::..
            ..9u:BJ--JB:u9.. ...9:P+99+P:9... ......UBBU...... ................
        }
        settings,24 {
            ........................ .........T9UU9T......... .........CBBBBC......... .....5J-.JBllBJ.-J5.....
            ....5BBu+BN..NB+uBB5.... ...5BN5NuUl..lUuN5NB5... ...JB5..T......T..5BJ... ...-uN.....ee.....Nu-...
            ....+uT..MzDDzM..Tu+.... .TCJBU..MDz44zDM..UBJCT. .9BBNl..zz3II3zz..lNBB9. .UBl...eD4IIII4De...lBU.
            .UBl...eD4IIII4De...lBU. .9BBNl..zz3II3zz..lNBB9. .TCJBU..MDz44zDM..UBJCT. ....+uT..MzDDzM..Tu+....
            ...-uN.....ee.....Nu-... ...JB5..T......T..5BJ... ...5BN5NuUl..lUuN5NB5... ....5BBu+BN..NB+uBB5....
            .....5J-.JBllBJ.-J5..... .........CBBBBC......... .........T9UU9T......... ........................
        }
        inspect,16 {
            ................ ..5l.......PP... .bBu5PPPPPUBB9.. .BBBBBBBBBBBBJ..
            .9Bb......PuuP.. ..BP.......JJ... ..BP.......552c. ..BP........2@G2
            ..BP.......2@GS. ..BP2cT...2@GS.. .PBUcG*T.2@GS... .uBBP*G*2@GS....
            .uBBPT*GGGS..... .PJ9..T*GS...... ........2....... ................
        }
        inspect,24 {
            ........................ ........................ ..-99-..........-99-.... .-uBBu-........-uBBu-...
            .9BBBBuNNNNNNNNuBBBB9... .9BBBBuNNNNNNNNuBBBB9... .-uBBu-........-uBBu-... ..-uu-..........-uu-....
            ...NN............NN..... ...NN............JJ.-S-. ...NN..............-YG*. ...NN.............-YGG*.
            ...NN............-YGGY-. ...NN...........-YGGY-.. ...NN.-**-.....-YGGY-... ..-uu-SGGY-...-YGGY-....
            .-uBBulYGGY-.-YGGY-..... .9BBBB9-YGGYlYGGY-...... .9BBBB9.-YGGGGGY-....... .-uBBu-..-YGGGY-........
            ..-99-....-YGY-......... ...........-S-.......... ........................ ........................
        }
        refmap,16 {
            ................ ..PPPPPPPPPPPP.. .UBBBBBBBBBBBBU. .BfIIIIII^IIIfB.
            .BoIIIIIIW6IIoB. .BoZKKKKK6DKIoB. .BoZKKKKKKKhIoB. .BoIIIIIIIIIIoB.
            .BoIIIIIIIIIIoB. .BoI%QQQQQQQioB. .BoIQFvQQQQQioB. .BoIIQvIIIIIIoB.
            .BfIII?IIIIIIfB. .UBBBBBBBBBBBBU. ..PPPPPPPPPPPP.. ................
        }
        refmap,24 {
            ........................ ........................ ...lCCCCCCCCCCCCCCCCl... ..9BBBBBBBBBBBBBBBBBB9..
            .lB+ffffffffffffffff+Bl. .CBfIIIIIIIIIIwIIIIIfBC. .CBfIIIIIIIIIwD6IIIIfBC. .CBfIIIIIIIIII6D6IIIfBC.
            .CBfI4zzzzzzzzzDDKIIfBC. .CBfI4zzzzzzzzzzz4IIfBC. .CBfIIIIIIIIIIIIIIIIfBC. .CBfIIIIIIIIIIIIIIIIfBC.
            .CBfIIIIIIIIIIIIIIIIfBC. .CBfIIIIIIIIIIIIIIIIfBC. .CBfIIQgggggggggggQIfBC. .CBfIIQFFgggggggggQIfBC.
            .CBfIIIQFQIIIIIIIIIIfBC. .CBfIIIIQFVIIIIIIIIIfBC. .CBfIIIIIVIIIIIIIIIIfBC. .lB+ffffffffffffffff+Bl.
            ..9BBBBBBBBBBBBBBBBBB9.. ...lCCCCCCCCCCCCCCCCl... ........................ ........................
        }
        bom,16 {
            ................ .TJbbbbbbbbJT... .UNppppppppNU... .JmAAAAAAAAmJ...
            .J:HHHHHHHH:J... .JBBBBBBBBBBJ... .JmAHNAAAAAmJlY2 .JmAHNAAAAAm:YGS
            .JmAHNAAAAAmGG8. .JmAHNsG8AA*Gc.. .JmAHNsYG87G*... .JmAHNAsYGGGJ...
            .JmAHNAAsYY:J... .UNpmupppppNU... .TJbbbbbbbbJT... ................
        }
        bom,24 {
            ........................ ........................ ..T:BBBBBBBBBBBBB:T..... ..JB:mmmmmmmmmmm:BJ.....
            ..NNAAAAAAAAAAAAANN..... ..NNAAAAAAAAAAAAANN..... ..NNAAAAAAAAAAAAANN..... ..NBNNNNNNNNNNNNNBN.....
            ..NBNNNBBNNNNNNNNBN..... ..NNAAANNAAAAAAAANN.T77T ..NNAAANNAAAAAAAANN.*GG2 ..NNAAANNAAAAAAAANN7GGYT
            ..NNAAANNAAAAAAAANyGGY-. ..NNAAANNA_8sAAAA,GG@l.. ..NNAAANNAYG@sAARGG@2... ..NNAAANNAcGG@s_GGG2....
            ..NNAAANNAA7GG@@GG,..... ..NNAAANNAAA7GGGGyN..... ..NNAAANNAAAA7GG8NN..... ..NNAAANNAAAAA~~ANN.....
            ..JB:mmuummmmmmm:BJ..... ..T:BBBBBBBBBBBBB:T..... ........................ ........................
        }
    }
}
# END VECTOR ASSETS

# In Tk 8.4 a new blank photo is transparent. Populate only contiguous runs
# of artwork so the hover and checked button backgrounds remain visible.
proc ::QuickToolbarIcons::Photo {name id size} {
    variable Keys; variable PhotoPalette; variable Pixels
    if {$name eq "" || [lsearch -exact $Keys $id] < 0 ||
        ($size ne "16" && $size ne "24")} {
        error "Invalid toolbar photo name, action or size"
    }
    if {[lsearch -exact [image names] $name] >= 0} {
        if {[image type $name] ne "photo"} {error "Not a photo: $name"}
        $name configure -width $size -height $size
        $name blank
    } else {
        image create photo $name -width $size -height $size
    }
    array set colors $PhotoPalette
    set y 0
    foreach row $Pixels($id,$size) {
        foreach positions [regexp -all -inline -indices {[^.]+} $row] {
            foreach {left right} $positions break
            set run {}
            foreach ch [split [string range $row $left $right] ""] {
                lappend run "#$colors($ch)"
            }
            $name put [list $run] -to $left $y
        }
        incr y
    }
    return $name
}

proc ::QuickToolbarIcons::Path {directory key size} {
    variable Keys
    if {$directory eq "" || [lsearch -exact $Keys $key] < 0 ||
        ($size ne "16" && $size ne "24")} {
        error "Invalid toolbar icon path or size"
    }
    return [file join $directory "$key$size.bmp"]
}

proc ::QuickToolbarIcons::Bitmap {key size} {
    variable Palette; variable Pixels
    # Both widths give DWORD-aligned 24-bit scan lines. BI_RGB stores
    # bottom-to-top in BGR order, using a 14 + 40 byte header.
    set rows {}
    foreach row $Pixels($key,$size) {set rows "$row$rows"}
    set body [binary format H* [string map $Palette $rows]]
    set bytes [expr {$size * $size * 3}]
    if {[string length $body] != $bytes} {error "Invalid icon $key ($size)"}
    set result [binary format a2iiiiiissiiiiii BM [expr {54+$bytes}] 0 54 40 $size $size 1 24 0 $bytes 0 0 0 0]
    append result $body
    return $result
}

proc ::QuickToolbarIcons::Matches {path data} {
    if {![file exists $path]} {return 0}
    if {[file type $path] ne "file"} {error "Not a regular toolbar icon file: $path"}
    if {[file size $path] != [string length $data]} {return 0}
    set f [open $path r]
    set failed [catch {
        fconfigure $f -translation binary
        set contents [read $f [string length $data]]
    } message]
    close $f
    if {$failed} {error $message}
    return [expr {$contents eq $data}]
}

proc ::QuickToolbarIcons::Ensure {directory} {
    variable Keys
    if {$directory eq ""} {error "Missing toolbar icon cache directory"}
    file mkdir $directory
    foreach key $Keys {
        foreach size {16 24} {
            set path [Path $directory $key $size]
            set data [Bitmap $key $size]
            if {[Matches $path $data]} {continue}
            # Multiple Capture processes may start together. Only publish
            # complete files, and accept an identical file from another writer.
            set staging "$path.[pid]-[clock clicks].tmp"
            set f [open $staging {WRONLY CREAT EXCL}]
            if {[catch {
                fconfigure $f -translation binary
                puts -nonewline $f $data
                close $f; set f ""
                file rename -force -- $staging $path
            } message]} {
                if {$f ne ""} {catch {close $f}}
                catch {file delete -- $staging}
                if {![Matches $path $data]} {error $message}
            }
        }
    }
    return $directory
}
# END MODULE: 09 NATIVE TOOLBAR ICONS

# ============================================================================
# BEGIN MODULE: 10 NATIVE CAPTURE TOOLBAR
# Development source: src/OrCADNativeToolbar.tcl
# ============================================================================
# Native Capture toolbar. Follow capObjectAlignmentInit.tcl, never edit Cadence XML.
namespace eval ::QuickPreferences {}
proc ::QuickPreferences::Path {file} {
    set family "tcl-[info tclversion]"
    # Capture may source the plugin by its filename after changing directories.
    foreach path [list $::OrCADQuickTools::ScriptDirectory [info nameofexecutable]] {
        if {$path ne "" && ![catch {file normalize $path} absolute] &&
            [regexp -nocase {(16\.6|17\.4)([/\\]|$)} $absolute match version]} {
            set family $version
            break
        }
    }
    return [::OrCADQuickTools::PreferencePath [file join $family $file]]
}
proc ::QuickPreferences::Read {file} {
    set channel [open $file r]
    set failed [catch {
        fconfigure $channel -encoding utf-8 -translation lf
        set data [read $channel 65537]
        if {[string length $data] > 65536} {error "\u8BBE\u7F6E\u6587\u4EF6\u8FC7\u5927\u3002"}
    } reason]
    close $channel
    if {$failed} {error $reason}
    return $data
}
proc ::QuickPreferences::Write {file data} {
    if {$file eq ""} {error "\u627E\u4E0D\u5230\u53EF\u5199\u7684\u7528\u6237\u914D\u7F6E\u76EE\u5F55\u3002"}
    if {[file isdirectory $file]} {error "\u8BBE\u7F6E\u8DEF\u5F84\u5DF2\u88AB\u76EE\u5F55\u5360\u7528\u3002"}
    file mkdir [file dirname $file]
    set temp "$file.[pid]-[clock clicks].tmp"
    set channel [open $temp {WRONLY CREAT EXCL}]
    if {[catch {
        fconfigure $channel -encoding utf-8 -translation lf
        puts -nonewline $channel $data
        close $channel; set channel ""
        if {[Read $temp] ne $data} {error "\u4FDD\u5B58\u540E\u6821\u9A8C\u5931\u8D25\u3002"}
        file rename -force $temp $file
    } reason]} {
        if {$channel ne ""} {catch {close $channel}}
        catch {file delete -- $temp}
        error $reason
    }
}

namespace eval ::QuickToolbar {
    variable Title "OrCAD Quick Tools"
    foreach {name initial} {Ready 0 Enabled 1 Pending {} State idle Running 0 ToggleSerial 0} {
        if {![info exists $name]} {variable $name $initial}
    }
    unset name initial
    variable Preference [::QuickPreferences::Path toolbar.enabled]
    variable Button
    variable Registered
}

# Map icons to commands, never accelerators. Native Signals needs the pointer on a wire.
proc ::QuickToolbar::Items {} {
    foreach item [::OrCADQuickTools::EffectiveActions] {set commands([lindex $item 4]) $item}
    set buttons {}
    foreach item [::OrCADQuickTools::Catalog] {
        foreach {id group label command} $item break
        set callbacks($id) $command
        set labels($id) $label
    }
    foreach id [::QuickWorkspace::Visible] {
        if {$id eq "settings"} {
            lappend buttons [list settings $labels(settings) ::QuickToolsHelp::Enabler $callbacks(settings)]
            continue
        }
        set callback $callbacks($id)
        set row $commands($callback)
        set hint [lindex $row 2]
        if {[lindex $row 1] ne ""} {append hint "  ([lindex $row 1])"}
        lappend buttons [list $id $hint [lindex $row 3] $callback]
    }
    return $buttons
}
proc ::QuickToolbar::Available {} {
    foreach method {::InsertXMLToolbar ::LoadCustomToolBar ::RegisterAction} {
        if {![llength [info commands $method]]} {return 0}
    }
    return 1
}
proc ::QuickToolbar::Always {args} {return true}
proc ::QuickToolbar::CanRun {id args} {
    variable Button; variable Running
    if {$Running || $::QuickPick::Busy || ![info exists Button($id)]} {return false}
    if {$id eq "help" || $id eq "settings"} {return true}
    if {[::QuickPick::Supports $id]} {
        if {[::QuickPick::Active] eq $id} {return true}
        if {[::QuickPick::Page] eq ""} {return false}
        return [expr {$::PartPreview::Registered || [::QuickPick::Eligible $id]}]
    }
    if {$id ne "allpins" && ([catch {IsSchematicViewActive} active] || !$active)} {return false}
    set check [lindex $Button($id) 2]
    if {[catch {$check} ok] || !$ok} {return false}
    return true
}
proc ::QuickToolbar::IsChecked {id args} {
    if {[::QuickPick::Active] ne ""} {return [expr {[::QuickPick::Active] eq $id}]}
    if {![info exists ::ReferenceCopy::Mode]} {return 0}
    return [expr {($id eq "replace" && $::ReferenceCopy::Mode eq "replace") ||
                  ($id eq "accumulate" && $::ReferenceCopy::Mode eq "add")}]
}
proc ::QuickToolbar::Run {id args} {
    variable Button; variable Running
    if {![CanRun $id]} {return}
    set Running 1
    set callback [lindex $Button($id) 3]
    set failed [catch {
        if {[::QuickPick::Supports $id]} {
            ::QuickPick::Click $id
        } else {
            ::QuickPick::Cancel
            ::QuickToolsHelp::Invoke $callback
        }
    } reason]
    if {$failed} {::QuickPick::Cancel}
    set Running 0
    if {$failed} {
        Trace $reason {ERROR toolbar command failed}
        ::OrCADQuickTools::Log "\u5DE5\u5177\u680F\u64CD\u4F5C\u5931\u8D25\u3002$reason"
    }
}
# Capture expects one Tcl command name per action, not a script with arguments.
proc ::QuickToolbar::Bind {kind id} {
    variable Registered
    set tag [join [list OrCADQT $kind $id] _]
    if {![info exists Registered($tag)]} {
        set alias "::QuickToolbar::$tag"
        interp alias {} $alias {} ::QuickToolbar::$kind $id
        RegisterAction $tag ::QuickToolbar::Always "" $alias ""
        set Registered($tag) 1
    }
    return $tag
}
proc ::QuickToolbar::MakeRecords {dir} {
    variable Button; variable Title
    set neighbor "Draw"
    if {[package vcompare [info tclversion] 8.6] >= 0} {set neighbor "Draw Electrical"}
    set records [list [list ToolBar $Title "" "" RIGHT $neighbor true false]]
    foreach item [Items] {
        foreach {id hint check callback} $item break
        set Button($id) $item
        foreach size {16 24} {
            set path [::QuickToolbarIcons::Path $dir $id $size]
            if {![file isfile $path]} {error "\u7F3A\u5C11\u5DE5\u5177\u680F\u56FE\u6807 $id ($size)\u3002"}
            set bmp($size) [file nativename $path]
        }
        set row [list ToolBarItem $Title "OrCADQT_$id" false true "" "" "" "" "" \
            $bmp(16) "" $bmp(24) "" "" "" [Bind Run $id] [Bind CanRun $id] $hint $hint "" ""]
        if {$id eq "replace" || $id eq "accumulate" || [::QuickPick::Supports $id]} {lappend row [Bind IsChecked $id]}
        lappend records $row
    }
    return $records
}
proc ::QuickToolbar::Trace {message {safe ""}} {
    catch {
        set path [::OrCADQuickTools::TempPath OrCADQuickTools-Toolbar.log]
        ::QuickLog::Write $path $message $safe
    }
}
proc ::QuickToolbar::NativeId {} {
    variable Title
    if {[catch {GetToolbarId $Title} id] || ![string is integer -strict $id] || $id <= 0} {return 0}
    return $id
}
proc ::QuickToolbar::InsertNative {} {
    variable Title
    if {![Available] || ![llength [info commands ::GetToolbarId]]} {error "native API unavailable"}
    set dir [::OrCADQuickTools::PreferencePath [file join icons native-v1]]
    if {$dir eq ""} {error "\u65E0\u6CD5\u786E\u5B9A\u56FE\u6807\u7F13\u5B58\u76EE\u5F55\u3002"}
    ::QuickToolbarIcons::Ensure $dir
    set records [MakeRecords $dir]
    # Capture 16.6 can return 0 without raising Tcl errors. Reloading an
    # empty definition can disturb the layout of the existing Draw bar.
    set result [InsertXMLToolbar [lindex $records 0]]
    if {$result eq "0" && ![catch {FindXMLToolbar $Title} found] && $found eq "0"} {
        error "InsertXMLToolbar=0 FindXMLToolbar=0"
    }
    foreach row [lrange $records 1 end] {
        if {[InsertXMLToolbar $row] eq "0"} {error "Rejected button [lindex $row 2]"}
    }
    LoadCustomToolBar
    set id [NativeId]
    if {!$id} {error "GetToolbarId=0 after LoadCustomToolBar"}
    Trace "native id=$id"
}
proc ::QuickToolbar::ShowPalette {{attempt 0} {ticket {}}} {
    variable State; variable Pending; variable Enabled
    set Pending ""
    if {!$Enabled} {return 0}
    set State opening
    set area {}
    set tkFailed [catch {::QuickPalette::EnsureTk} tkError]
    if {!$tkFailed} {set area [::QuickPalette::Bounds]}
    # Wait for the GUI libraries or host frame without inserting native rows again.
    if {$attempt < 3 && ($tkFailed || ($area eq "" && [file isfile $::QuickPalette::Helper]))} {
        if {$tkFailed} {Trace "waiting for Tk: $tkError"}
        set State waiting
        set Pending [after 400 [list ::QuickToolbar::ShowPalette [expr {$attempt+1}] $ticket]]
        return 0
    }
    if {[catch {
        if {$tkFailed} {error "\u65E0\u6CD5\u52A0\u8F7D Tk\u3002$tkError"}
        if {$area eq ""} {
            Trace "frame area unavailable, using monitor bounds"
            set area [::NetNavigator::WorkArea .]
        }
        ::QuickPalette::Show $area $ticket
    } reason]} {
        set State failed
        catch {::QuickPalette::Hide}
        Trace "palette error: $reason" {ERROR toolbar palette failed}
        ::OrCADQuickTools::Log "\u5FEB\u6377\u5DE5\u5177\u680F\u6253\u5F00\u5931\u8D25\u3002$reason"
        return 0
    }
    set State palette
    Trace "palette visible"
    return 1
}
proc ::QuickToolbar::Load {{ticket {}}} {
    variable Pending; variable Enabled; variable State
    if {!$Enabled || $State ne "idle"} {return}
    set Pending ""
    Trace "start v$::QuickToolsHelp::ToolsVersion Tcl [info patchlevel]"
    set State inserting
    if {[catch {InsertNative} reason]} {
        Trace "native unavailable: $reason"
        ShowPalette 0 $ticket
    } else {
        set State loaded
    }
}
proc ::QuickToolbar::Toggle {args} {
    variable ToggleSerial
    incr ToggleSerial
    ApplyToggle {}
}
# Only the switch inside the settings dialog may restore its own window.
# Each new request supersedes callbacks from an earlier show/hide cycle.
proc ::QuickToolbar::ToggleSettings {w} {
    variable ToggleSerial
    set ticket [list $w [winfo id $w] [incr ToggleSerial]]
    ApplyToggle $ticket
    return $ticket
}
proc ::QuickToolbar::ApplyToggle {ticket} {
    variable State; variable Enabled; variable Preference; variable Pending; variable Title
    if {$State eq "inserting" || $State eq "opening"} {return}
    set requested [expr {!$Enabled}]
    if {$State eq "failed" || ($State eq "palette" && ![::QuickPalette::Visible]) ||
        ($State eq "loaded" && ![NativeId])} {
        set requested 1
    }
    set old $Enabled
    if {[catch {::QuickPreferences::Write $Preference $requested} reason]} {
        Trace $reason {ERROR toolbar preference write failed}
        ::OrCADQuickTools::Log "\u5DE5\u5177\u680F\u8BBE\u7F6E\u672A\u4FDD\u5B58\u3002$reason"
        return
    }
    if {!$requested} {::QuickPick::Cancel}
    set Enabled $requested
    if {$Pending ne ""} {after cancel $Pending; set Pending ""}
    if {$State eq "loaded" && [NativeId]} {
        if {[catch {Menu "View::Toolbar::$Title"} reason]} {
            Trace "native toggle error: $reason" {ERROR native toolbar toggle failed}
            ::OrCADQuickTools::Log "\u8BF7\u4ECE View > Toolbar > $Title \u5207\u6362\u3002$reason"
        }
    } elseif {$State eq "idle"} {
        if {$Enabled} {Load $ticket}
    } elseif {$Enabled} {
        ShowPalette 0 $ticket
    } else {
        ::QuickPalette::Hide
        Trace "palette hidden"
    }
    if {$State eq "failed" && $old != $Enabled} {
        set Enabled $old
        catch {::QuickPreferences::Write $Preference $old}
    }
}
proc ::QuickToolbar::Initialize {} {
    variable Ready; variable Enabled; variable Preference; variable Pending
    if {$Ready || ![llength [info commands ::RegisterAction]]} {return}
    set Ready 1
    if {[file isfile $Preference]} {
        if {[catch {set value [string trim [::QuickPreferences::Read $Preference]]} reason]} {
            Trace $reason {WARN toolbar preference read failed}
            puts "\u5DE5\u5177\u680F\u914D\u7F6E\u8BFB\u53D6\u5931\u8D25\u3002$reason"
        } elseif {$value eq "0" || $value eq "1"} {set Enabled $value}
    }
    # Some startup scripts are sourced before all UI commands are ready.
    if {$Enabled && ([Available] || [llength [info commands ::IsSchematicViewActive]])} {
        set Pending [after idle ::QuickToolbar::Load]
    }
}
# END MODULE: 10 NATIVE CAPTURE TOOLBAR

# ============================================================================
# BEGIN MODULE: 11 USER SHORTCUT SETTINGS
# Development source: src/OrCADShortcutSettings.tcl
# ============================================================================
# Shortcut overrides only. No Tcl source/eval of settings or imported data.
# The installer/Toolbox profile remains authoritative for the initial defaults.
namespace eval ::QuickKeys {
    variable Preference [::QuickPreferences::Path hotkeys.oqkeys]
    if {![info exists Active]} {variable Active {}}
    if {![info exists Initialized]} {variable Initialized 0}
}
proc ::QuickKeys::Normalize {key {action ""}} {
    if {$key eq ""} {return ""}
    if {[string length $key] > 45 || [regexp {[^A-Za-z0-9 +]} $key]} {
        error "\u8BF7\u4F7F\u7528 Ctrl \u6216 Alt \u642D\u914D\u5B57\u6BCD\u3001\u6570\u5B57\u6216 F1\u2013F12\uFF0C\u53EF\u52A0 Shift\u3002"
    }
    set parts [split $key +]
    set last [string toupper [string trim [lindex $parts end]]]
    if {![regexp {^([A-Z0-9]|F[1-9]|F1[0-2])$} $last]} {
        error "\u8BF7\u4F7F\u7528\u5B57\u6BCD\u3001\u6570\u5B57\u6216 F1\u2013F12\u3002"
    }
    foreach part [lrange $parts 0 end-1] {
        set modifier [string totitle [string trim $part]]
        if {[lsearch -exact {Ctrl Alt Shift} $modifier]<0 || [info exists used($modifier)]} {
            error "\u4FEE\u9970\u952E\u65E0\u6548\u6216\u91CD\u590D\uFF0C\u8BF7\u4F7F\u7528 Ctrl\u3001Alt\u3001Shift\u3002"
        }
        set used($modifier) 1
    }
    if {![info exists used(Ctrl)] && ![info exists used(Alt)]} {error "\u7EC4\u5408\u952E\u9700\u5305\u542B Ctrl \u6216 Alt\u3002"}
    set result ""
    foreach modifier {Ctrl Alt Shift} {
        if {[info exists used($modifier)]} {append result "$modifier+"}
    }
    append result $last
    # The only exception to the reserved Find key is the schematic locator.
    if {$result eq "Ctrl+F" && $action eq "Locate Parts By Reference"} {return $result}
    if {[lsearch -exact {Alt+F4 Ctrl+A Ctrl+C Ctrl+F Ctrl+N Ctrl+O Ctrl+P Ctrl+S Ctrl+V Ctrl+W Ctrl+X Ctrl+Y Ctrl+Z} $result]>=0} {
        error "$result \u662F\u5E38\u7528\u7CFB\u7EDF\u6216\u7F16\u8F91\u5FEB\u6377\u952E\uFF0C\u8BF7\u6362\u4E00\u4E2A\u7EC4\u5408\u3002"
    }
    return $result
}

proc ::QuickKeys::Apply {definitions overrides} {
    if {[llength $overrides] % 2} {error "\u5FEB\u6377\u952E\u8BB0\u5F55\u4E0D\u5B8C\u6574\u3002"}
    foreach row $definitions {set known([lindex $row 0]) 1}
    foreach {name key} $overrides {
        if {![info exists known($name)]} {error "\u5FEB\u6377\u952E\u65B9\u6848\u5305\u542B\u672A\u77E5\u64CD\u4F5C\u3002"}
        if {[info exists user($name)]} {error "\u5FEB\u6377\u952E\u65B9\u6848\u4E2D\u6709\u91CD\u590D\u64CD\u4F5C\u3002"}
        set user($name) [Normalize $key $name]
    }
    set result {}
    foreach row $definitions {
        foreach {name key label} [lrange $row 0 2] break
        if {[info exists user($name)]} {
            set key $user($name)
            lset row 1 $key
        }
        if {$key ne ""} {
            set token [string toupper $key]
            if {[info exists used($token)]} {error "$key \u91CD\u590D\u3002\u8BF7\u5148\u89E3\u9664\u201C$used($token)\u201D\u6216\u201C$label\u201D\u7684\u7ED1\u5B9A\u3002"}
            set used($token) $label
        }
        lappend result $row
    }
    return $result
}
proc ::QuickKeys::Encode {overrides} {
    Apply [::OrCADQuickTools::Defaults] $overrides
    return [list OrCADQuickTools-Keys-1 $overrides]
}
proc ::QuickKeys::Decode {data} {
    if {[string length $data]>65536 || [llength $data]!=2 || [lindex $data 0] ne "OrCADQuickTools-Keys-1"} {
        error "\u8BF7\u9009\u62E9\u6709\u6548\u7684 Quick Tools \u5FEB\u6377\u952E\u65B9\u6848\u3002"
    }
    set overrides [lindex $data 1]
    Apply [::OrCADQuickTools::Defaults] $overrides
    return $overrides
}
proc ::QuickKeys::Save {overrides} {
    variable Preference
    set data [Encode $overrides]
    ::QuickPreferences::Write $Preference $data
}
proc ::QuickKeys::Saved {} {
    variable Preference
    if {$Preference eq "" || ![file exists $Preference]} {return {}}
    return [Decode [::QuickPreferences::Read $Preference]]
}
proc ::QuickKeys::Initialize {} {
    variable Initialized; variable Active
    if {$Initialized} {return}
    set Initialized 1
    if {[catch {set Active [Saved]} reason]} {
        set Active {}
        puts "\u672C\u5730\u5FEB\u6377\u952E\u65B9\u6848\u65E0\u6548\uFF0C\u5DF2\u4F7F\u7528\u5B89\u88C5\u65B9\u6848\u3002$reason"
    }
}
proc ::QuickKeys::ChangeList {rows {all 0}} {
    set result {}
    foreach row [::OrCADQuickTools::Defaults] {set base([lindex $row 0]) [lindex $row 1]}
    foreach row $rows {
        set id [lindex $row 0]; set key [lindex $row 1]
        if {$all || $base($id) ne $key} {lappend result $id $key}
    }
    return $result
}
proc ::QuickKeys::Label {key} {
    if {$key eq ""} {return "\u672A\u7ED1\u5B9A"}
    return $key
}

# Use only classic Tk controls. Capture 16.6 has no ttk.
namespace eval ::QuickKeys {
    variable Window .orcadQuickKeys
    if {![info exists Editing]} {variable Editing -1}
    variable Base
    variable Draft
    variable LastFile
}

proc ::QuickKeys::Note {message {bad 0}} {
    variable Window
    set color #325573
    if {$bad} {set color #ab2929}
    $Window.note.text configure -text $message -fg $color
}
proc ::QuickKeys::Paint {} {
    variable Window; variable Base; variable Draft; variable Editing
    variable Current; variable EditMode
    set body $Window.view.rows
    for {set i 0} {$i < [llength $Draft]} {incr i} {
        set key [lindex $Draft $i 1]
        if {!$EditMode} {set key [lindex $Current $i 1]}
        set fg #145695
        set bg #e9f2fc
        set value [Label $key]
        if {$key eq ""} {set fg #625f5d; set bg #eeeeef}
        if {$key ne [lindex $Current $i 1]} {set fg #924706; set bg #fff1d7}
        if {$i == $Editing} {set fg white; set bg #125da5; set value "\u6309\u4E0B\u7EC4\u5408\u952E\u2026"}
        $body.k$i configure -text $value -fg $fg -bg $bg -activebackground $bg -activeforeground $fg
        set same [expr {$key eq [lindex $Base $i 1]}]
        $body.reset$i configure -state [expr {$same ? "disabled" : "normal"}]
        $body.clear$i configure -state [expr {$key eq "" ? "disabled" : "normal"}]
    }
}
proc ::QuickKeys::Start {i} {
    variable Window; variable Editing
    variable EditMode
    if {!$EditMode} {Customize 1}
    set Editing $i
    Paint
    focus $Window.view.rows.k$i
    Note "\u540C\u65F6\u6309\u4E0B Ctrl \u6216 Alt \u548C\u5B57\u6BCD\u3001\u6570\u5B57\u6216 F1\u2013F12\uFF0C\u53EF\u52A0 Shift\u3002Esc \u53D6\u6D88\u5F55\u5165\u3002"
}
proc ::QuickKeys::Cancel {} {
    variable Window; variable Editing
    if {$Editing < 0} {Close; return}
    set Editing -1
    Paint
    Note "\u5DF2\u53D6\u6D88\u5F55\u5165\u3002"
}
proc ::QuickKeys::Change {i key} {
    variable Editing; variable Base; variable Draft
    variable EditMode; variable Page
    if {!$EditMode && $Page eq "keys"} {Customize 1}
    set candidate $Draft
    if {[catch {
        set key [Normalize $key [lindex $candidate $i 0]]
        lset candidate $i 1 $key
        set candidate [Apply $Base [ChangeList $candidate]]
    } reason]} {
        if {$Editing >= 0} {
            $::QuickKeys::Window.view.rows.k$Editing configure -bg #ffdfdf -fg #942228
        }
        Note $reason 1
        return
    }
    set Draft $candidate; set Editing -1
    Paint
    variable Query
    if {[string trim $Query] ne ""} {Filter}
    if {$key eq "Ctrl+F"} {
        Note "\u4FDD\u5B58\u5E76\u91CD\u542F\u540E\uFF0C\u8BF7\u5728\u539F\u7406\u56FE\u9875\u8BD5\u7528 Ctrl+F\u3002\u539F\u751F\u67E5\u627E\u53EF\u4ECE Edit > Find \u6253\u5F00\u3002"
    } elseif {[lsearch -exact {Ctrl+Alt+F6 Ctrl+F4 Ctrl+F6 Ctrl+R Ctrl+E Alt+F Alt+E Alt+T Alt+V Alt+H} $key]>=0} {
        Note "$key \u53EF\u80FD\u4E0E Capture \u6216\u7A97\u53E3\u83DC\u5355\u51B2\u7A81\uFF0C\u8BF7\u5728\u91CD\u542F\u540E\u68C0\u67E5\u3002\u4E5F\u53EF\u4EE5\u53D6\u6D88\u7ED1\u5B9A\u3002" 1
    } else {
        Note "\u4FEE\u6539\u5C1A\u672A\u4FDD\u5B58\u3002\u4FDD\u5B58\u5E76\u91CD\u542F Capture \u540E\u751F\u6548\u3002"
    }
}
proc ::QuickKeys::Press {i symbol state code} {
    variable Editing
    if {$symbol eq "Escape"} {Cancel; return}
    if {$Editing != $i} {
        if {$symbol eq "Return" || $symbol eq "space"} {Start $i}
        return
    }
    if {[regexp {^(Control|Alt|Shift|Meta|Super|Win)_[LR]$|^ISO_Level3_Shift$} $symbol]} {return}
    set key ""
    if {$state & 4} {append key Ctrl+}
    # Windows Tk reports Alt as 0x20000; some Tk builds use Mod1.
    if {$state & 0x20008} {append key Alt+}
    if {$state & 1} {append key Shift+}
    if {$code>=48 && $code<=57} {set symbol [format %c $code]}
    if {$code>=65 && $code<=90} {set symbol [format %c $code]}
    Change $i "$key$symbol"
}
proc ::QuickKeys::Defaults {} {
    variable Base; variable Draft; variable Editing
    set Editing -1; set Draft $Base
    ClearFilter
    Paint
    Note "\u5DF2\u6062\u590D\u5230\u5B89\u88C5\u65B9\u6848\u3002\u70B9\u51FB\u201C\u4FDD\u5B58\u5FEB\u6377\u952E\u201D\u540E\u91CD\u542F Capture \u751F\u6548\u3002"
}
proc ::QuickKeys::ImportFile {file} {
    variable Base; variable Draft; variable Editing
    set incoming [Decode [::QuickPreferences::Read $file]]
    Customize 1
    set Draft [Apply $Base $incoming]
    set Editing -1
    ClearFilter
    Paint
    Note "\u5DF2\u8F7D\u5165\u5FEB\u6377\u952E\u3002\u786E\u8BA4\u65E0\u8BEF\u540E\u8BF7\u4FDD\u5B58\u5E76\u91CD\u542F Capture\u3002"
}
proc ::QuickKeys::ExportFile {file} {
    variable Preference; variable Draft
    if {![string equal -nocase [file extension $file] ".oqkeys"] ||
        [string equal -nocase [file normalize $file] [file normalize $Preference]]} {
        error "\u8BF7\u53E6\u5B58\u4E3A\u72EC\u7ACB\u7684 .oqkeys \u65B9\u6848\u6587\u4EF6\u3002"
    }
    ::QuickPreferences::Write $file [Encode [ChangeList $Draft 1]]
    Note "\u5DF2\u5BFC\u51FA\u5F53\u524D\u5217\u8868\u3002\u65B9\u6848\u4EC5\u5305\u542B\u64CD\u4F5C\u540D\u79F0\u548C\u5FEB\u6377\u952E\u3002"
}
proc ::QuickKeys::Choose {operation} {
    variable Window
    set types [list [list "\u5FEB\u6377\u952E\u65B9\u6848" .oqkeys]]
    if {[catch {
        if {$operation eq "import"} {
            set file [tk_getOpenFile -parent $Window -title "\u5BFC\u5165\u5FEB\u6377\u952E" -filetypes $types]
            if {$file ne ""} {ImportFile $file}
        } else {
            set file [tk_getSaveFile -parent $Window -title "\u5BFC\u51FA\u5FEB\u6377\u952E" -filetypes $types \
                -initialfile OrCADQuickTools.oqkeys -defaultextension .oqkeys]
            if {$file ne ""} {ExportFile $file}
        }
    } reason]} {Note "\u65E0\u6CD5\u5904\u7406\u6B64\u65B9\u6848\u3002$reason" 1}
}
proc ::QuickKeys::Snapshot {} {
    variable Preference
    if {![file exists $Preference]} {return [list absent]}
    return [list exists [::QuickPreferences::Read $Preference]]
}
proc ::QuickKeys::Commit {} {
    variable Window; variable Draft; variable LastFile; variable Editing; variable Page
    if {$Editing >= 0} {Note "\u8BF7\u5148\u5B8C\u6210\u7EC4\u5408\u952E\u5F55\u5165\uFF0C\u6216\u6309 Esc \u53D6\u6D88\u5F55\u5165\u3002" 1; return}
    if {[catch {
        if {[Snapshot] ne $LastFile} {error "\u8BBE\u7F6E\u5DF2\u88AB\u5176\u4ED6\u7A97\u53E3\u4FEE\u6539\uFF0C\u8BF7\u91CD\u65B0\u6253\u5F00\u6B64\u7A97\u53E3\u3002"}
        Save [ChangeList $Draft]
    } reason]} {
        Customize 1
        Note "\u672A\u4FDD\u5B58\u3002$reason" 1
        return
    }
    destroy $Window
    ::OrCADQuickTools::Log "\u5FEB\u6377\u952E\u5DF2\u4FDD\u5B58\u3002\u8BF7\u91CD\u542F\u5F53\u524D\u7248\u672C\u7684 Capture \u4F7F\u8BBE\u7F6E\u751F\u6548\u3002"
}
# END MODULE: 11 USER SHORTCUT SETTINGS

# ============================================================================
# BEGIN MODULE: 12 CAPTURE TOOLBAR FALLBACK
# Development source: src/OrCADToolbarPalette.tcl
# ============================================================================
# Right-hand floating palette for hosts which silently reject InsertXMLToolbar.
# No grabs, topmost flag, global bindings or shortcut registration. Follows
# the Capture frame via an out-of-process WinEvent helper channel when active.
namespace eval ::QuickPalette {
    variable Window .orcadQuickPalette
    variable Helper [file join $::OrCADWheel::Directory OrCADWheelZoom.exe]
    variable OffsetPreference [::QuickPreferences::Path toolbar.offset]
    foreach {key value} {TipTimer {} Area {} Drag {} Watch 0 Offset {} OffsetLoaded 0 Layout {} WatchPipe {} WatchSerial 0 Rebuilding 0} {
        if {![info exists $key]} {variable $key $value}
    }
    unset key value
}
proc ::QuickPalette::EnsureTk {} {
    # Capture 17.4 may defer Tk until the first dialog. Leave an existing
    # host root alone; only withdraw the root created by this request.
    if {[llength [info commands ::toplevel]]} {return}
    set version [package require Tk]
    if {![llength [info commands ::toplevel]]} {error "Tk $version \u672A\u63D0\u4F9B\u7A97\u53E3\u63A5\u53E3\u3002"}
    wm withdraw .
    ::QuickToolbar::Trace "loaded Tk $version"
}
proc ::QuickPalette::Visible {} {
    variable Window
    return [expr {[llength [info commands ::winfo]] && [winfo exists $Window] &&
        [wm state $Window] eq "normal" && [winfo ismapped $Window]}]
}
proc ::QuickPalette::Bounds {} {
    variable Helper
    if {![catch {exec $Helper --toolbar-area [pid]} rect] &&
        [regexp {^(-?[0-9]+) (-?[0-9]+) (-?[0-9]+) (-?[0-9]+)$} $rect _ l t r b] &&
        $r-$l >= 200 && $b-$t >= 260} {return [list $l $t $r $b]}
    return {}
}
proc ::QuickPalette::LayoutSpec {area {count -1}} {
    set height [expr {[lindex $area 3]-[lindex $area 1]}]
    set size [expr {$height >= 560 ? 24 : 16}]
    if {$count < 0} {set count [llength [::QuickToolbar::Items]]}
    set capacity [expr {($height-34)/($size+8)}]
    if {$capacity < 1} {set capacity 1}
    set columns [expr {($count+$capacity-1)/$capacity}]
    if {$columns < 1} {set columns 1}
    set rows [expr {($count+$columns-1)/$columns}]
    return [list $size $columns $rows $count]
}
proc ::QuickPalette::Geometry {area width height {offset {}}} {
    foreach {l t r b} $area break
    set maxX [expr {$r-$width}]
    if {$maxX < $l} {set maxX $l}
    set maxY [expr {$b-$height}]
    if {$maxY < $t} {set maxY $t}
    if {[llength $offset] == 3} {
        foreach {anchor dx dy} $offset break
        if {$anchor eq "left"} {
            set rawX [expr {$l+$dx}]
        } else {
            set rawX [expr {$r-$width-$dx}]
        }
        set rawY [expr {$t+$dy}]
    } else {
        set rawX [expr {$r-90-$width}]
        set rawY [expr {$t+($b-$t-$height)/2}]
    }
    set x [::NetNavigator::Clamp $rawX $l $maxX]
    set y [::NetNavigator::Clamp $rawY $t $maxY]
    return "+$x+$y"
}
proc ::QuickPalette::RememberOffset {x y width height area} {
    variable Offset
    if {[llength $area] != 4} {return}
    foreach {l t r b} $area break
    if {$x + $width/2.0 <= ($l + $r)/2.0} {
        set Offset [list left [expr {$x-$l}] [expr {$y-$t}]]
    } else {
        set Offset [list right [expr {$r-$width-$x}] [expr {$y-$t}]]
    }
}
proc ::QuickPalette::LoadOffset {} {
    variable Offset; variable OffsetPreference; variable OffsetLoaded
    if {$OffsetLoaded} {return}
    set OffsetLoaded 1
    if {$OffsetPreference eq "" || ![file isfile $OffsetPreference]} {return}
    if {[catch {set data [string trim [::QuickPreferences::Read $OffsetPreference]]}]} {return}
    if {[regexp {^(left|right) (-?(?:0|[1-9][0-9]{0,4})) (-?(?:0|[1-9][0-9]{0,4}))$} $data _ anchor dx dy] &&
        $dx >= -10000 && $dx <= 10000 && $dy >= -10000 && $dy <= 10000} {
        set Offset [list $anchor $dx $dy]
    }
}
proc ::QuickPalette::SaveOffset {} {
    variable Offset; variable OffsetPreference
    if {$OffsetPreference eq "" || [llength $Offset] != 3} {return}
    if {[catch {::QuickPreferences::Write $OffsetPreference $Offset} reason]} {
        ::QuickToolbar::Trace "offset save failed: $reason" {WARN toolbar offset save failed}
    }
}
proc ::QuickPalette::ResetOffset {} {
    variable Offset; variable OffsetPreference; variable OffsetLoaded
    set Offset {}
    set OffsetLoaded 1
    if {$OffsetPreference ne "" && [file exists $OffsetPreference]} {
        catch {file delete -- $OffsetPreference}
    }
}
proc ::QuickPalette::EndDrag {} {
    variable Drag
    if {$Drag eq ""} {return}
    set Drag {}
    SaveOffset
}
proc ::QuickPalette::Photo {id size} {
    return [::QuickToolbarIcons::Photo ::QuickPalette::img_$id $id $size]
}
proc ::QuickPalette::CancelTip {} {
    variable Window; variable TipTimer
    if {$TipTimer ne ""} {after cancel $TipTimer; set TipTimer ""}
    catch {destroy $Window.tip}
}
proc ::QuickPalette::Tip {button hint} {
    variable Window; variable Area; variable TipTimer
    set TipTimer ""
    if {![Visible] || ![winfo exists $button] || ![winfo ismapped $button]} {return}
    foreach {l t r b} $Area break
    set tip $Window.tip
    toplevel $tip -bg #486383
    wm withdraw $tip
    wm overrideredirect $tip 1
    wm transient $tip $Window
    label $tip.label -text $hint -bg #fffde8 -fg #132b45 -padx 7 -pady 4 -justify left \
        -font {{Microsoft YaHei UI} 9} -wraplength 330
    pack $tip.label -padx 1 -pady 1
    update idletasks
    if {![winfo exists $tip] || ![Visible]} {return}
    set x [expr {[winfo rootx $Window]-[winfo reqwidth $tip]-6}]
    if {$x < $l} {set x [expr {[winfo rootx $Window]+[winfo width $Window]+6}]}
    set y [::NetNavigator::Clamp [winfo rooty $button] $t [expr {$b-[winfo reqheight $tip]}]]
    wm geometry $tip "+$x+$y"
    wm deiconify $tip
    raise $tip
}
proc ::QuickPalette::Hover {id} {
    variable Window; variable TipTimer
    CancelTip
    set hint [lindex $::QuickToolbar::Button($id) 1]
    if {![::QuickToolbar::CanRun $id]} {
        append hint "\n\u5F53\u524D\u7A97\u53E3\u6216\u9009\u62E9\u4E0D\u9002\u7528"
    } elseif {[::QuickPick::Supports $id]} {
        append hint "\n[::QuickPick::Hint $id]"
    }
    set TipTimer [after 360 [list ::QuickPalette::Tip $Window.$id $hint]]
}
proc ::QuickPalette::RefreshModes {args} {
    variable Window
    if {![llength [info commands ::winfo]] || ![winfo exists $Window.grip]} {return}
    # A delayed tip might describe the last gesture after Esc or a page change.
    CancelTip
    set active [::QuickPick::Active]
    set repeat [::QuickPick::Continuous]
    # Reuse the drag handle for a readable indicator without adding another
    # window, taking focus, moving buttons, or obscuring the next target.
    set grip $Window.grip
    if {$active ne ""} {
        $grip configure -bg [expr {$repeat ? "#007460" : "#165ca6"}]
        $grip itemconfigure dots -state hidden
        $grip itemconfigure mode -state normal -text [expr {$repeat ? "\u8FDE\u7EED" : "\u5355\u6B21"}]
    } else {
        $grip configure -bg #e2ebf6
        $grip itemconfigure mode -state hidden
        $grip itemconfigure dots -state normal
    }
    foreach id [array names ::QuickToolbar::Button] {
        if {![winfo exists $Window.$id]} {continue}
        set bg #f5f8fc
        set hover #deedff
        if {$id eq $active} {
            set bg [expr {$repeat ? "#a7ebd7" : "#a8d4ff"}]
            set hover $bg
        } elseif {($id eq "replace" || $id eq "accumulate") && [::QuickToolbar::IsChecked $id]} {
            set bg #b8dbff
            set hover $bg
        }
        $Window.$id configure -bg $bg -activebackground $hover
    }
}
proc ::QuickPalette::Press {id} {
    CancelTip
    ::QuickPick::Press $id
}
proc ::QuickPalette::Release {widget x y} {
    if {$::QuickPick::Held &&
        ($x < 0 || $y < 0 || $x >= [winfo width $widget] || $y >= [winfo height $widget])} {
        ::QuickPick::Cancel
    }
}
proc ::QuickPalette::Click {id} {
    CancelTip
    if {![::QuickToolbar::CanRun $id]} {
        Tip $::QuickPalette::Window.$id "\u8BF7\u5148\u6253\u5F00\u9002\u7528\u7684\u539F\u7406\u56FE\u6216\u8BBE\u8BA1\u3002"
        return
    }
    # One command per release, even on double-click. Native and floating
    # buttons must share one timer and one preselection snapshot.
    ::QuickToolbar::Run $id
}
proc ::QuickPalette::StartDrag {x y} {
    variable Window; variable Drag; variable Area; variable WatchPipe
    if {$WatchPipe eq ""} {
        set fresh [Bounds]
        if {$fresh ne ""} {set Area $fresh}
    }
    set Drag [list [expr {$x-[winfo rootx $Window]}] [expr {$y-[winfo rooty $Window]}]]
}
proc ::QuickPalette::Move {x y} {
    variable Window; variable Drag; variable Area
    if {$Drag eq "" || [llength $Area] != 4} {return}
    foreach {l t r b} $Area break
    set width [winfo width $Window]
    set height [winfo height $Window]
    set maxX [expr {$r-$width}]
    if {$maxX < $l} {set maxX $l}
    set maxY [expr {$b-$height}]
    if {$maxY < $t} {set maxY $t}
    set nx [::NetNavigator::Clamp [expr {$x-[lindex $Drag 0]}] $l $maxX]
    set ny [::NetNavigator::Clamp [expr {$y-[lindex $Drag 1]}] $t $maxY]
    wm geometry $Window "+$nx+$ny"
    RememberOffset $nx $ny $width $height $Area
}
proc ::QuickPalette::Destroyed {widget} {
    variable Window; variable Rebuilding
    if {$widget eq $Window && !$Rebuilding} {StopWatch}
}
proc ::QuickPalette::Build {area} {
    variable Window; variable Watch; variable Offset; variable Layout
    LoadOffset
    set w $Window
    set items [::QuickToolbar::Items]
    set count [llength $items]
    foreach {size columns rows _} [LayoutSpec $area $count] break
    set Layout [list $size $columns $rows $count]
    toplevel $w -bg #abbccc -borderwidth 1
    wm withdraw $w
    wm title $w "OrCAD Quick Tools"
    wm overrideredirect $w 1
    wm protocol $w WM_DELETE_WINDOW ::QuickToolbar::Toggle
    set gripWidth [expr {($size+8)*$columns}]
    canvas $w.grip -width $gripWidth -height 18 -highlightthickness 0 -bg #e2ebf6 -cursor fleur
    foreach offset {-7 -3 1 5} {
        set x [expr {$gripWidth/2+$offset}]
        foreach y {6 10} {$w.grip create rectangle $x $y [expr {$x+2}] [expr {$y+2}] -fill #6485a8 -outline {} -tags dots}
    }
    $w.grip create text [expr {$gripWidth/2}] 9 -font {{Microsoft YaHei UI} -11} \
        -fill white -tags mode -state hidden
    grid $w.grip -row 0 -column 0 -columnspan $columns -sticky ew
    bind $w.grip <ButtonPress-1> {::QuickPalette::StartDrag %X %Y}
    bind $w.grip <B1-Motion> {::QuickPalette::Move %X %Y}
    bind $w.grip <ButtonRelease-1> ::QuickPalette::EndDrag
    bind $w <Escape> ::QuickPick::Cancel
    bind $w <Destroy> {::QuickPalette::Destroyed %W}
    set i 0
    foreach item $items {
        set id [lindex $item 0]
        set ::QuickToolbar::Button($id) $item
        set button $w.$id
        button $button -image [Photo $id $size] -borderwidth 0 -highlightthickness 0 \
            -relief flat -takefocus 0 -bg #f5f8fc -activebackground #deedff \
            -width [expr {$size+8}] -height [expr {$size+8}] -cursor hand2 \
            -command [list ::QuickPalette::Click $id]
        grid $button -row [expr {1+$i%$rows}] -column [expr {$i/$rows}] -sticky news
        bind $button <Enter> [list ::QuickPalette::Hover $id]
        bind $button <Leave> ::QuickPalette::CancelTip
        bind $button <ButtonPress-1> [list ::QuickPalette::Press $id]
        bind $button <ButtonRelease-1> {::QuickPalette::Release %W %x %y}
        incr i
    }
    if {!$Watch} {
        trace add variable ::ReferenceCopy::Mode write ::QuickPalette::RefreshModes
        set Watch 1
    }
    RefreshModes
    update idletasks
    wm geometry $w [Geometry $area [winfo reqwidth $w] [winfo reqheight $w] $Offset]
}
# Reuse the invoking window. Reopening it would also reposition it, reset
# the scroll position and risk reviving a dialog the user already closed.
proc ::QuickPalette::SettingsActive {ticket {deferred 0}} {
    variable Window
    if {$ticket eq ""} {return 0}
    foreach {w id serial} $ticket break
    if {$serial != $::QuickToolbar::ToggleSerial || ![winfo exists $w] ||
        [winfo id $w] ne $id || $::QuickKeys::Page ne "options" ||
        [wm state $w] ne "normal" || ![winfo viewable $w]} {return 0}
    set grab [grab current $w]
    if {$grab ne "" && [winfo toplevel $grab] ne $w} {return 0}
    set active [focus -displayof $w]
    # No Tk focus on a later tick can mean a switch back to the drawing
    # or another application. Do not pull the dialog over that window.
    if {$active eq ""} {return [expr {!$deferred}]}
    set top [winfo toplevel $active]
    if {$deferred && $top eq $w && $active ne $w && $active ne "$w.view.options.toolbar.switch"} {return 0}
    return [expr {$top eq $w || $top eq $Window}]
}
proc ::QuickPalette::RestoreSettings {ticket {deferred 1}} {
    if {![SettingsActive $ticket $deferred]} {return}
    set w [lindex $ticket 0]
    raise $w
    set button $w.view.options.toolbar.switch
    if {[winfo exists $button] && [winfo viewable $button]} {focus $button}
}
proc ::QuickPalette::KeepSettings {ticket} {
    # Cover both palette mapping and Capture's deferred menu refresh.
    RestoreSettings $ticket 0
    after idle [list ::QuickPalette::RestoreSettings $ticket]
}
proc ::QuickPalette::OwnerDone {channel {ticket {}}} {
    if {[catch {read $channel}] || [eof $channel]} {
        fileevent $channel readable {}
        fconfigure $channel -blocking 1
        if {[catch {close $channel} reason]} {
            ::QuickToolbar::Trace "owner failed: $reason" {WARN toolbar owner failed}
        } else {
            ::QuickToolbar::Trace "owner verified by helper"
        }
        if {$ticket ne ""} {after idle [list ::QuickPalette::RestoreSettings $ticket]}
    }
}
proc ::QuickPalette::Attach {{ticket {}}} {
    variable Window; variable Helper
    if {![::NetNavigator::AdoptionEnabled]} {return}
    set id [winfo id $Window]
    if {![catch {
        set frame [::GetParent $id]
        if {$frame == 0} {error "no frame"}
        ::SetAppWindowAsParent $frame
        set parent [::GetParent $frame]
    }] && $parent ne "" && $parent != 0} {
        ::QuickToolbar::Trace "owner set by Capture"
        return
    }
    # Run asynchronously so Windows can process owner messages on the GUI thread.
    if {[catch {
        set channel [open [linsert [list $Helper --own-toolbar [pid] [expr {wide($id)}]] 0 |] r]
        fconfigure $channel -blocking 0
        fileevent $channel readable [list ::QuickPalette::OwnerDone $channel $ticket]
    } reason]} {::QuickToolbar::Trace "owner unavailable: $reason"}
}
proc ::QuickPalette::CanWatch {} {
    variable Helper
    return [expr {[::NetNavigator::AdoptionEnabled] &&
        ![info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)] &&
        [llength [info commands ::IsSchematicViewActive]] &&
        [file isfile $Helper]}]
}
proc ::QuickPalette::StopWatch {} {
    variable WatchPipe; variable WatchSerial
    incr WatchSerial
    if {$WatchPipe eq ""} {return}
    set p $WatchPipe
    set WatchPipe ""
    catch {fileevent $p readable {}}
    catch {puts $p stop; flush $p}
    catch {close $p}
}
proc ::QuickPalette::RelayDesired {} {
    return [expr {[CanWatch] && $::QuickToolbar::State ne "loaded" && $::QuickToolbar::Enabled}]
}
proc ::QuickPalette::StartWatch {} {
    variable Helper; variable WatchPipe; variable WatchSerial
    if {$WatchPipe ne "" || ![CanWatch]} {return 0}
    if {[llength [info commands ::QuickFindKey::ToolbarActive]] && [::QuickFindKey::ToolbarActive]} {return 1}
    set generation [incr WatchSerial]
    if {[catch {
        set p [open [list | $Helper --watch-toolbar [pid]] r+]
        fconfigure $p -blocking 0 -translation auto -encoding ascii -buffering line
        fileevent $p readable [list ::QuickPalette::WatchRead $p $generation]
        set WatchPipe $p
    } reason]} {
        StopWatch
        ::QuickToolbar::Trace "toolbar watch unavailable: $reason" {WARN toolbar watch unavailable}
        return 0
    }
    return 1
}
proc ::QuickPalette::WatchRead {p generation} {
    variable WatchPipe; variable WatchSerial
    if {$p ne $WatchPipe || $generation != $WatchSerial} {return}
    set latest {}
    set closed 0
    while {1} {
        if {[catch {gets $p line} n]} {
            set closed 1
            break
        }
        if {$n < 0} {
            if {[eof $p]} {set closed 1}
            break
        }
        if {$line eq "toolbar-watch-ready"} {
            ::QuickToolbar::Trace "toolbar watch ready"
        } elseif {[regexp {^area (-?[0-9]+) (-?[0-9]+) (-?[0-9]+) (-?[0-9]+)$} $line _ l t r b]} {
            set latest [list $l $t $r $b]
        }
    }
    if {[llength $latest]} {Relocate $latest}
    if {$closed} {
        StopWatch
        ::QuickToolbar::Trace "toolbar watch closed"
    }
}
proc ::QuickPalette::Relocate {area} {
    variable Window; variable Area; variable Drag; variable Layout; variable Offset; variable Rebuilding
    if {![Visible] || [llength $area] != 4} {return}
    foreach {l t r b} $area break
    if {$r-$l < 200 || $b-$t < 260 || $area eq $Area} {return}
    set Area $area
    if {$Drag ne ""} {return}
    CancelTip
    if {[LayoutSpec $area] eq $Layout} {
        set width [winfo width $Window]
        set height [winfo height $Window]
        if {$width <= 1} {set width [winfo reqwidth $Window]}
        if {$height <= 1} {set height [winfo reqheight $Window]}
        wm geometry $Window [Geometry $area $width $height $Offset]
        return
    }
    set Rebuilding 1
    set failed [catch {
        destroy $Window
        Build $area
        wm deiconify $Window
        update idletasks
        if {[Visible]} {Attach}
    } reason]
    set Rebuilding 0
    if {$failed} {
        ::QuickToolbar::Trace "relocate failed: $reason" {WARN toolbar relocate failed}
    }
}
proc ::QuickPalette::Hide {} {
    variable Window; variable Drag
    set Drag {}
    StopWatch
    ::QuickPick::Cancel
    CancelTip
    if {[llength [info commands ::winfo]] && [winfo exists $Window]} {wm withdraw $Window}
}
proc ::QuickPalette::Show {area {ticket {}}} {
    variable Window; variable Area; variable Layout; variable Offset; variable Rebuilding
    if {![llength [info commands ::toplevel]]} {error "\u5F53\u524D\u7A0B\u5E8F\u6CA1\u6709\u52A0\u8F7D Tk\u3002"}
    LoadOffset
    set spec [LayoutSpec $area]
    if {![winfo exists $Window] || $Area eq "" || $Layout ne $spec} {
        set Area {}
        set Rebuilding 1
        set failed [catch {
            if {[winfo exists $Window]} {destroy $Window}
            Build $area
        } reason]
        set Rebuilding 0
        if {$failed} {error $reason}
        set Area $area
    } elseif {$area ne $Area} {
        set width [winfo width $Window]
        set height [winfo height $Window]
        if {$width <= 1} {set width [winfo reqwidth $Window]}
        if {$height <= 1} {set height [winfo reqheight $Window]}
        wm geometry $Window [Geometry $area $width $height $Offset]
        set Area $area
    }
    # Check before mapping: a delayed retry must not mistake the focus
    # change caused by deiconify itself for the user's original intent.
    set preserve [SettingsActive $ticket 1]
    wm deiconify $Window
    if {$ticket eq ""} {raise $Window}
    update idletasks
    if {![Visible]} {error "\u672A\u80FD\u663E\u793A\u53F3\u4FA7\u6D6E\u52A8\u680F\u3002"}
    if {!$preserve} {set ticket {}}
    Attach $ticket
    if {$preserve} {RestoreSettings $ticket 0}
    StartWatch
}
# END MODULE: 12 CAPTURE TOOLBAR FALLBACK

# ============================================================================
# BEGIN MODULE: 13 HELP AND SETTINGS
# Development source: src/OrCADHelpCenter.tcl
# ============================================================================
# One modeless window for the shortcut reference, preferences and project links.
# Use classic Tk only (8.4 in Capture 16.6). Do not change global Tk bindings.
namespace eval ::QuickKeys {
    variable Font {{Microsoft YaHei UI} 10}
    variable Small {{Microsoft YaHei UI} 9}
    variable Bold {{Microsoft YaHei UI} 10 bold}
    variable KeyFont {{Segoe UI} 10 bold}
    variable Categories
    variable SearchTerms
    variable Names; variable Usage; variable EditMode
    variable Page
    variable Original
    variable Query
    variable Group
    variable Current
    variable Metrics
}

proc ::QuickKeys::Changed {} {
    variable Draft; variable Original
    return [expr {$Draft ne $Original}]
}
proc ::QuickKeys::Close {} {
    variable Window
    if {[Changed]} {
        set choice [tk_messageBox -parent $Window -type yesnocancel -icon question -default cancel \
            -title "\u5FEB\u6377\u952E\u5C1A\u672A\u4FDD\u5B58" -message "\u662F\u5426\u4FDD\u5B58\u4FEE\u6539\u540E\u7684\u5FEB\u6377\u952E\uFF1F\n\u9009\u62E9\u201C\u5426\u201D\u4F1A\u653E\u5F03\u672C\u6B21\u6539\u952E\uFF0C\u529F\u80FD\u5F00\u5173\u4FDD\u6301\u4E0D\u53D8\u3002"]
        if {$choice eq "yes"} {Commit; return}
        if {$choice ne "no"} {return}
    }
    destroy $Window
}
proc ::QuickKeys::Lookup {} {
    variable Base; variable Categories; variable SearchTerms; variable Names; variable Usage
    set groups [list "\u5168\u90E8\u5206\u7C7B"]
    foreach item [::OrCADQuickTools::Catalog] {
        foreach {id group label cmd} $item break
        if {$group eq ""} {
            set group [expr {$id eq "help" ? "\u5DE5\u5177\u5E2E\u52A9" : "\u7F51\u7EDC\u5BFC\u822A"}]
        }
        set tags($cmd) [list $group $label $id]
    }
    set i 0
    foreach row $Base {
        foreach {group label id} $tags([lindex $row 4]) break
        set Names($i) $label
        set Usage($i) [Guide $id [lindex $row 2]]
        set Categories($i) $group
        set SearchTerms($i) "$label $group $Usage($i) [lindex $row 2] [lindex $row 0]"
        if {[::QuickPick::Supports $id]} {append SearchTerms($i) " \u5DE5\u5177\u680F \u53CC\u51FB \u8FDE\u7EED\u64CD\u4F5C"}
        if {[lsearch -exact $groups $group] < 0} {lappend groups $group}
        incr i
    }
    return $groups
}
proc ::QuickKeys::Filter {args} {
    variable Window; variable Query; variable Group; variable Categories
    variable SearchTerms; variable Current; variable Draft; variable Editing
    set b $Window.view.rows
    variable EditMode
    if {$EditMode} {
        set fields {desc d k clear reset}
        $b.h1 configure -text "\u5F53\u524D\u751F\u6548" -anchor center
        $b.h2 configure -text "\u4E0B\u6B21\u542F\u52A8"
        grid $b.h3
        $Window.filters.edit configure -text "\u8FD4\u56DE\u901F\u67E5"
    } else {
        set fields {desc guide k}
        $b.h1 configure -text "\u4F7F\u7528\u8BF4\u660E" -anchor w
        $b.h2 configure -text "\u5FEB\u6377\u952E"
        grid remove $b.h3
        $Window.filters.edit configure -text "\u81EA\u5B9A\u4E49\u5FEB\u6377\u952E"
    }
    set needle [string tolower [string map {" " ""} [string trim $Query]]]
    set count 0
    for {set i 0} {$i < [llength $Draft]} {incr i} {
        set hay "$SearchTerms($i) [Label [lindex $Current $i 1]] [Label [lindex $Draft $i 1]]"
        set match [expr {($Group eq "\u5168\u90E8\u5206\u7C7B" || $Group eq $Categories($i)) &&
            ($needle eq "" || [string first $needle [string tolower [string map {" " ""} $hay]]] >= 0)}]
        foreach field {desc guide d k clear reset} {
            set show [expr {[lsearch -exact $fields $field] >= 0}]
            if {$match && $show} {grid $b.$field$i} else {grid remove $b.$field$i}
        }
        if {$match} {incr count}
    }
    if {$count} {
        grid remove $b.empty
    } else {
        grid $b.empty -row 1 -column 0 -columnspan 5 -sticky ew -pady 12
    }
    if {$needle eq "" && $Group eq "\u5168\u90E8\u5206\u7C7B"} {grid $b.order} else {grid remove $b.order}
    $Window.filters.count configure -text "$count / [llength $Draft]"
    $Window.view yview moveto 0
    if {$Editing >= 0} {Cancel}
}
proc ::QuickKeys::ClearFilter {} {
    variable Query; variable Group
    set Group "\u5168\u90E8\u5206\u7C7B"
    set Query ""
    Filter
}
proc ::QuickKeys::Synchronize {args} {
    variable Window
    foreach id {toolbar continuous wheel preview debug} {
        if {$id eq "continuous"} {
            set on $::QuickPick::DoubleEnabled
        } elseif {$id eq "debug"} {
            set on [::QuickLog::Debug]
        } else {
            set on [::OrCADQuickTools::Checked $id]
        }
        if {$on} {
            $Window.view.options.$id.switch configure -text "\u5DF2\u5F00\u542F" -bg #ddf4ea -fg #066649
        } else {
            $Window.view.options.$id.switch configure -text "\u5DF2\u5173\u95ED" -bg #ebeff4 -fg #475b73
        }
    }
}
proc ::QuickKeys::LogAction {cmd} {
    variable Window
    if {[catch {$cmd} result]} {
        set result "\u65E5\u5FD7\u64CD\u4F5C\u5931\u8D25\u3002$result"
    } elseif {$cmd eq "::QuickLog::Toggle"} {
        if {[::QuickLog::Debug]} {
            set result "\u5DF2\u5F00\u542F\u8C03\u8BD5\u65E5\u5FD7\u3002\u6392\u67E5\u7ED3\u675F\u540E\u8BF7\u5173\u95ED\uFF0C\u5206\u4EAB\u524D\u8BF7\u68C0\u67E5\u7F51\u7EDC\u540D\u7B49\u4FE1\u606F\u3002"
        } else {
            set result "\u5DF2\u5173\u95ED\u8C03\u8BD5\u65E5\u5FD7\u3002\u4EC5\u8BB0\u5F55\u8B66\u544A\u548C\u9519\u8BEF\u3002"
        }
    }
    Synchronize
    $Window.note.info configure -text $result
}
proc ::QuickKeys::ToggleOption {cmd} {
    if {$cmd eq "::QuickToolbar::Toggle"} {
        set ticket [::QuickToolbar::ToggleSettings $::QuickKeys::Window]
    } else {
        ::QuickToolsHelp::Invoke $cmd
    }
    Synchronize
    ::QuickMenu::Refresh
    if {[info exists ticket]} {::QuickPalette::KeepSettings $ticket}
}
proc ::QuickKeys::Watch {op} {
    trace $op ::QuickKeys::Query w ::QuickKeys::Filter
    foreach key {::QuickToolbar::Enabled ::QuickPick::DoubleEnabled ::OrCADWheel::Enabled ::PartPreview::Enabled} {
        trace $op $key w ::QuickKeys::Synchronize
    }
}

# A single canvas keeps the window size stable across tabs and text filters.
proc ::QuickKeys::Tab {page} {
    variable Window; variable Page; variable Editing; variable EditMode
    set w $Window
    if {$Editing >= 0} {Cancel}
    set Page $page
    foreach tab {keys options about} {
        if {$page eq $tab} {
            $w.tabs.$tab configure -bg #155ca2 -fg white
        } else {
            $w.tabs.$tab configure -bg #eaf0f7 -fg #254661
        }
    }
    set body $page
    if {$page eq "keys"} {set body rows}
    $w.view itemconfigure panel -window $w.view.$body
    $w.view yview moveto 0
    $w.view xview moveto 0
    foreach part {filters note} {
        foreach child [winfo children $w.$part] {
            if {$child eq "$w.$part.info"} {continue}
            if {$page eq "keys"} {grid $child} else {grid remove $child}
        }
        if {$page eq "keys"} {
            grid remove $w.$part.info
        } else {
            grid $w.$part.info -column 0 -row 0 -columnspan 6 -sticky we
        }
    }
    if {$page eq "options"} {
        Synchronize
        $w.filters.info configure -text "\u663E\u793A\u4E0E\u4EA4\u4E92"
        $w.note.info configure -text "\u5F00\u5173\u7ACB\u5373\u751F\u6548\u3002\u5207\u6362\u529F\u80FD\u4E0D\u4F1A\u4FEE\u6539\u5FEB\u6377\u952E\u3002"
    } elseif {$page eq "about"} {
        $w.filters.info configure -text "OrCAD Capture Quick Tools"
        ::QuickUpdate::Dismiss
        $w.note.info configure -text "\u81EA\u52A8\u68C0\u67E5\u53EA\u67E5\u8BE2\u516C\u5F00\u7248\u672C\u3002\u9009\u62E9\u201C\u4EC5\u4E0B\u8F7D\u201D\u4F1A\u4FDD\u5B58 ZIP \u6587\u4EF6\uFF0C\u4F9B\u624B\u52A8\u5B89\u88C5\u3002"
    }
    foreach id {imp exp reset} {
        if {$page eq "keys" && $EditMode} {grid $w.bar.$id} else {grid remove $w.bar.$id}
    }
    if {($page eq "keys" && $EditMode) || [Changed]} {grid $w.bar.save} else {grid remove $w.bar.save}
    focus $w
}
proc ::QuickKeys::EntryFocus {} {
    variable Window; variable Editing; variable Page
    if {$Editing >= 0} {return}
    if {$Page ne "keys"} {Tab keys}
    focus $Window.filters.query
    $Window.filters.query selection range 0 end
}
proc ::QuickKeys::Header {w pad gap} {
    variable Font; variable Bold; variable Small; variable Group
    frame $w.tabs -bg #eaf0f7 -padx $pad -pady $pad
    foreach {id name} {keys "\u5FEB\u6377\u64CD\u4F5C" options "\u529F\u80FD\u8BBE\u7F6E" about "\u5173\u4E8E\u4E0E\u66F4\u65B0"} {
        button $w.tabs.$id -text $name -font $Bold -bg #eaf0f7 -fg #254661 \
            -activebackground #d2e3f7 -activeforeground #114779 -bd 0 -highlightthickness 0 \
            -relief flat -padx $pad -pady [expr {2*$gap}] -cursor hand2 -command [list ::QuickKeys::Tab $id]
        pack $w.tabs.$id -side left -padx $gap
    }
    label $w.tabs.version -text "v$::QuickToolsHelp::ToolsVersion" -font $Font -bg #eaf0f7 -fg #4a647d
    pack $w.tabs.version -side right -padx $pad
    pack $w.tabs -side top -fill x
    set f $w.filters
    frame $f -bg white -padx $pad -pady $pad
    label $f.label -text "\u641C\u7D22" -font $Font -bg white -fg #364c64
    entry $f.query -font $Font -textvariable ::QuickKeys::Query -fg #102d45 -bg #f6f9fc \
        -relief flat -highlightthickness 1 -highlightbackground #b3c7da -highlightcolor #1970bf -width 12
    button $f.clear -text "\u6E05\u7A7A" -font $Small -bg white -fg #155ea4 -relief flat -bd 0 -cursor hand2 \
        -command ::QuickKeys::ClearFilter
    menubutton $f.group -textvariable ::QuickKeys::Group -font $Font -bg #eef4fc -fg #174e85 -bd 0 \
        -relief flat -indicatoron 1 -direction below -menu $f.group.list -padx $pad -cursor hand2
    menu $f.group.list -tearoff 0
    foreach category [Lookup] {
        $f.group.list add radiobutton -label $category -value $category -font $Font \
            -variable ::QuickKeys::Group -command ::QuickKeys::Filter
    }
    label $f.count -width 8 -font $Small -fg #52677c -bg white
    label $f.info -font $Bold -anchor w -bg white -fg #174e85
    button $f.edit -text "\u81EA\u5B9A\u4E49\u5FEB\u6377\u952E" -width 12 -font $Small -bg #155ca2 -fg white \
        -activebackground #104e8d -activeforeground white -bd 0 -relief flat -cursor hand2 \
        -command {::QuickKeys::Customize [expr {!$::QuickKeys::EditMode}]}
    grid $f.label $f.query $f.clear $f.group $f.count $f.edit -sticky news -padx $gap
    grid columnconfigure $f 1 -weight 1
    pack $f -side top -fill x
}
proc ::QuickKeys::Footer {w pad gap} {
    variable Font; variable Small
    frame $w.bar -bg #f1f4f8 -padx $pad -pady $pad
    foreach {id column label command} {
        imp 0 "\u5BFC\u5165" {::QuickKeys::Choose import}
        exp 1 "\u5BFC\u51FA" {::QuickKeys::Choose export}
        reset 2 "\u6062\u590D\u9ED8\u8BA4" ::QuickKeys::Defaults
        save 4 "\u4FDD\u5B58\u5FEB\u6377\u952E" ::QuickKeys::Commit
        cancel 5 "\u5173\u95ED" ::QuickKeys::Close
    } {
        button $w.bar.$id -text $label -command $command -font $Font -padx $pad -pady [expr {2*$gap}] \
            -bg white -fg #254361 -bd 0 -relief flat -highlightthickness 0 -cursor hand2
        grid $w.bar.$id -row 0 -column $column -padx $gap
    }
    grid columnconfigure $w.bar 3 -weight 1
    $w.bar.save configure -bg #135da4 -fg white -activebackground #174675 -activeforeground white
    pack $w.bar -side bottom -fill x
    frame $w.note -bg white -padx $pad
    foreach id {text info} {
        label $w.note.$id -font $Small -anchor w -justify left -height 2 -fg #325573 -bg white -width 1
    }
    grid $w.note.text -sticky ew
    grid columnconfigure $w.note 0 -weight 1
    pack $w.note -side bottom -fill x
}

# Keep short names independent of key assignments. The same rows can display
# usage guidance or the assignment controls without re-creating input widgets.
proc ::QuickKeys::Guide {id fallback} {
    switch -- $id {
        help       {return "\u67E5\u627E\u5FEB\u6377\u952E\u3001\u8C03\u6574\u8BBE\u7F6E\u6216\u68C0\u67E5\u66F4\u65B0"}
        ncadd      {return "\u7ED9\u6240\u9009\u5668\u4EF6\u7684 Value \u6DFB\u52A0\u524D\u7F00\u300CNC,\u300D"}
        ncremove   {return "\u79FB\u9664\u6240\u9009\u5668\u4EF6 Value \u5F00\u5934\u7684\u300CNC,\u300D"}
        offpage    {return "\u9009\u4E2D\u7B26\u53F7\u672C\u4F53\uFF0C\u5207\u6362\u8F93\u5165\u8F93\u51FA\u56FE\u5F62\u5E76\u4FDD\u7559\u540D\u79F0"}
        pins       {return "\u9009\u4E2D\u5668\u4EF6\uFF0C\u5BFC\u51FA\u5F15\u811A\u4E0E\u7F51\u7EDC\u5230 Excel"}
        allpins    {return "\u5BFC\u51FA\u5F53\u524D\u8BBE\u8BA1\u6240\u6709\u9875\u7684\u5F15\u811A\u4E0E\u7F51\u7EDC\u5230 Excel"}
        title      {return "\u7EDF\u4E00\u9879\u76EE\u540D\uFF0C\u6309\u5404\u9875\u9875\u540D\u66F4\u65B0\u6807\u9898"}
        page       {return "\u6309\u4F4D\u7F6E\u91CD\u7F16\u672C\u9875\uFF0C\u8DF3\u8FC7\u5176\u4ED6\u9875\u5DF2\u5360\u7528\u7684\u4F4D\u53F7"}
        allpages   {return "\u6309\u73B0\u6709\u9875\u7801\u5206\u914D\u53F7\u6BB5\uFF0C\u4E0D\u4FEE\u6539\u9875\u7801"}
        numbers    {return "\u6309\u9875\u540D\u6392\u5E8F\uFF0C\u66F4\u65B0\u9875\u7801\u548C\u603B\u9875\u6570"}
        accumulate {return "\u8DE8\u9875\u6846\u9009\u5E76\u5408\u5E76\u590D\u5236\u4F4D\u53F7\uFF0C\u518D\u6B21\u70B9\u51FB\u9000\u51FA"}
        fix        {return "\u9009\u4E2D\u65B0\u589E\u5668\u4EF6\uFF0C\u5C06\u4F4D\u53F7\u8C03\u6574\u5230\u672C\u9875\u53F7\u6BB5"}
        replace    {return "\u53EA\u590D\u5236\u672C\u6B21\u6846\u9009\u7684\u4F4D\u53F7\uFF0C\u518D\u6B21\u70B9\u51FB\u9000\u51FA"}
        locate     {return "\u8F93\u5165\u4F4D\u53F7\u6309 Enter \u67E5\u627E\uFF0CShift+Enter \u6362\u884C"}
        similar    {return "\u9009\u4E00\u4E2A\u5668\u4EF6\uFF0C\u6309\u53C2\u6570\u7EC4\u5408\u67E5\u627E\u540C\u7C7B\u5668\u4EF6"}
        refmap     {return "\u67E5\u770B\u672C\u6B21\u4F1A\u8BDD\u6700\u8FD1\u4E00\u6B21\u6210\u529F\u91CD\u6392\u7684\u660E\u7EC6\u548C\u6620\u5C04"}
        bom        {return "\u5BFC\u5165\u6216\u7C98\u8D34 BOM\uFF0C\u6838\u5BF9\u53C2\u6570\u3001\u67E5\u627E\u5DEE\u5F02\u5E76\u5B9A\u4F4D"}
        inspect    {return "\u67E5\u5355\u5F15\u811A\u7F51\u7EDC\u3001\u8DE8\u9875\u7B26\u548C\u8FD1\u4F3C\u7F51\u540D\uFF0C\u53EF\u5B9A\u4F4D\u5BFC\u51FA"}
        navigate   {return "\u9009\u5BFC\u7EBF\u3001\u8DE8\u9875\u7B26\u6216\u5F15\u811A\uFF0C\u641C\u7D22\u5E76\u8DF3\u8F6C\u8FDE\u63A5\u70B9"}
        signals    {return "\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\uFF0C\u9F20\u6807\u505C\u5728\u7EBF\u4E0A\u518D\u6309\u5FEB\u6377\u952E"}
        default    {return $fallback}
    }
}
proc ::QuickKeys::GuideNote {} {
    Note "\u6309 Ctrl+F \u641C\u7D22\uFF0C\u70B9\u51FB\u53F3\u4FA7\u5FEB\u6377\u952E\u53EF\u4FEE\u6539\u3002\n\u641C\u7D22\u201C\u5DE5\u5177\u680F\u201D\u53EF\u67E5\u770B\u652F\u6301\u5148\u70B9\u5DE5\u5177\u518D\u9009\u76EE\u6807\u7684\u64CD\u4F5C\u3002\u7528\u6CD5\u89C1\u201C\u529F\u80FD\u8BBE\u7F6E\u201D\u3002"
}
proc ::QuickKeys::Customize {edit} {
    variable Window; variable EditMode; variable Editing; variable Current; variable Draft
    if {$Editing >= 0} {Cancel}
    set offset [lindex [$Window.view yview] 0]
    set EditMode $edit
    Filter
    Paint
    Tab keys
    $Window.view yview moveto $offset
    if {$edit} {
        Note "\u70B9\u51FB\u84DD\u8272\u6309\u952E\u6846\u5F55\u5165\u65B0\u7EC4\u5408\u952E\u3002\u6A59\u8272\u8868\u793A\u4E0E\u5F53\u524D\u4E0D\u540C\uFF0C\u4FDD\u5B58\u5E76\u91CD\u542F Capture \u540E\u751F\u6548\u3002"
    } elseif {[Changed]} {
        Note "\u901F\u67E5\u663E\u793A\u5F53\u524D\u751F\u6548\u7684\u5FEB\u6377\u952E\u3002\u6539\u52A8\u8FD8\u672A\u4FDD\u5B58\uFF0C\u53EF\u8FD4\u56DE\u81EA\u5B9A\u4E49\u5FEB\u6377\u952E\u7EE7\u7EED\u4FEE\u6539\u3002"
    } elseif {$Current ne $Draft} {
        Note "\u6B64\u5904\u663E\u793A\u5F53\u524D\u751F\u6548\u7684\u5FEB\u6377\u952E\u3002\u5DF2\u4FDD\u5B58\u7684\u6539\u52A8\u5C06\u5728\u91CD\u542F Capture \u540E\u751F\u6548\u3002"
    } else {
        GuideNote
    }
}
proc ::QuickKeys::Rows {b pad gap} {
    variable Base; variable Current; variable Font; variable Small; variable KeyFont
    variable Names; variable Usage
    set col 0
    foreach name {"\u529F\u80FD" "\u4F7F\u7528\u8BF4\u660E" "\u5FEB\u6377\u952E" "\u64CD\u4F5C"} {
        label $b.h$col -text $name -font $Small -fg #415c77 -bg #eaf1f8 -pady [expr {2*$gap}] -padx $pad
        grid $b.h$col -row 0 -column $col -sticky news
        incr col
    }
    $b.h0 configure -anchor w
    grid $b.h3 -columnspan 2
    set i 0
    foreach row $Base {
        set bg [expr {$i%2 ? "#f4f8fc" : "#ffffff"}]
        label $b.desc$i -text $Names($i) -font $Font -bg $bg -fg #142f4c -anchor w -padx $pad
        label $b.guide$i -text $Usage($i) -font $Small -bg $bg -fg #425971 -padx $pad -anchor w
        label $b.d$i -text [Label [lindex $Current $i 1]] -font $KeyFont -bg $bg -fg #445d75 -padx $pad
        button $b.k$i -font $KeyFont -relief flat -width 16 -bd 0 -cursor hand2 -pady $gap \
            -highlightthickness 1 -highlightbackground $bg -highlightcolor #135da4 \
            -command [list ::QuickKeys::Start $i]
        bind $b.k$i <KeyPress> "[list ::QuickKeys::Press $i %K %s %k]; break"
        bind $b.k$i <Tab> {if {$::QuickKeys::Editing >= 0} {::QuickKeys::Cancel}; focus [tk_focusNext %W]; break}
        foreach {id label value} [list clear "\u53D6\u6D88\u7ED1\u5B9A" "" reset "\u6062\u590D" [lindex $row 1]] {
            button $b.$id$i -text $label -font $Small -relief flat -cursor hand2 -bd 0 \
                -bg $bg -fg #155ea4 -activebackground #e6effa -disabledforeground #97a5b0 \
                -padx $pad -pady $gap -command [list ::QuickKeys::Change $i $value]
        }
        grid $b.desc$i $b.d$i $b.k$i $b.clear$i $b.reset$i -row [expr {$i+1}] -sticky news
        grid $b.guide$i -row [expr {$i+1}] -column 1 -sticky news
        set active([lindex $row 4]) [lindex $Current $i 1]
        incr i
    }
    set order "\u540C\u65F6\u66F4\u65B0\u65F6\uFF0C\u5148\u91CD\u7F6E\u9875\u7801\uFF0C\u518D\u91CD\u6392\u5168\u90E8\u9875\u4F4D\u53F7"
    if {$active(::PageAutoAnnotate::RunPageNumbers) ne "" && $active(::PageAutoAnnotate::RunAll) ne ""} {
        append order "     $active(::PageAutoAnnotate::RunPageNumbers)  \u2192  $active(::PageAutoAnnotate::RunAll)"
    }
    label $b.order -text $order -font $Small -fg #215381 -bg #eaf4ff -padx $pad -pady [expr {2*$gap}] -anchor w
    grid $b.order -row [expr {$i+2}] -column 0 -columnspan 5 -sticky ew -pady $gap
    label $b.empty -text "\u6CA1\u6709\u5339\u914D\u7684\u64CD\u4F5C\uFF0C\u8BF7\u8C03\u6574\u5173\u952E\u8BCD\u6216\u5206\u7C7B\u3002" -fg #48627e -bg white -font $Font
    Paint
    # Measure both middle-column alternatives; keep the overall width stable.
    update idletasks
    foreach c {0 2} {
        grid columnconfigure $b $c -minsize [lindex [grid bbox $b $c 0] 2]
    }
    grid columnconfigure $b 1 -weight 1
}
proc ::QuickKeys::Options {p pad gap} {
    variable Font; variable Bold; variable Small
    set details(toolbar) "\u63A7\u5236\u6574\u680F\u663E\u9690\u3002\u70B9\u51FB\u4E0A\u65B9\u201C\u5DE5\u5177\u680F\u5E03\u5C40\u201D\u53EF\u9009\u62E9\u6309\u94AE\u548C\u8C03\u6574\u987A\u5E8F\u3002"
    set details(continuous) "\u53CC\u51FB\u5DE5\u5177\u56FE\u6807\u540E\u53EF\u4F9D\u6B21\u9009\u62E9\u76EE\u6807\u3002\u518D\u70B9\u8BE5\u56FE\u6807\u6216\u6309 Esc \u9000\u51FA\u3002"
    set details(wheel) "\u6EDA\u8F6E\u76F4\u63A5\u7F29\u653E\u7ED8\u56FE\u533A\uFF0C\u6309\u4F4F\u9F20\u6807\u53F3\u952E\u62D6\u52A8\u753B\u5E03\u3002"
    set details(preview) "\u5355\u51FB\u5668\u4EF6\u540E\uFF0C\u5728\u65E5\u5FD7\u7A97\u53E3\u67E5\u770B\u5668\u4EF6\u53C2\u6570\u3002"
    # Keep layout accessible without scrolling on short or scaled displays.
    frame $p.workspace -bg white
    pack [::QuickTable::Button $p.workspace.layout "\u5DE5\u5177\u680F\u5E03\u5C40" {::QuickWorkspace::Action layout} 1] -side left -padx $gap
    foreach {id text} {diagnostic "\u590D\u5236\u8BCA\u65AD" import "\u5BFC\u5165\u914D\u7F6E" export "\u5BFC\u51FA\u914D\u7F6E"} {
        pack [::QuickTable::Button $p.workspace.$id $text [list ::QuickWorkspace::Action $id]] -side right -padx $gap
    }
    pack $p.workspace -fill x -padx $pad -pady $pad
    # Double-click and diagnostic preferences are settings-only controls.
    set cards {}
    foreach item [::OrCADQuickTools::Catalog] {
        set id [lindex $item 0]
        if {[info exists details($id)]} {lappend cards $item}
        if {$id eq "toolbar"} {
            lappend cards [list continuous {} "\u53CC\u51FB\u5DE5\u5177\u680F\u56FE\u6807\u8FDE\u7EED\u64CD\u4F5C" ::QuickPick::ToggleDouble]
        }
    }
    set details(debug) "\u5F00\u542F\u540E\u53EF\u80FD\u8BB0\u5F55\u7F51\u7EDC\u540D\u3002\u4FDD\u7559 7 \u5929\uFF0C\u6700\u591A 5 MB\u3002"
    lappend cards [list debug {} "\u8C03\u8BD5\u65E5\u5FD7\uFF08\u8DE8\u7248\u672C\u5171\u4EAB\uFF09" ::QuickLog::Toggle]
    foreach item $cards {
        foreach {id group label cmd} $item break
        set card $p.$id
        frame $card -bg #f4f7fb -padx $pad -pady $pad
        label $card.title -text $label -font $Bold -anchor w -fg #153653 -bg #f4f7fb
        label $card.detail -text $details($id) -font $Small -anchor w -justify left -fg #455f77 -bg #f4f7fb
        button $card.switch -command [list ::QuickKeys::ToggleOption $cmd] -font $Font -width 9 \
            -cursor hand2 -bd 0 -relief flat -pady [expr {3*$gap}] -activebackground #dbeaff
        grid $card.title -row 0 -column 0 -sticky ew
        grid $card.detail -row 1 -column 0 -sticky ew -pady $gap
        if {$id eq "debug"} {
            $card.switch configure -command [list ::QuickKeys::LogAction $cmd]
            grid [::QuickTable::Button $card.clear "\u6E05\u7406\u672C\u5DE5\u5177\u65E5\u5FD7" {::QuickKeys::LogAction ::QuickLog::Clear}] \
                -row 0 -column 1 -rowspan 2 -padx $gap
        } elseif {$id eq "preview"} {
            grid [::QuickTable::Button $card.config "\u914D\u7F6E\u5C5E\u6027" ::PartPreview::OpenConfig] \
                -row 0 -column 1 -rowspan 2 -padx $gap
        }
        grid $card.switch -row 0 -column 2 -rowspan 2 -padx $pad
        grid columnconfigure $card 0 -weight 1
        pack $card -fill x -pady $gap -padx $pad
    }
    label $p.pickTitle -text "\u5DE5\u5177\u680F\u7528\u6CD5" -font $Bold -fg #174e85 -bg white -anchor w
    pack $p.pickTitle -fill x -padx $pad -pady $pad
    label $p.pickGuide -font $Small -fg #325573 -bg white -justify left -anchor w \
        -text "\u5355\u51FB\u56FE\u6807\uFF0C\u518D\u70B9\u9009\u6216\u6846\u9009\u76EE\u6807\u3002\u4E5F\u53EF\u4EE5\u5148\u9009\u76EE\u6807\u518D\u70B9\u56FE\u6807\u3002\n\u652F\u6301 NC \u6807\u8BB0\u3001\u8DE8\u9875\u7B26\u3001\u4FEE\u6B63\u4F4D\u53F7\u3001\u6240\u9009\u5F15\u811A\u8868\u3001\u540C\u7C7B\u5668\u4EF6\u548C\u7F51\u7EDC\u5BFC\u822A\u3002\n\n\u5BFC\u5165\u914D\u7F6E\u524D\u53EF\u9884\u89C8\u53D8\u66F4\u3002\u914D\u7F6E\u5305\u4E0D\u542B\u5668\u4EF6\u53C2\u6570\u6216\u516C\u53F8\u81EA\u5B9A\u4E49\u5B57\u6BB5\u3002"
    pack $p.pickGuide -fill x -padx $pad
    Synchronize
}
proc ::QuickKeys::About {p pad gap} {
    variable Font; variable Bold; variable Small
    ::QuickUpdate::Panel $p $pad $gap
    label $p.news -text "\u5728\u7EBF\u5347\u7EA7" -font $Bold -fg #173752 -bg white -anchor w
    pack $p.news -fill x -padx $pad -pady $pad
    label $p.notes -font $Font -fg #324d66 -bg white -justify left -anchor w \
        -text "\u53D1\u73B0\u65B0\u7248\u540E\uFF0C\u70B9\u51FB\u201C\u7ACB\u5373\u5347\u7EA7\u201D\u4E0B\u8F7D\u5E76\u9A8C\u8BC1\u7B7E\u540D\u3002\n\u5728\u5347\u7EA7\u7A97\u53E3\u9009\u62E9 Capture 16.6 \u6216 17.4\uFF0C\u786E\u8BA4\u540E\u4FDD\u5B58\u5DE5\u4F5C\u5E76\u9000\u51FA\u3002\n\u6240\u9009\u7248\u672C\u9000\u51FA\u540E\u624D\u4F1A\u5B89\u88C5\uFF0C\u91CD\u65B0\u6253\u5F00 Capture \u5373\u53EF\u4F7F\u7528\u3002"
    pack $p.notes -fill x -padx $pad
    label $p.manual -font $Small -fg #425971 -bg #f5f8fc -justify left -anchor w -padx $pad -pady $pad \
        -text "\u4FDD\u7559\u5DF2\u4FDD\u5B58\u7684\u5FEB\u6377\u952E\u3001\u5DE5\u5177\u680F\u8BBE\u7F6E\u548C\u4E2A\u4EBA\u914D\u7F6E\u3002\n\u5982\u679C\u624B\u52A8\u4FEE\u6539\u8FC7\u63D2\u4EF6\u811A\u672C\uFF0C\u8BF7\u5148\u5907\u4EFD\uFF0C\u5347\u7EA7\u7A0B\u5E8F\u4E0D\u4F1A\u76F4\u63A5\u8986\u76D6\u3002"
    pack $p.manual -fill x -padx $pad -pady $pad
    foreach site {github gitee} label {GitHub Gitee} url [list $::QuickToolsHelp::Repository $::QuickToolsHelp::Mirror] {
        frame $p.$site -bg #f4f7fb -padx $pad -pady $pad
        button $p.$site.visit -command [list ::QuickToolsHelp::OpenRepository $site] -text "\u8BBF\u95EE $label" \
            -cursor hand2 -font $Font -width 12 -relief flat -bd 0 -pady [expr {2*$gap}] \
            -fg white -bg #155ca2 -activebackground #103e70 -activeforeground white
        label $p.$site.url -text $url -anchor w -bg #f4f7fb -font $Small -fg #285880 -cursor hand2
        bind $p.$site.url <ButtonRelease-1> [list ::QuickToolsHelp::OpenRepository $site]
        pack $p.$site.visit -side right
        pack $p.$site.url -side left -fill x -expand 1
        pack $p.$site -fill x -padx $pad -pady $pad
    }
}
proc ::QuickKeys::Build {w} {
    variable Base; variable Draft; variable Editing; variable LastFile; variable Original
    variable Font; variable Query; variable Group; variable Page; variable Current; variable Metrics; variable EditMode
    set Base [::OrCADQuickTools::Defaults]
    set Current [::OrCADQuickTools::EffectiveActions]
    set LastFile [Snapshot]
    set Editing -1
    set Draft $Base
    set invalid [catch {set Draft [Apply $Base [Saved]]} reason]
    set Original $Draft
    set EditMode [expr {$invalid || [array size ::OrCADQuickTools::RejectedKeys] > 0}]
    set Query ""; set Group "\u5168\u90E8\u5206\u7C7B"; set Page keys
    set line [font metrics $Font -linespace]
    set pad [expr {$line < 12 ? 6 : $line/2}]
    set gap [expr {$line < 8 ? 1 : $line/8}]
    toplevel $w -bg white
    wm withdraw $w
    wm title $w "\u5E2E\u52A9\u4E0E\u8BBE\u7F6E  \u00B7  OrCAD Quick Tools"
    if {[winfo viewable .]} {wm transient $w .}
    Header $w $pad $gap
    Footer $w $pad $gap
    canvas $w.view -highlightthickness 0 -bg white -yscrollincrement $line
    foreach panel {rows options about} {frame $w.view.$panel -bg white}
    $w.view create window 0 0 -window $w.view.rows -anchor nw -tags panel
    Options $w.view.options $pad $gap
    About $w.view.about $pad $gap
    Rows $w.view.rows $pad $gap
    # Measure both presentations with all rows before applying the search.
    set initialMode $EditMode
    set width 0; set height 0
    foreach EditMode {1 0} {
        Filter
        Tab keys
        update idletasks
        foreach panel {rows options about} {
            set child $w.view.$panel
            if {[winfo reqwidth $child] > $width} {set width [winfo reqwidth $child]}
            if {[winfo reqheight $child] > $height} {set height [winfo reqheight $child]}
        }
    }
    set EditMode $initialMode
    Filter
    Tab keys
    if {$invalid} {
        Note "\u672C\u5730\u8BBE\u7F6E\u65E0\u6CD5\u8BFB\u53D6\uFF0C\u5DF2\u663E\u793A\u5B89\u88C5\u9ED8\u8BA4\u3002\u4FDD\u5B58\u5C06\u66FF\u6362\u635F\u574F\u7684\u8BBE\u7F6E\u3002" 1
    } elseif {[array size ::OrCADQuickTools::RejectedKeys]} {
        set failed {}
        foreach name [array names ::OrCADQuickTools::RejectedKeys] {
            lappend failed $::OrCADQuickTools::RejectedKeys($name)
        }
        Note "\u672C\u6B21\u542F\u52A8\u672A\u80FD\u6CE8\u518C [join $failed {, }]\u3002\u8BF7\u6539\u952E\u6216\u53D6\u6D88\u7ED1\u5B9A\u540E\u91CD\u542F\u3002" 1
    } elseif {$Draft ne $Current} {
        Note "\u5F53\u524D\u663E\u793A\u5DF2\u751F\u6548\u7684\u5FEB\u6377\u952E\u3002\u70B9\u51FB\u201C\u81EA\u5B9A\u4E49\u5FEB\u6377\u952E\u201D\u67E5\u770B\u91CD\u542F\u540E\u751F\u6548\u7684\u6539\u52A8\u3002"
    } else {
        GuideNote
    }
    bind $w <Escape> {::QuickKeys::Cancel}
    # Another Capture version may have changed the shared diagnostic setting.
    bind $w <Activate> {if {"%W" eq "$::QuickKeys::Window" && $::QuickKeys::Page eq "options"} {::QuickKeys::Synchronize}}
    bind $w <Control-f> {::QuickKeys::EntryFocus; break}
    bind $w <Return> {if {[winfo class %W] eq "Button"} {%W invoke; break}}
    bind $w.filters.query <Escape> {::QuickKeys::ClearFilter; focus $::QuickKeys::Window; break}
    wm protocol $w WM_DELETE_WINDOW ::QuickKeys::Close
    wm resizable $w 0 0
    update idletasks
    set Metrics [list $width $height]
    $w.view itemconfigure panel -width $width
    foreach part {filters note} {
        set h [winfo reqheight $w.$part]
        $w.$part configure -height $h -width 1
        grid propagate $w.$part 0
    }
    bind $w <Destroy> {if {"%W" eq "$::QuickKeys::Window"} {::QuickKeys::Watch vdelete}}
    Watch variable
    Place $w
}
proc ::QuickKeys::Place {w} {
    variable Metrics
    set area [::QuickDialogs::Area $w]
    set line [$w.view cget -yscrollincrement]
    set wrap [expr {[lindex $area 2]-[lindex $area 0]-6*$line}]
    if {$wrap > [lindex $Metrics 0]-2*$line} {set wrap [expr {[lindex $Metrics 0]-2*$line}]}
    if {$wrap < 120} {set wrap 120}
    foreach id {text info} {$w.note.$id configure -wraplength $wrap}
    ::QuickDialogs::Fit $w $w.view.rows $area $line [list $w.tabs $w.filters $w.bar $w.note] $Metrics
}
proc ::QuickKeys::Open {page} {
    variable Window
    ::QuickPalette::EnsureTk
    if {![winfo exists $Window]} {
        if {[catch {Build $Window} message]} {
            set details $::errorInfo
            catch {destroy $Window}
            error $message $details
        }
    } else {
        Place $Window
    }
    Tab $page
    wm deiconify $Window
    raise $Window
    focus $Window
}
proc ::QuickKeys::Show {args} {
    if {[catch {Open options} reason]} {::OrCADQuickTools::Log "\u529F\u80FD\u8BBE\u7F6E\u65E0\u6CD5\u6253\u5F00\u3002$reason"}
}
# END MODULE: 13 HELP AND SETTINGS

# ============================================================================
# BEGIN MODULE: 14 CAPTURE TOP-LEVEL MENU
# Development source: src/OrCADQuickMenu.tcl
# ============================================================================
# Runtime-only Capture menu. Follow the top-level popup in OrCloudMenu.tcl
# and the update/check callbacks in capObjectAlignmentInit.tcl (16.6/17.4).
# Never modify vendor XML or remove another plugin's entry.
namespace eval ::QuickMenu {
    variable Root OrCADQuickToolsMenu
    if {![info exists State]} {variable State idle}
    if {![info exists Pending]} {variable Pending ""}
    if {![info exists Running]} {variable Running 0}
    variable Registered
    variable Handler
    variable Enabler
}

# Only suppress the full Accessories menu if Capture confirms insertion.
proc ::QuickMenu::Active {} {
    variable State; variable Root
    # A later menu rebuild by Capture or another plugin may drop our tree.
    # As soon as the host asks for Accessories again, restore the fallback.
    return [expr {$State eq "verified" &&
        ![catch {Present [list $Root Item_help]} found] && $found}]
}

proc ::QuickMenu::CanRun {id args} {
    variable Running; variable Handler; variable Enabler
    if {$Running || ![info exists Handler($id)] ||
        ![llength [info commands $Handler($id)]]} {return false}
    # Settings and help are also available on the start page. The full
    # design export accepts a selected DSN in Project Manager.
    if {![info exists Enabler($id)]} {return true}
    if {$id ne "help" && $id ne "allpins" &&
        ([catch {IsSchematicViewActive} active] || ![string is true -strict $active])} {return false}
    if {[catch {$Enabler($id)} enabled] || ![string is true -strict $enabled]} {return false}
    return true
}

proc ::QuickMenu::IsChecked {id args} {
    return [expr {[::OrCADQuickTools::Checked $id] == 1}]
}

proc ::QuickMenu::Run {id args} {
    variable Handler; variable Running
    # Selection may have changed since the menu was opened.
    if {![CanRun $id]} {return}
    set Running 1
    set failed [catch {::QuickToolsHelp::Invoke $Handler($id)} message]
    set Running 0
    if {$failed} {::OrCADQuickTools::Log "\u83DC\u5355\u64CD\u4F5C\u5931\u8D25\u3002$message"}
    if {[::OrCADQuickTools::Checked $id] >= 0} {Refresh}
}

proc ::QuickMenu::Bind {kind id} {
    variable Registered
    set tag [join [list OrCADQT_Menu $kind $id] _]
    if {![info exists Registered($tag)]} {
        set alias ::QuickMenu::$tag
        interp alias {} $alias {} ::QuickMenu::$kind $id
        # The main registry alone owns key bindings. Unbound and rejected
        # shortcuts must still have menu actions.
        RegisterAction $tag ::QuickToolbar::Always "" $alias ""
        set Registered($tag) 1
    }
    return $tag
}

# Prepare all records before the first InsertXMLMenu. Keep paths ASCII and
# localize only visible labels, not native command identifiers.
proc ::QuickMenu::Records {} {
    variable Root; variable Handler; variable Enabler
    foreach row [::OrCADQuickTools::EffectiveActions] {set actions([lindex $row 4]) $row}
    set records [list [list [list $Root] "" "" \
        [list popup $::QuickToolsHelp::MenuName 0 "" "" "" ""] ""]]
    foreach item [::OrCADQuickTools::Catalog] {
        foreach {id group label callback} $item break
        if {![regexp {^[a-zA-Z][a-zA-Z0-9_]*$} $id] || [info exists seen($id)]} {
            error "Invalid menu id: $id"
        }
        set seen($id) 1
        set parent [list $Root]
        if {$group ne ""} {
            if {![info exists groups($group)]} {
                set groups($group) [list $Root Group_$id]
                lappend records [list $groups($group) "" "" [list popup $group 0 "" "" "" ""] ""]
            }
            set parent $groups($group)
        } elseif {$id eq "toolbar" || $id eq "help"} {
            lappend records [list [list $Root Sep_$id] "" "" [list separator] ""]
        }
        set Handler($id) $callback
        set key ""; set hint $label
        if {[info exists actions($callback)]} {
            set row $actions($callback)
            set key [lindex $row 1]
            set hint [lindex $row 2]
            set Enabler($id) [lindex $row 3]
        }
        set fields [list action $label 0 [Bind Run $id] [Bind CanRun $id] $key "" "" $hint]
        if {[::OrCADQuickTools::Checked $id] >= 0} {lappend fields [Bind IsChecked $id]}
        lappend records [list [linsert $parent end Item_$id] "" "" $fields ""]
    }
    return $records
}

proc ::QuickMenu::Present {path} {
    set found [FindXMLMenu $path]
    return [expr {$found ne "" && $found ne "NULL" && $found ne "0"}]
}

# Do not edit a live menu while Capture is executing its callback.
proc ::QuickMenu::Refresh {} {
    variable State; variable Pending
    if {($State eq "verified" || $State eq "unverified") &&
        $Pending eq "" && [llength [info commands ::RefreshMenu]]} {
        set Pending [after idle ::QuickMenu::RefreshNow]
    }
}
proc ::QuickMenu::RefreshNow {} {
    variable Pending; variable State
    set Pending ""
    if {[catch {RefreshMenu} reason]} {
        set State unverified
        catch {::QuickToolbar::Trace "menu refresh failed: $reason" {WARN menu refresh failed}}
    }
}

# Capture's XML command consumes a narrow native string, unlike Tk and
# AddAccessoryMenu. Serialize the list first, then pass its system bytes only
# at the API boundary. Never change the process encoding or the UI model.
proc ::QuickMenu::Insert {record} {
    if {[encoding system] eq "cp936"} {
        return [InsertXMLMenu [encoding convertfrom identity [encoding convertto cp936 $record]]]
    }
    return [InsertXMLMenu $record]
}

proc ::QuickMenu::Install {} {
    variable Root; variable State
    if {$State ne "idle"} {return [expr {$State eq "verified" || $State eq "unverified"}]}
    if {![llength [info commands ::InsertXMLMenu]] ||
        ![llength [info commands ::RegisterAction]]} {return 0}
    set State building
    set verify [llength [info commands ::FindXMLMenu]]
    set owned 0
    if {[catch {
        if {$verify && [Present [list $Root]]} {error "Menu id already in use: $Root"}
        foreach record [Records] {
            set path [lindex $record 0]
            set result [Insert $record]
            # Prefer a readback over inferring success from a Tcl return code.
            if {$verify && [lindex $record 3 0] ne "separator"} {
                if {![Present $path]} {error "Missing menu item: $path"}
            } elseif {!$verify && $result eq "0"} {
                error "Menu rejected: $path"
            }
            if {$verify && [llength $path] == 1} {set owned 1}
        }
    } reason]} {
        set State failed
        if {$owned && [llength [info commands ::DeleteXMLMenu]]} {
            catch {DeleteXMLMenu [list $Root]}
        }
        catch {::QuickToolbar::Trace "menu fallback: $reason"}
        return 0
    }
    set State [expr {$verify ? "verified" : "unverified"}]
    catch {::QuickToolbar::Trace "menu $State"}
    Refresh
    return 1
}
# END MODULE: 14 CAPTURE TOP-LEVEL MENU

# ============================================================================
# BEGIN MODULE: 15 UPDATE NOTICES, VERIFIED DOWNLOAD AND SIGNED UPGRADE
# Development source: src/OrCADQuickUpdate.tcl
# ============================================================================
# Keep the request independent of the settings window. Never start a download
# on load, on tab changes, or in response to an automatic check.
namespace eval ::QuickUpdate {
    variable Helper [file normalize [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]]
    variable Preference [::QuickPreferences::Path update.enabled]
    variable Last [::QuickPreferences::Path update.last]
    variable Notice .orcadQuickUpdateNotice
    foreach {name initial} {
        Channel {} Timer {} Bytes {} Operation {} Release {} Phase idle Message {}
        Initialized 0 Enabled 1 Startup {} NoticeTimer {}
        ProgressTimer {} ProgressStep 0 StartedAt 0
    } {
        if {![info exists $name]} {variable $name $initial}
    }
    unset name initial
}
proc ::QuickUpdate::CaptureHost {} {
    return [expr {[string equal -nocase [file tail [info nameofexecutable]] Capture.exe] &&
        [llength [info commands ::RegisterAction]] && ![info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]}]
}
proc ::QuickUpdate::ReadEnabled {} {
    variable Preference
    if {![file exists $Preference]} {return 1}
    return [expr {![catch {::QuickPreferences::Read $Preference} setting] && [string trim $setting] eq "1"}]
}
proc ::QuickUpdate::Initialize {} {
    variable Initialized; variable Enabled; variable Startup
    if {$Initialized} {return}
    set Initialized 1
    set Enabled [ReadEnabled]
    if {$Enabled && [CaptureHost]} {set Startup [after 15000 ::QuickUpdate::Daily]}
}
proc ::QuickUpdate::CancelStartup {} {
    variable Startup
    if {$Startup ne ""} {after cancel $Startup; set Startup ""}
}
proc ::QuickUpdate::Toggle {} {
    variable Enabled; variable Preference
    # The checkbutton has already changed Enabled. Restore it on write failure.
    if {[catch {::QuickPreferences::Write $Preference $Enabled}]} {
        set Enabled [expr {!$Enabled}]
        set p $::QuickKeys::Window.view.about.update
        $p.status configure -fg #a53621 -text "\u65E0\u6CD5\u4FDD\u5B58\u68C0\u67E5\u8BBE\u7F6E\uFF0C\u8BF7\u68C0\u67E5\u914D\u7F6E\u76EE\u5F55\u7684\u5199\u5165\u6743\u9650\u3002"
        return
    }
    if {!$Enabled} {CancelStartup; Dismiss}
    Render
}
# The date-specific lock also prevents simultaneous launches of the same
# Capture family from starting two checks. A stale lock expires the next day.
proc ::QuickUpdate::ClaimDay {} {
    variable Last
    if {$Last eq ""} {return 0}
    set today [clock format [clock seconds] -format %Y-%m-%d]
    set lock "$Last.$today.lock"
    if {[catch {
        file mkdir [file dirname $Last]
        close [open $lock {WRONLY CREAT EXCL}]
    }]} {return 0}
    set claimed 0
    catch {
        if {![file exists $Last] || [string trim [::QuickPreferences::Read $Last]] ne $today} {
            ::QuickPreferences::Write $Last $today
            set claimed 1
        }
    }
    catch {file delete -- $lock}
    return $claimed
}
proc ::QuickUpdate::Daily {} {
    variable Enabled; variable Channel
    CancelStartup
    if {![CaptureHost] || !$Enabled || $Channel ne "" || ![ReadEnabled] || ![ClaimDay]} {return}
    Start daily
}
proc ::QuickUpdate::Dismiss {} {
    variable Notice; variable NoticeTimer
    if {$NoticeTimer ne ""} {after cancel $NoticeTimer; set NoticeTimer ""}
    if {[llength [info commands ::winfo]] && [winfo exists $Notice]} {destroy $Notice}
}
proc ::QuickUpdate::View {} {
    Dismiss
    if {[catch {::QuickKeys::Open about} reason]} {
        ::OrCADQuickTools::Log "\u65E0\u6CD5\u6253\u5F00\u66F4\u65B0\u9875\u9762\u3002$reason"
    }
}
proc ::QuickUpdate::Notify {} {
    variable Notice; variable NoticeTimer; variable Enabled; variable Release
    if {!$Enabled || ![ReadEnabled]} {return}
    ::QuickPalette::EnsureTk
    set p $::QuickKeys::Window.view.about
    if {[winfo exists $p] && [winfo viewable $p]} {return}
    Dismiss
    set w $Notice
    set font $::QuickKeys::Font
    set pad [expr {[font metrics $font -linespace]/2}]
    toplevel $w -bg white -padx $pad -pady $pad
    wm withdraw $w
    wm title $w "OrCAD Quick Tools"
    wm resizable $w 0 0
    wm protocol $w WM_DELETE_WINDOW ::QuickUpdate::Dismiss
    bind $w <Escape> ::QuickUpdate::Dismiss
    label $w.title -font $::QuickKeys::Bold -fg #174e85 -bg white \
        -text "\u53D1\u73B0\u65B0\u7248 v[lindex $Release 0]"
    button $w.view -text "\u67E5\u770B\u66F4\u65B0" -command ::QuickUpdate::View -cursor hand2 \
        -font $font -bg #155ca2 -fg white -padx $pad -relief flat -bd 0
    button $w.later -text "\u7A0D\u540E" -command ::QuickUpdate::Dismiss -cursor hand2 \
        -font $font -bg white -fg #254661 -padx $pad -relief flat -bd 0
    pack $w.title $w.view $w.later -side left -padx $pad
    update idletasks
    foreach {l t r b} [::QuickDialogs::Area $w] break
    set x [::NetNavigator::Clamp [expr {$r-[winfo reqwidth $w]-4*$pad}] $l $r]
    set y [::NetNavigator::Clamp [expr {$b-[winfo reqheight $w]-8*$pad}] $t $b]
    wm geometry $w "+$x+$y"
    wm deiconify $w
    set NoticeTimer [after 30000 ::QuickUpdate::Dismiss]
}
proc ::QuickUpdate::Folder {} {
    if {![info exists ::env(LOCALAPPDATA)] || [file pathtype $::env(LOCALAPPDATA)] ne "absolute"} {return ""}
    return [file join $::env(LOCALAPPDATA) OrCADQuickTools downloads]
}
proc ::QuickUpdate::ZipPath {} {
    variable Release
    if {[Folder] eq "" || [llength $Release] != 4} {return ""}
    foreach {v date sum source} $Release break
    return [file join [Folder] "OrCADQuickTools-v$v-$date-runtime.zip"]
}
proc ::QuickUpdate::Reveal {} {
    variable Phase
    if {$Phase ne "saved"} {return}
    if {![file isfile [ZipPath]]} {Failure MISSING; return}
    if {[catch {exec [file join $::env(WINDIR) explorer.exe] [file nativename [Folder]] &}]} {
        variable Message
        set Message "\u8BF7\u624B\u52A8\u6253\u5F00\u76EE\u5F55  [file nativename [Folder]]"
        Render
    }
}
proc ::QuickUpdate::Changes {} {
    variable Release; variable Phase
    if {$Phase ne "available" && $Phase ne "saved"} {return}
    set root $::QuickToolsHelp::Repository
    if {[lindex $Release 3] eq "gitee"} {set root $::QuickToolsHelp::Mirror}
    set url "$root/blob/main/CHANGELOG.md"
    if {[catch {exec [file join $::env(WINDIR) System32 rundll32.exe] url.dll,FileProtocolHandler $url &}]} {
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u66F4\u65B0\u8BF4\u660E" \
            -message "\u8BF7\u5728\u6D4F\u89C8\u5668\u4E2D\u6253\u5F00\u4EE5\u4E0B\u5730\u5740\u3002\n$url"
    }
}
proc ::QuickUpdate::StatusText {} {
    variable Phase; variable Message; variable StartedAt
    if {[lsearch -exact {checking downloading preparing} $Phase] >= 0 && $StartedAt > 0} {
        set elapsed [expr {[clock seconds] - $StartedAt}]
        if {$elapsed >= 1} {return "$Message\uFF08\u5DF2\u8017\u65F6 $elapsed \u79D2\uFF09"}
    }
    return $Message
}
proc ::QuickUpdate::StopProgress {} {
    variable ProgressTimer; variable ProgressStep
    if {$ProgressTimer ne ""} {after cancel $ProgressTimer; set ProgressTimer ""}
    set ProgressStep 0
    if {![llength [info commands ::winfo]]} {return}
    set p $::QuickKeys::Window.view.about.update
    if {[winfo exists $p.progress]} {
        catch {$p.progress delete bar}
        catch {grid remove $p.progress}
    }
}
proc ::QuickUpdate::TickProgress {} {
    variable ProgressTimer; variable ProgressStep; variable Phase
    set ProgressTimer ""
    if {[lsearch -exact {checking downloading preparing} $Phase] < 0} {
        StopProgress
        return
    }
    if {![llength [info commands ::winfo]]} {return}
    set p $::QuickKeys::Window.view.about.update
    if {![winfo exists $p.progress] || ![winfo exists $p.status]} {return}
    set width [winfo width $p.progress]
    if {$width < 20} {set width [winfo reqwidth $p.progress]}
    if {$width < 20} {set width 240}
    set height [winfo height $p.progress]
    if {$height < 4} {set height 6}
    set bar [expr {$width / 3}]
    if {$bar < 48} {set bar 48}
    if {$bar > $width} {set bar $width}
    set travel [expr {$width + $bar}]
    set x [expr {($ProgressStep * 14) % $travel - $bar}]
    $p.progress delete bar
    $p.progress create rectangle $x 0 [expr {$x + $bar}] $height -fill #155ca2 -outline {} -tags bar
    incr ProgressStep
    $p.status configure -text [StatusText]
    set ProgressTimer [after 80 ::QuickUpdate::TickProgress]
}
proc ::QuickUpdate::Resize {u width pad} {
    set wrap [expr {$width - 2 * $pad}]
    if {$wrap >= 120 && [winfo exists $u.status]} {
        $u.status configure -wraplength $wrap
    }
}
proc ::QuickUpdate::Render {} {
    variable Phase; variable Message; variable ProgressTimer
    set busy [expr {[lsearch -exact {checking downloading preparing} $Phase] >= 0}]
    if {!$busy} {StopProgress}
    if {![llength [info commands ::winfo]]} {return}
    set p $::QuickKeys::Window.view.about.update
    if {![winfo exists $p.status]} {return}
    $p.check configure -state [expr {$busy ? "disabled" : "normal"}] -text "\u68C0\u67E5\u66F4\u65B0"
    grid remove $p.notes $p.download $p.folder $p.upgrade
    set color #354e6c
    set text [StatusText]
    switch -- $Phase {
        idle {set text "\u4F18\u5148\u4ECE Gitee \u68C0\u67E5\u66F4\u65B0\uFF0C\u65E0\u6CD5\u83B7\u53D6\u65F6\u81EA\u52A8\u5207\u6362\u5230 GitHub\u3002"}
        checking {$p.check configure -text "\u6B63\u5728\u68C0\u67E5\u2026"}
        available {grid $p.notes; grid $p.download; grid $p.upgrade; set color #135c9f}
        downloading {$p.check configure -text "\u6B63\u5728\u4E0B\u8F7D\u2026"}
        saved {grid $p.notes; grid $p.folder; grid $p.upgrade; set color #116549}
        preparing {$p.check configure -text "\u51C6\u5907\u5347\u7EA7\u2026"}
        queued {set color #135c9f}
        error {set color #a53621}
    }
    $p.status configure -text $text -fg $color
    if {$busy} {
        grid $p.progress
        if {$ProgressTimer eq ""} {TickProgress}
    }
}
proc ::QuickUpdate::Failure {code} {
    variable Phase; variable Message; variable Release; variable StartedAt
    set Phase error
    set Release {}
    set StartedAt 0
    switch -- $code {
        NETWORK {set Message "\u65E0\u6CD5\u8FDE\u63A5\u66F4\u65B0\u6E90\uFF0C\u8BF7\u68C0\u67E5\u7F51\u7EDC\u6216\u7A0D\u540E\u91CD\u8BD5\u3002"}
        TIMEOUT {set Message "\u8BF7\u6C42\u8D85\u65F6\uFF0C\u8BF7\u7A0D\u540E\u91CD\u65B0\u68C0\u67E5\u3002"}
        MANIFEST {set Message "\u672A\u83B7\u53D6\u5230\u6709\u6548\u7684\u7248\u672C\u6E05\u5355\uFF0C\u8BF7\u7A0D\u540E\u91CD\u8BD5\u3002"}
        CONFLICT {set Message "\u4E24\u4E2A\u4ED3\u5E93\u7684\u540C\u7248\u672C\u5B89\u88C5\u5305\u4E0D\u4E00\u81F4\uFF0C\u5DF2\u505C\u6B62\u4E0B\u8F7D\u3002"}
        NOTNEWER {set Message "\u4EC5\u652F\u6301\u4E0B\u8F7D\u6BD4\u5F53\u524D\u7248\u672C\u66F4\u65B0\u7684\u5B89\u88C5\u5305\u3002"}
        HASH {set Message "\u5B89\u88C5\u5305 SHA-256 \u6821\u9A8C\u4E0D\u7B26\uFF0C\u672A\u4FDD\u5B58\u3002\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
        PACKAGE {set Message "\u5B89\u88C5\u5305\u5185\u5BB9\u6216\u7248\u672C\u4E0D\u7B26\uFF0C\u672A\u4FDD\u5B58\u3002\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
        EXISTS {set Message "\u4E0B\u8F7D\u76EE\u5F55\u5DF2\u6709\u540C\u540D\u6587\u4EF6\u4E14\u5185\u5BB9\u4E0D\u540C\uFF0C\u672A\u8986\u76D6\u3002"}
        IO {set Message "\u65E0\u6CD5\u4FDD\u5B58\u5B89\u88C5\u5305\uFF0C\u8BF7\u68C0\u67E5\u4E0B\u8F7D\u76EE\u5F55\u6743\u9650\u548C\u53EF\u7528\u7A7A\u95F4\u3002"}
        MISSING {set Message "\u672A\u627E\u5230\u5DF2\u4E0B\u8F7D\u7684\u6587\u4EF6\uFF0C\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
        SIGNATURE {set Message "\u7248\u672C\u7B7E\u540D\u65E0\u6548\u6216\u7F3A\u5931\uFF0C\u5DF2\u505C\u6B62\u5347\u7EA7\u3002"}
        TARGET {set Message "\u672A\u627E\u5230\u53EF\u5B89\u5168\u5347\u7EA7\u7684 Capture \u5B89\u88C5\u76EE\u5F55\u3002"}
        START {set Message "\u65E0\u6CD5\u542F\u52A8\u5347\u7EA7\u7A0B\u5E8F\uFF0C\u8BF7\u68C0\u67E5\u5B89\u88C5\u76EE\u5F55\u548C\u7CFB\u7EDF\u6743\u9650\u3002"}
        BUSY {set Message "\u5DF2\u6709\u5347\u7EA7\u7A0B\u5E8F\u6B63\u5728\u8FD0\u884C\uFF0C\u8BF7\u5148\u5B8C\u6210\u6216\u53D6\u6D88\u8BE5\u4EFB\u52A1\u3002"}
        default {set Message "\u66F4\u65B0\u52A9\u624B\u4E0D\u53EF\u7528\uFF0C\u8BF7\u786E\u8BA4\u5DF2\u540C\u65F6\u66F4\u65B0 TCL \u548C EXE\u3002"}
    }
    Render
}
proc ::QuickUpdate::Reply {action line} {
    variable Phase; variable Message; variable Release; variable StartedAt
    set StartedAt 0
    if {[regexp {^ERROR ([A-Z]+)$} $line _ code]} {Failure $code; return}
    if {![regexp {^(OK|SAVED|QUEUED) ([0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}) ([0-9]{4}\.[0-9]{2}\.[0-9]{2}) ([0-9a-f]{64}) (github|gitee)$} \
            $line _ result version date checksum source]} {Failure REPLY; return}
    set info [list $version $date $checksum $source]
    if {($action eq "check" || $action eq "daily") && $result eq "OK"} {
        set Release {}
        set from [expr {$source eq "github" ? "GitHub" : "Gitee"}]
        set cmp [package vcompare $version $::QuickToolsHelp::ToolsVersion]
        if {$cmp > 0} {
            set Release $info
            set Phase available
            set Message "\u53D1\u73B0\u65B0\u7248 v$version   \u00B7   $date   \u00B7   $from"
        } elseif {$cmp == 0} {
            set Phase current
            set Message "$from \u516C\u5F00\u7248 v$version\uFF0C\u4E0E\u5F53\u524D\u7248\u672C\u4E00\u81F4\u3002"
        } else {
            set Phase ahead
            set Message "\u5F53\u524D\u7248\u672C\u8F83\u65B0\uFF0C$from \u516C\u5F00\u7248\u4E3A v$version\u3002"
        }
    } elseif {$action eq "download" && $result eq "SAVED" && $info eq $Release} {
        if {![file isfile [ZipPath]]} {Failure MISSING; return}
        set Phase saved
        set Message "v$version \u5DF2\u4E0B\u8F7D\u5E76\u901A\u8FC7 SHA-256 \u6821\u9A8C\uFF0C\u5C1A\u672A\u5B89\u88C5\u3002"
    } elseif {$action eq "upgrade" && $result eq "QUEUED" && $info eq $Release} {
        set Phase queued
        set Message "v$version \u5C1A\u672A\u5B89\u88C5\u3002\u72EC\u7ACB\u5347\u7EA7\u7A97\u53E3\u5DF2\u6253\u5F00\uFF0C\u8BF7\u5728\u5347\u7EA7\u7A97\u53E3\u70B9\u201C\u786E\u8BA4\u5347\u7EA7\u201D\u540E\uFF0C\u624B\u52A8\u4FDD\u5B58\u56FE\u7EB8\u5E76\u5173\u95ED Cadence / Capture\uFF0C\u9000\u51FA\u540E\u5C06\u81EA\u52A8\u5F00\u59CB\u5B89\u88C5\u3002"
    } else {
        Failure REPLY
        return
    }
    Render
    if {$action eq "daily" && $Phase eq "available" && [catch {Notify} reason]} {
        Dismiss
        ::OrCADQuickTools::Log "$Message\u3002\u8BF7\u5728\u201C\u5173\u4E8E\u4E0E\u66F4\u65B0\u201D\u4E2D\u67E5\u770B\u3002"
    }
}
proc ::QuickUpdate::Finish {pipe {errorCode ""}} {
    variable Channel; variable Timer; variable Bytes; variable Operation; variable StartedAt
    if {$Channel eq "" || $pipe ne $Channel} {return}
    if {$Timer ne ""} {after cancel $Timer}
    set Timer ""
    set Channel ""
    set StartedAt 0
    catch {fileevent $pipe readable {}}
    # Keep nonblocking mode at close, including timeout and helper failure.
    catch {close $pipe}
    if {$errorCode ne ""} {
        Failure $errorCode
    } else {
        Reply $Operation [string trimright $Bytes "\r\n"]
    }
    set Bytes ""
}
proc ::QuickUpdate::Read {pipe} {
    variable Channel; variable Bytes
    if {$Channel ne $pipe} {return}
    if {[catch {append Bytes [read $pipe 513]}] || [string length $Bytes] > 512} {
        Finish $pipe REPLY
    } elseif {[eof $pipe]} {
        Finish $pipe
    }
}
proc ::QuickUpdate::Connect {arguments} {
    variable Helper
    return [open [linsert $arguments 0 | $Helper] r]
}
proc ::QuickUpdate::Start {action} {
    variable Channel; variable Phase; variable Release
    variable Timer; variable Bytes; variable Message; variable Operation; variable StartedAt
    if {$Channel ne ""} {return}
    set version $::QuickToolsHelp::ToolsVersion
    set timeout 45000
    if {$action eq "check" || $action eq "daily"} {
        if {$action eq "check"} {
            CancelStartup
            if {[CaptureHost]} {ClaimDay}
        }
        set args [list --quick-check $version]
        set Release {}
        set Phase checking
        set Message "\u6B63\u5728\u68C0\u67E5\u516C\u5F00\u7248\u672C\uFF0C\u8BF7\u7A0D\u5019\u2026"
    } elseif {$action eq "download" && $Phase eq "available" && [llength $Release] == 4} {
        set args [linsert $Release 0 --quick-download $version]
        set Phase downloading
        set Message "\u6B63\u5728\u4E0B\u8F7D\u5E76\u6821\u9A8C v[lindex $Release 0]\uFF0C\u4E0D\u4F1A\u81EA\u52A8\u5B89\u88C5\u2026"
    } elseif {$action eq "upgrade" && ($Phase eq "available" || $Phase eq "saved") && [llength $Release] == 4} {
        set args [linsert $Release 0 --quick-upgrade $version]
        lappend args [pid]
        set Phase preparing
        set Message "\u6B63\u5728\u9A8C\u8BC1\u7B7E\u540D\u3001\u4E0B\u8F7D v[lindex $Release 0] \u5E76\u6253\u5F00\u72EC\u7ACB\u5347\u7EA7\u7A97\u53E3\uFF08\u7A0D\u540E\u9700\u624B\u52A8\u5173\u95ED Cadence / Capture\uFF09\u2026"
        set timeout 65000
    } else {return}
    set StartedAt [clock seconds]
    Dismiss
    set Operation $action
    set Bytes ""
    if {[catch {
        set Channel [Connect $args]
        fconfigure $Channel -blocking 0 -translation binary -encoding binary
        set Timer [after $timeout [list ::QuickUpdate::Finish $Channel TIMEOUT]]
        fileevent $Channel readable [list ::QuickUpdate::Read $Channel]
    }]} {
        if {$Channel ne ""} {Finish $Channel HELPER} else {Failure HELPER}
        return
    }
    Render
}
proc ::QuickUpdate::Panel {p pad gap} {
    set font $::QuickKeys::Font
    set bg #edf5ff
    set u $p.update
    frame $u -bg $bg -padx $pad -pady $pad
    label $p.version -font {{Segoe UI} 14 bold} -text "v$::QuickToolsHelp::ToolsVersion" \
        -fg #144c83 -bg $bg -anchor w
    label $u.date -font $::QuickKeys::Small -text "$::QuickToolsHelp::ReleaseVersion" -fg #446689 -bg $bg
    foreach {id label cmd} {
        notes "\u66F4\u65B0\u8BF4\u660E" ::QuickUpdate::Changes
        check "\u68C0\u67E5\u66F4\u65B0" {::QuickUpdate::Start check}
        download "\u4EC5\u4E0B\u8F7D" {::QuickUpdate::Start download}
        folder "\u6253\u5F00\u76EE\u5F55" ::QuickUpdate::Reveal
        upgrade "\u7ACB\u5373\u5347\u7EA7" {::QuickUpdate::Start upgrade}
    } {
        button $u.$id -text $label -command $cmd -cursor hand2 -font $font -padx $pad \
            -relief flat -bd 0 -pady [expr {2*$gap}] -bg #155ca2 -fg white \
            -activebackground #104e8d -activeforeground white -disabledforeground #c6def6
    }
    foreach id {notes download folder} {$u.$id configure -bg white -fg #155ca2}
    checkbutton $u.daily -text "\u542F\u52A8\u65F6\u81EA\u52A8\u68C0\u67E5\u66F4\u65B0\uFF08\u6BCF\u5929\u4E00\u6B21\uFF09" -variable ::QuickUpdate::Enabled \
        -command ::QuickUpdate::Toggle -font $::QuickKeys::Small -bg $bg -activebackground $bg \
        -fg #254661 -selectcolor white -cursor hand2 -bd 0 -anchor w
    label $u.status -bg $bg -font $font -anchor w -justify left -width 1
    canvas $u.progress -height 6 -bg #d7e4f2 -highlightthickness 0 -bd 0
    bind $u.progress <Destroy> ::QuickUpdate::StopProgress
    bind $u <Configure> [list ::QuickUpdate::Resize $u %w $pad]
    grid $p.version -in $u -row 0 -column 0 -sticky w
    grid $u.date -row 0 -column 1 -sticky w -padx $pad
    grid $u.notes -row 0 -column 2 -sticky e -padx $pad
    grid $u.check -row 0 -column 3 -sticky e
    grid $u.status -row 1 -column 0 -columnspan 4 -sticky we -pady $pad
    grid $u.progress -row 2 -column 0 -columnspan 4 -sticky we -pady [list 0 $pad]
    grid remove $u.progress
    grid $u.daily -row 3 -column 0 -columnspan 2 -sticky w
    foreach id {download folder} {grid $u.$id -row 3 -column 2 -sticky e -padx $pad}
    grid $u.upgrade -row 3 -column 3 -sticky e
    grid columnconfigure $u 2 -weight 1
    grid rowconfigure $u 3 -minsize [expr {[font metrics $font -linespace]+6*$gap}]
    pack $u -fill x -padx $pad
    Render
}
# END MODULE: 15 UPDATE NOTICES, VERIFIED DOWNLOAD AND SIGNED UPGRADE

# ============================================================================
# BEGIN MODULE: 16 TOOLBAR TARGET PICKING AND CONTINUOUS MODE
# Development source: src/OrCADToolPick.tcl
# ============================================================================
# Tool-first gestures are scoped to one drawing. Only the normal action
# callbacks may edit the database. Saved tokens are compared, never dereferenced.
namespace eval ::QuickPick {
    variable Preference [::QuickPreferences::Path toolbar.double]
    variable Helper [file normalize [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]]
    foreach {name value} {
        Tool {} Repeat 0 DoubleEnabled 1 Interval 500 Serial 0 Owner {} Previous {}
        Deadline {} Awaiting 0 Direct {} Held 0 Down {} Tail {} TailTimer {} Pending {} Watch {} Pipe {} Busy 0 Initialized 0
    } {
        if {![info exists $name]} {variable $name $value}
    }
    unset name value
}
proc ::QuickPick::Supports {id} {
    return [expr {[lsearch -exact {ncadd ncremove offpage fix pins navigate similar} $id] >= 0}]
}
proc ::QuickPick::Active {} {variable Tool; return $Tool}
proc ::QuickPick::Continuous {} {variable Repeat; return $Repeat}
proc ::QuickPick::Initialize {} {
    variable Preference; variable DoubleEnabled; variable Initialized
    if {$Initialized} {Cancel; return}
    set Initialized 1
    if {[file isfile $Preference] && ![catch {::QuickPreferences::Read $Preference} value] &&
        [regexp {^[01]$} [string trim $value]]} {set DoubleEnabled [string trim $value]}
}
proc ::QuickPick::ToggleDouble {} {
    variable DoubleEnabled; variable Preference
    set requested [expr {!$DoubleEnabled}]
    if {[catch {::QuickPreferences::Write $Preference $requested} why]} {
        ::OrCADQuickTools::Log "\u8FDE\u7EED\u64CD\u4F5C\u8BBE\u7F6E\u672A\u4FDD\u5B58\u3002$why"
        return
    }
    Cancel
    set DoubleEnabled $requested
}
proc ::QuickPick::Guide {id} {
    switch -- $id {
        similar {return "\u8BF7\u5355\u51FB\u4E00\u4E2A\u5668\u4EF6\u4F5C\u4E3A\u5339\u914D\u6837\u672C\u3002"}
        navigate {return "\u8BF7\u5355\u51FB\u5BFC\u7EBF\u3001\u8DE8\u9875\u7B26\u672C\u4F53\u6216\u53EF\u8BC6\u522B\u7684\u5355\u7EBF\u5F15\u811A\u3002"}
        offpage {return "\u8BF7\u70B9\u9009\u6216\u6846\u9009\u8DE8\u9875\u7B26\u53F7\u672C\u4F53\uFF0C\u907F\u5F00\u6587\u5B57\u3002"}
        default {return "\u8BF7\u70B9\u9009\u6216\u6846\u9009\u5668\u4EF6\u3002"}
    }
}
proc ::QuickPick::Hint {id} {
    variable Tool; variable DoubleEnabled; variable Repeat
    if {$Tool eq $id} {
        if {$::QuickPick::Direct ne ""} {return "\u5373\u5C06\u5904\u7406\u6240\u9009\u76EE\u6807\u3002\u6309 Esc \u53D6\u6D88\uFF0C\u53CC\u51FB\u8F6C\u5165\u8FDE\u7EED\u6A21\u5F0F\u3002"}
        set mode [expr {$Repeat ? "\u8FDE\u7EED" : "\u5355\u6B21"}]
        return "$mode \u00B7 [Guide $id]\n\u518D\u70B9\u56FE\u6807\u6216\u6309 Esc \u9000\u51FA\u3002"
    }
    if {$Tool eq "" && [Eligible $id]} {
        set tip "\u5DF2\u6709\u7B26\u5408\u6761\u4EF6\u7684\u9009\u533A\uFF0C\u5355\u51FB\u5C06\u5904\u7406\u6240\u9009\u76EE\u6807\u3002"
    } else {
        set tip "\u5355\u51FB\u540E\u9009\u62E9\u76EE\u6807\u3002[Guide $id]"
    }
    if {$DoubleEnabled} {append tip "\n\u53CC\u51FB\u56FE\u6807\u53EF\u8FDE\u7EED\u64CD\u4F5C\u3002"}
    return $tip
}
proc ::QuickPick::Notify {} {
    variable Tool; variable Repeat
    catch {::QuickPalette::RefreshModes}
    if {$Tool eq ""} {return}
    foreach item [::OrCADQuickTools::Catalog] {
        if {[lindex $item 0] eq $Tool} {
            set mode [expr {$Repeat ? "\u8FDE\u7EED" : "\u5355\u6B21"}]
            ::OrCADQuickTools::Log "[lindex $item 2]\uFF08$mode\uFF09 [Guide $Tool] \u518D\u70B9\u56FE\u6807\u6216\u6309 Esc \u9000\u51FA\u3002"
            break
        }
    }
}

# The companion observes only Escape while this Capture process is in front.
# Closing the pipe stops it. Never take over Capture's native Escape binding.
proc ::QuickPick::EndEscape {} {
    variable Pipe
    if {$Pipe eq ""} {return}
    set p $Pipe; set Pipe ""
    catch {fileevent $p readable {}}
    catch {puts $p stop; flush $p}
    catch {close $p}
}
proc ::QuickPick::ReadEscape {p serial} {
    variable Pipe; variable Serial; variable Interval
    if {$serial != $Serial || $p ne $Pipe} {return}
    if {[catch {gets $p line} n] || ($n < 0 && [eof $p])} {
        EndEscape
        Cancel
        ::OrCADQuickTools::Log "Esc \u76D1\u542C\u4E2D\u65AD\uFF0C\u64CD\u4F5C\u5DF2\u53D6\u6D88\u3002\u8BF7\u68C0\u67E5\u914D\u5957\u7684 EXE\u3002"
    } elseif {$n >= 0} {
        if {$line eq "escape"} {
            Cancel
        } elseif {[regexp {^ready ([1-9][0-9]{0,3})$} $line _ ms]} {
            set Interval $ms
            # First invocation learns the actual Windows setting asynchronously.
            # Never commit a preselection while that reply is outstanding.
            variable Deadline
            if {$Deadline ne "" && $::QuickPick::Awaiting} {
                StopTimer Deadline
                set Deadline [after $Interval [list ::QuickPick::Expire $serial]]
            }
            set ::QuickPick::Awaiting 0
        } else {
            Cancel
            ::OrCADQuickTools::Log "\u8F85\u52A9\u7A0B\u5E8F\u54CD\u5E94\u5F02\u5E38\uFF0C\u5DF2\u53D6\u6D88\u5DE5\u5177\u64CD\u4F5C\u3002"
        }
    }
}
proc ::QuickPick::StartEscape {} {
    variable Pipe; variable Serial; variable Helper
    if {[catch {
        if {![file isfile $Helper]} {error "\u627E\u4E0D\u5230\u8F85\u52A9\u7A0B\u5E8F\u3002"}
        set Pipe [open [list | $Helper --pick-escape [pid]] r+]
        fconfigure $Pipe -blocking 0 -buffering line -translation auto -encoding ascii
        fileevent $Pipe readable [list ::QuickPick::ReadEscape $Pipe $Serial]
    } message]} {
        EndEscape
        ::OrCADQuickTools::Log "Esc \u76D1\u542C\u4E0D\u53EF\u7528\uFF0C\u8BF7\u518D\u70B9\u5DE5\u5177\u56FE\u6807\u9000\u51FA\u3002$message"
    }
}
proc ::QuickPick::StopTimer {name} {
    upvar #0 ::QuickPick::$name timer
    if {$timer ne ""} {after cancel $timer; set timer ""}
}
proc ::QuickPick::Cancel {} {
    variable Tool; variable Repeat; variable Serial; variable Owner
    variable Previous; variable Direct
    if {$Tool eq ""} {return}
    incr Serial
    foreach timer {Pending Deadline Watch} {StopTimer $timer}
    EndEscape
    set ::QuickPick::Awaiting 0
    set ::QuickPick::Held 0; set ::QuickPick::Down {}
    set Tool ""; set Repeat 0; set Owner ""; set Previous {}; set Direct {}
    catch {::QuickPalette::RefreshModes}
}
proc ::QuickPick::Interrupt {} {
    variable Busy
    if {!$Busy} {Cancel}
}
proc ::QuickPick::Page {} {
    if {[catch {IsSchematicViewActive} active] || !$active ||
        [catch {GetActivePage} page] || $page eq "" || $page eq "NULL"} {return ""}
    return $page
}
proc ::QuickPick::Validate {serial} {
    variable Serial; variable Owner; variable Tool
    if {$serial != $Serial || $Tool eq ""} {return 0}
    if {[Page] ne $Owner || !$::QuickToolbar::Enabled} {Cancel; return 0}
    return 1
}
proc ::QuickPick::WatchPage {serial} {
    variable Watch
    if {[Validate $serial]} {set Watch [after 160 [list ::QuickPick::WatchPage $serial]]}
}
proc ::QuickPick::Eligible {id} {
    set check [lindex $::QuickToolbar::Button($id) 2]
    return [expr {![catch {$check} ok] && $ok}]
}
proc ::QuickPick::Selection {} {return [lsort -unique [GetSelectedObjects]]}

# Delay the preselected path only. A second release on the same button
# changes the mode without running the first action on the old selection.
proc ::QuickPick::Expire {serial} {
    variable Deadline; variable Direct
    if {![Validate $serial]} {return}
    set Deadline ""
    if {$Direct ne ""} {
        set expected $Direct
        set Direct {}
        if {[catch {Selection} now] || $now ne $expected} {Cancel; return}
        Dispatch $serial $expected
    }
}
proc ::QuickPick::Timeout {serial} {
    if {[Validate $serial]} {Cancel}
}
# Freeze the first release while a second button is held down. Dragging
# outside the palette never commits the first command later.
proc ::QuickPick::Press {id} {
    variable Deadline; variable Serial; variable Direct; variable Awaiting
    if {$Deadline eq ""} {return}
    set ::QuickPick::Held 1
    set Awaiting 0; set Direct {}
    StopTimer Deadline
    set Deadline [after 2500 [list ::QuickPick::Timeout $Serial]]
}
proc ::QuickPick::Click {id} {
    variable Tool; variable Repeat; variable Busy; variable Owner; variable Serial
    variable Deadline; variable Direct; variable Previous; variable DoubleEnabled; variable Interval
    if {$Busy || ![Supports $id]} {return}
    set ::QuickPick::Held 0
    if {$Tool eq $id} {
        if {!$DoubleEnabled || !$::PartPreview::Registered || $Deadline eq "" || ![Validate $Serial]} {Cancel; return}
        StopTimer Deadline; StopTimer Pending
        set ::QuickPick::Awaiting 0
        set Direct {}; set Repeat 1
        if {[catch {Selection} Previous]} {Cancel; return}
        Notify
        return
    }
    set switching [expr {$Tool ne ""}]
    Cancel
    set page [Page]
    if {$page eq "" || [catch {Selection} selection]} {return}
    set immediate [expr {!$switching && [llength $selection] && [Eligible $id]}]
    if {!$immediate && !$::PartPreview::Registered} {
        ::OrCADQuickTools::Log "\u672A\u6536\u5230\u7ED8\u56FE\u533A\u4E8B\u4EF6\uFF0C\u8BF7\u5148\u9009\u4E2D\u76EE\u6807\u518D\u70B9\u5DE5\u5177\u56FE\u6807\u3002"
        return
    }
    # A pending reference copy must not consume this gesture. Its accumulated
    # list stays intact. Picking has priority until it exits.
    ClearTail
    ::ReferenceCopy::CancelPending
    if {$::PartPreview::Pending ne ""} {after cancel $::PartPreview::Pending; set ::PartPreview::Pending ""}
    incr Serial
    set Owner $page; set Tool $id; set Previous $selection; set Repeat 0
    if {$immediate} {
        if {!$DoubleEnabled} {Dispatch $Serial $selection; return}
        set Direct $selection
    }
    if {!$immediate} {Notify} else {catch {::QuickPalette::RefreshModes}}
    WatchPage $Serial
    if {$Tool eq ""} {return}
    StartEscape
    if {$DoubleEnabled} {
        if {$::QuickPick::Pipe ne ""} {
            set ::QuickPick::Awaiting 1
            set Deadline [after 2500 [list ::QuickPick::Timeout $Serial]]
        } else {
            set Deadline [after $Interval [list ::QuickPick::Expire $Serial]]
        }
    }
}

# Some releases deliver the other half of a box gesture after idle.
# Keep it out of preview and the clipboard even when a one-shot just ended.
proc ::QuickPick::ClearTail {} {
    variable Tail
    StopTimer TailTimer
    set Tail {}
}
proc ::QuickPick::ConsumeTail {command} {
    variable Tail
    if {![llength $Tail]} {return 0}
    if {$command eq "OnLButtonDown"} {ClearTail; return 0}
    if {$command ne "OnLButtonUp" && $command ne "SelectBlock"} {return 0}
    foreach {page objects} $Tail break
    if {[Page] ne $page || [catch {Selection} now] || $now ne $objects} {ClearTail; return 0}
    return 1
}

# Observe the existing Capture command-completion stream. Never write inside
# the native mouse callback. Some hosts only send the release, others send
# both SelectBlock and OnLButtonUp. Both describe one final selection.
proc ::QuickPick::OnCommand {command} {
    variable Tool; variable Busy; variable Serial; variable Pending; variable Direct
    if {$Tool eq "" || $Busy} {return}
    if {![Validate $Serial]} {return}
    switch -- $command {
        Escape - OnEscape - OnCancel - Cancel - OnCancelMode {Cancel; return}
        OnLButtonDown - OnLButtonUp - SelectBlock {
            if {$Direct ne "" || $::QuickPick::Held} {Cancel; return}
            StopTimer Deadline
            set ::QuickPick::Awaiting 0
            StopTimer Pending
            if {[catch {Selection} now]} {Cancel; return}
            if {$command eq "OnLButtonDown"} {set ::QuickPick::Down $now; return}
            set Pending [after idle [list ::QuickPick::Flush $Serial $now]]
        }
    }
}
proc ::QuickPick::Flush {serial expected} {
    variable Pending; variable Previous; variable Tool
    if {![Validate $serial]} {return}
    set Pending ""
    if {[catch {Selection} now]} {Cancel; return}
    if {$expected ne $now} {Cancel; return}
    set pressed $::QuickPick::Down
    set ::QuickPick::Down {}
    if {$now eq $Previous} {return}
    set old $Previous
    set Previous $now
    if {![llength $now]} {return}
    if {![Eligible $Tool]} {::OrCADQuickTools::Log [Guide $Tool]; return}
    # A retained or partially deselected group is not a new target. In
    # particular a Ctrl-click must not toggle earlier connectors a second time.
    # Some Capture builds select a single object on button-down. Retained
    # multi-selection, however, may be a Ctrl-click or a deselection.
    if {[llength $pressed] > 1 || $pressed ne $now} {set old [concat $old $pressed]}
    foreach o $old {set held($o) 1}
    foreach o $now {
        if {[info exists held($o)]} {
            ::OrCADQuickTools::Log "\u9009\u533A\u4E2D\u8FD8\u6709\u4E0A\u6B21\u7684\u5BF9\u8C61\uFF0C\u8BF7\u5148\u70B9\u7A7A\u767D\u5904\uFF0C\u518D\u91CD\u65B0\u9009\u62E9\u3002"
            return
        }
    }
    ClearTail
    set ::QuickPick::Tail [list [Page] $now]
    set ::QuickPick::TailTimer [after 200 ::QuickPick::ClearTail]
    Dispatch $serial $now
}
proc ::QuickPick::Dispatch {serial expected} {
    variable Tool; variable Repeat; variable Busy; variable Previous; variable Serial
    if {$Busy || ![Validate $serial]} {return}
    if {![llength $expected] || [catch {Selection} now] || $now ne $expected || ![Eligible $Tool]} {
        Cancel
        return
    }
    set callback [lindex $::QuickToolbar::Button($Tool) 3]
    if {!$Repeat} {Cancel}
    # Block nested commands (export dialog, redraw, connector replacement)
    # until the current native action has unwound.
    set Busy 1
    set failed [catch {::QuickToolsHelp::Invoke $callback} reason]
    set Busy 0
    if {$failed} {
        Cancel
        ::OrCADQuickTools::Log "\u5DE5\u5177\u680F\u64CD\u4F5C\u5931\u8D25\u3002$reason"
    } elseif {$Serial == $serial && [Validate $serial]} {
        if {[catch {Selection} Previous]} {Cancel}
    }
}
# END MODULE: 16 TOOLBAR TARGET PICKING AND CONTINUOUS MODE

# ============================================================================
# BEGIN MODULE: 17 VIRTUAL RESULTS TABLE
# Development source: src/OrCADQuickTable.tcl
# ============================================================================
# Shared classic Tk controls. Only visible rows are painted; no native object
# pointers or event scripts from a spreadsheet are attached to the widgets.
namespace eval ::QuickTable {
    variable data
    variable face {{Microsoft YaHei UI} 10}
    variable bold {{Microsoft YaHei UI} 10 bold}
}
proc ::QuickTable::Min {a b} {expr {$a < $b ? $a : $b}}
proc ::QuickTable::Max {a b} {expr {$a > $b ? $a : $b}}
proc ::QuickTable::Button {w text command {primary 0}} {
    variable face
    set bg #eaf1fa; set fg #144575
    if {$primary} {set bg #155ea6; set fg white}
    button $w -text $text -font $face -command $command -fg $fg -bg $bg -activebackground #196ab9 \
        -activeforeground white -disabledforeground #8496a8 -padx 10 -pady 5 -bd 0 -relief flat \
        -highlightthickness 1 -highlightbackground $bg -highlightcolor #f09c32 -cursor hand2
    return $w
}
proc ::QuickTable::Label {w text {boldText 0}} {
    variable face; variable bold
    set font $face
    if {$boldText} {set font $bold}
    label $w -text $text -anchor w -background white -foreground #17334f -font $font
    return $w
}
proc ::QuickTable::Clean {value} {
    regsub -all {[\x00-\x1f\x7f]+} $value { } value
    return [string trim $value]
}
proc ::QuickTable::Window {w title} {
    ::QuickPalette::EnsureTk
    if {[winfo exists $w]} {destroy $w}
    toplevel $w -bg white
    wm withdraw $w
    bind $w <Destroy> [list ::QuickTable::Forget %W $w]
    wm title $w $title
    wm protocol $w WM_DELETE_WINDOW [list destroy $w]
    bind $w <Escape> [list destroy $w]
    frame $w.top -bg white -padx 14 -pady 9
    frame $w.bar -bg #eff4f9 -padx 10 -pady 8
    label $w.status -text "" -anchor w -justify left -bg white -fg #185480 -font $::QuickTable::face \
        -padx 12 -pady 5 -width 1
    pack $w.top -side top -fill x
    pack $w.bar -side bottom -fill x
    pack $w.status -side bottom -fill x
    bind $w.status <Configure> {if {%w > 60} {%W configure -wraplength [expr {%w-28}]}}
}
proc ::QuickTable::Show {w width height {where right} {modal 0} {kind navigator}} {
    set area [::QuickDialogs::Area $w]
    foreach {l t r b} $area break
    set line [font metrics $::QuickTable::face -linespace]
    set em [font measure $::QuickTable::face 0]
    update idletasks
    set sx [expr {$r-$l-30}]
    set sy [expr {$b-$t-3*$line-10}]
    set minx [Min $sx [expr {[Max [winfo reqwidth $w.top] [winfo reqwidth $w.bar]]+12}]]
    set miny [Min $sy [expr {[winfo reqheight $w.top]+[winfo reqheight $w.bar]+8*$line}]]
    set dx [Min $sx [Max $minx [expr {$width*$em}]]]
    if {$height eq "requested"} {
        set dy [winfo reqheight $w]
    } else {
        set dy [expr {$height*$line}]
    }
    set dy [Min $sy [Max $miny $dy]]
    set x [expr {$l+($r-$l-$dx)/2}]
    set y [expr {$t+($b-$t-$dy)/2-$line}]
    if {$where eq "right"} {
        set x [Max $l [expr {$r-$dx-3*$em}]]
        set y [Max $t [expr {$b-$dy-4*$line}]]
    }
    wm minsize $w $minx $miny
    wm geometry $w [format "%dx%d+%d+%d" $dx $dy $x $y]
    Reveal $w $modal $kind
}
proc ::QuickTable::Reveal {w modal {kind navigator}} {
    # The native helper validates the final Tk frame and its mapped title.
    wm deiconify $w
    if {!$modal && [llength [info commands ::GetActivePage]]} {
        catch {::NetNavigator::Attach $w ::QuickTable::data($w,owned) $kind}
    }
    raise $w
}
proc ::QuickTable::KeepVisible {w} {
    variable data
    if {[llength [info commands ::winfo]] && [winfo exists $w] &&
        (![info exists data($w,owned)] || !$data($w,owned))} {
        after idle [list ::QuickTable::RaiseIfUnowned $w [winfo id $w]]
    }
}
proc ::QuickTable::RaiseIfUnowned {w id} {
    variable data
    # The asynchronous owner check may have finished since the jump.
    if {![info exists data($w,owned)] || !$data($w,owned)} {
        ::NetNavigator::RaiseAfterJump $w $id
    }
}
proc ::QuickTable::Status {w message {failed 0}} {
    if {[winfo exists $w.status]} {
        $w.status configure -text [Clean $message] -fg [expr {$failed ? "#ab391b" : "#185480"}]
    }
}
proc ::QuickTable::Forget {path w} {
    variable data
    if {$path eq $w} {array unset data "$w,*"}
}
# Columns are {heading minimumWidthInDigits [stretchWeight]}.
proc ::QuickTable::Create {w columns activate {select ""}} {
    variable data; variable face
    frame $w -bg white
    set data($w,cols) $columns
    set data($w,rows) {}; set data($w,at) -1; set data($w,top) 0
    set data($w,open) $activate; set data($w,select) $select
    set data($w,line) [expr {[font metrics $face -linespace]+10}]
    set data($w,em) [font measure $face 0]
    canvas $w.head -height $data($w,line) -highlightthickness 0 -bd 0 -bg #eaf1f8
    canvas $w.body -width 1 -height 1 -highlightthickness 0 -bd 0 -takefocus 1 -bg white \
        -xscrollcommand [list $w.x set]
    scrollbar $w.y -command [list ::QuickTable::Scroll $w]
    scrollbar $w.x -orient horizontal -command [list ::QuickTable::Side $w]
    grid $w.head -row 0 -column 0 -sticky ew
    grid $w.body -row 1 -column 0 -sticky news
    grid $w.y -row 1 -column 1 -sticky ns
    grid $w.x -row 2 -column 0 -sticky ew
    grid rowconfigure $w 1 -weight 1
    grid columnconfigure $w 0 -weight 1
    bind $w <Destroy> [list ::QuickTable::Forget %W $w]
    bind $w.body <Configure> [list ::QuickTable::Draw $w]
    bind $w.body <Button-1> [list ::QuickTable::Click $w %y 0]
    bind $w.body <Double-Button-1> [list ::QuickTable::Click $w %y 1]
    bind $w.body <MouseWheel> [list ::QuickTable::Wheel $w %D]
    foreach {key step} {Down 1 Up -1 Next +page Prior -page Home first End last} {
        bind $w.body <$key> [list ::QuickTable::Move $w $step]
    }
    bind $w.body <Return> [list ::QuickTable::Activate $w]
    bind $w.body <KP_Enter> [list ::QuickTable::Activate $w]
    bind $w.body <Control-c> [list ::QuickTable::Copy $w]
    return $w
}
proc ::QuickTable::Tints {w pairs} {
    variable data
    set data($w,tints) $pairs
}
# Opt in only for the layout editor. The first cell retains its text for
# keyboard copy. Draw the checkmark ourselves so classic Tk needs no icon font.
proc ::QuickTable::CheckColumn {w checked} {
    variable data
    set data($w,checked) $checked
    set data($w,checkWidth) 0
    bind $w.body <Button-1> [list ::QuickTable::CheckClick $w %x %y 0]
    bind $w.body <Double-Button-1> [list ::QuickTable::CheckClick $w %x %y 1]
    bind $w.body <Motion> [list ::QuickTable::CheckCursor $w %x %y]
}
proc ::QuickTable::InCheckColumn {w x} {
    variable data
    set left [$w.body canvasx $x]
    expr {$left >= 0 && $left < $data($w,checkWidth)}
}
proc ::QuickTable::CheckCursor {w x y} {
    variable data
    set i [expr {$data($w,top)+$y/$data($w,line)}]
    set cursor ""
    if {$y >= 0 && $i < [llength $data($w,rows)] && [InCheckColumn $w $x]} {set cursor hand2}
    if {[$w.body cget -cursor] ne $cursor} {$w.body configure -cursor $cursor}
}
proc ::QuickTable::CheckClick {w x y double} {
    variable data
    set i [expr {$data($w,top)+$y/$data($w,line)}]
    if {$y < 0 || $i >= [llength $data($w,rows)]} {return}
    focus $w.body
    set box [InCheckColumn $w $x]
    if {$double} {
        # Tk sends the first press before the double-click. Never toggle a
        # checkbox twice or activate a different row if the viewport moved.
        if {!$box && $i == $data($w,at) && [info exists data($w,textPress)] && $data($w,textPress) == $i} {
            Activate $w
        }
        set data($w,textPress) -1
        return
    }
    set data($w,textPress) [expr {$box ? -1 : $i}]
    # The last row may be clipped. Revealing it on the first mouse press
    # would put the next row under the pointer before the second press.
    set data($w,at) $i
    if {$box} {Activate $w} else {Draw $w}
}
proc ::QuickTable::SetCheckRows {w rows at} {
    variable data
    set data($w,rows) $rows
    set offset [expr {($at-$data($w,top))*$data($w,line)}]
    if {$at == $data($w,at) && $offset >= 0 && $offset < [winfo height $w.body]} {
        Draw $w
    } else {
        # Keyboard moves and reordering still reveal the destination row.
        Select $w $at
    }
}
proc ::QuickTable::DrawCheck {c x y line checked} {
    set r [Max 5 [expr {$line/4}]]
    if {$checked} {
        set bg #1565ad; set edge #1565ad
    } else {
        set bg white; set edge #71859c
    }
    $c create rectangle [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] \
        -fill $bg -outline $edge -width [Max 1 [expr {$r/6}]] -tags checkbox
    if {$checked} {
        $c create line [expr {$x-2*$r/3}] $y [expr {$x-$r/5}] [expr {$y+$r/2}] \
            [expr {$x+2*$r/3}] [expr {$y-$r/2}] -width [Max 2 [expr {$r/4}]] \
            -fill white -capstyle round -joinstyle round -tags checkmark
    }
}
proc ::QuickTable::Page {w} {
    variable data
    return [Max 1 [expr {[winfo height $w.body]/$data($w,line)}]]
}
proc ::QuickTable::Index {w} {variable data; return $data($w,at)}
proc ::QuickTable::SetRows {w rows {start 0}} {
    variable data
    set data($w,rows) $rows
    set data($w,top) 0; set data($w,at) -1
    if {[llength $rows]} {Select $w $start} else {Draw $w}
}
proc ::QuickTable::Select {w i} {
    variable data
    set n [llength $data($w,rows)]
    if {!$n} {return}
    set i [Max 0 [Min $i [expr {$n-1}]]]
    set data($w,at) $i
    set data($w,top) [Min $i [Max $data($w,top) [expr {$i-[Page $w]+1}]]]
    Draw $w
    if {$data($w,select) ne ""} {uplevel #0 [linsert $data($w,select) end $i]}
}
proc ::QuickTable::Activate {w} {
    variable data
    if {$data($w,at) >= 0 && $data($w,open) ne ""} {uplevel #0 [linsert $data($w,open) end $data($w,at)]}
}
proc ::QuickTable::Click {w y open} {
    variable data
    focus $w.body
    set i [expr {$data($w,top)+$y/$data($w,line)}]
    if {$y < 0 || $i >= [llength $data($w,rows)]} {return}
    # The first click already painted the row. Avoid clearing both canvases
    # again on activation, but preserve existing selection callbacks.
    if {$i != $data($w,at) || $data($w,select) ne ""} {Select $w $i}
    if {$open} {Activate $w}
}
proc ::QuickTable::Move {w step {open 0}} {
    variable data
    set i $data($w,at)
    switch -- $step {
        first {set i 0}
        last {set i [llength $data($w,rows)]}
        +page {incr i [Page $w]}
        -page {incr i -[Page $w]}
        default {incr i $step}
    }
    Select $w $i
    if {$open} {Activate $w}
}
proc ::QuickTable::Wheel {w delta} {Scroll $w scroll [expr {$delta>0 ? -3 : 3}] units}
proc ::QuickTable::Scroll {w how amount {units units}} {
    variable data
    if {$how eq "moveto"} {
        set data($w,top) [expr {int(round([llength $data($w,rows)]*$amount))}]
    } else {
        incr data($w,top) [expr {$amount * ($units eq "pages" ? [Page $w] : 1)}]
    }
    Draw $w
}
proc ::QuickTable::Side {w args} {
    foreach c [list $w.head $w.body] {eval [linsert $args 0 $c xview]}
}
proc ::QuickTable::Copy {w} {
    variable data
    if {$data($w,at) < 0} {return}
    set line {}
    foreach v [lindex $data($w,rows) $data($w,at)] {lappend line [Clean $v]}
    set owner [winfo toplevel $w]
    if {[catch {::ReferenceCopy::CopyText [join $line "\t"]} reason]} {
        Status $owner $reason 1
    } else {Status $owner "\u5DF2\u590D\u5236\u5F53\u524D\u884C\u3002"}
}
proc ::QuickTable::Fit {text pixels} {
    variable face
    set text [Clean $text]
    if {[font measure $face $text] <= $pixels} {return $text}
    set lo 0; set hi [string length $text]
    while {$lo < $hi} {
        set mid [expr {($lo+$hi)/2}]
        if {[font measure $face "[string range $text 0 $mid]\u2026"] <= $pixels} {
            set lo [expr {$mid+1}]
        } else {set hi $mid}
    }
    return "[string range $text 0 [expr {$lo-1}]]\u2026"
}
proc ::QuickTable::Draw {w} {
    variable data; variable face; variable bold
    if {![winfo exists $w.body] || ![info exists data($w,rows)]} {return}
    set n [llength $data($w,rows)]; set line $data($w,line)
    if {[info exists data($w,tints)]} {array set tints $data($w,tints)}
    set page [Page $w]; set width [winfo width $w.body]
    set checks [info exists data($w,checked)]
    set top [Max 0 [Min [expr {$n-$page}] $data($w,top)]]
    set data($w,top) $top
    $w.head delete all; $w.body delete all
    if {$n} {
        $w.y set [expr {double($top)/$n}] [Min 1.0 [expr {double($top+$page)/$n}]]
    } else {$w.y set 0 1}
    set used 0; set total 0
    foreach col $data($w,cols) {
        incr used [expr {[lindex $col 1]*$data($w,em)}]
        if {[llength $col]>2} {incr total [lindex $col 2]}
    }
    set left 0; set spans {}
    foreach col $data($w,cols) {
        set span [expr {[lindex $col 1]*$data($w,em)}]
        if {$total && [llength $col]>2} {incr span [expr {[Max 0 [expr {$width-$used}]]*[lindex $col 2]/$total}]}
        lappend spans $span
        if {$checks && !$left} {
            set data($w,checkWidth) $span
            $w.head create text [expr {$span/2}] [expr {$line/2}] -text [lindex $col 0] -font $bold -fill #34506c
        } else {
            $w.head create text [expr {$left+9}] [expr {$line/2}] -anchor w -text [Fit [lindex $col 0] [expr {$span-16}]] -font $bold -fill #34506c
        }
        incr left $span
    }
    foreach c [list $w.head $w.body] {$c configure -scrollregion [list 0 0 [expr {[Max $width $left]}] 1]}
    if {$left > $width} {grid $w.x} else {grid remove $w.x}
    if {!$n} {
        $w.body create text [expr {$width/2}] [expr {[Max $line [expr {[winfo height $w.body]/2}]]}] \
            -anchor center -text "\u6682\u65E0\u7ED3\u679C" -font $face -fill #657e98
    }
    for {set i $top} {$i<$n && $i<=$top+$page} {incr i} {
        set y [expr {($i-$top)*$line}]; set x 0
        set selected [expr {$i == $data($w,at)}]
        set color [expr {$selected ? "#dbeeff" : ($i%2 ? "#f6f9fc" : "#ffffff")}]
        $w.body create rectangle 0 $y [expr {[Max $width $left]}] [expr {$y+$line}] -outline "" -fill $color
        if {$selected} {$w.body create rectangle 0 $y 3 [expr {$y+$line}] -outline "" -fill #1565ad}
        foreach span $spans v [lindex $data($w,rows) $i] {
            if {$span eq ""} {break}
            if {$checks && !$x} {
                DrawCheck $w.body [expr {$span/2}] [expr {$y+$line/2}] $line [expr {$v eq $data($w,checked)}]
                incr x $span
                continue
            }
            set color [expr {$selected ? "#0a477c" : "#153451"}]
            if {!$x && [info exists tints($v)]} {set color $tints($v)}
            $w.body create text [expr {$x+9}] [expr {$y+$line/2}] -anchor w -text [Fit $v [expr {$span-16}]] \
                -font $face -fill $color
            incr x $span
        }
    }
}
# END MODULE: 17 VIRTUAL RESULTS TABLE

# ============================================================================
# BEGIN MODULE: 18 REFERENCE LOCATOR AND SIMILAR PARTS
# Development source: src/OrCADPartFinder.tcl
# ============================================================================
# Look up only placed instances. Windows store scalar snapshots, never live
# Capture objects. A design handle is an opaque comparison token only.
namespace eval ::QuickParts {
    variable w .oqtParts
    variable mode locate
    variable scope all
    variable results {}
    variable missing {}
    variable conditions {}
    variable designKey {}
    variable seed {}
    variable chosen
    variable busy 0
    variable hidden 0
    variable lastInput ""
    variable lastKeys {}
    variable lastEdit {}
}
proc ::QuickParts::Enabler {args} {
    return [expr {![catch {IsSchematicViewActive} active] && $active}]
}
proc ::QuickParts::SimilarEnabler {args} {
    return [expr {![catch {::PartPreview::Identity} selection] && [llength $selection] == 3}]
}
proc ::QuickParts::Parse {text} {
    # Exact names. Keep leading zeroes, punctuation and multi-unit suffixes.
    if {[string length $text] > 1048576} {error "\u8F93\u5165\u8FC7\u957F\uFF0C\u8BF7\u5206\u6279\u7C98\u8D34\u4F4D\u53F7\u3002"}
    regsub -all {[\s,;\uFF0C\uFF1B\u3001\u00a0\u3000]+} $text " " text
    set keys {}
    foreach token [split $text " "] {
        set token [string trim $token "\"\ufeff"]
        if {$token eq ""} {continue}
        set key [string toupper $token]
        if {[info exists seen($key)]} {continue}
        set seen($key) 1
        lappend keys $key
    }
    if {![llength $keys]} {error "\u8BF7\u7C98\u8D34\u81F3\u5C11\u4E00\u4E2A\u4F4D\u53F7\uFF0C\u4F8B\u5982 R101, R102, C205\u3002"}
    return $keys
}
proc ::QuickParts::PageKey {page} {
    set key [list [::QuickToolsDbo::String [$page GetOwner] GetName] [::QuickToolsDbo::String $page GetName]]
    if {[lindex $key 0] eq "" || [lindex $key 1] eq ""} {error "\u65E0\u6CD5\u786E\u8BA4\u539F\u7406\u56FE\u548C\u9875\u540D\u3002"}
    return $key
}
proc ::QuickParts::Current {{expected {}}} {
    if {(![llength $expected] && ![Enabler]) || [::QuickToolsDbo::Null [set page [GetActivePage]]]} {
        error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u9762\u3002"
    }
    set lib [$page GetContainingLib]
    if {[::QuickToolsDbo::Null $lib]} {error "\u65E0\u6CD5\u8BC6\u522B\u5F53\u524D\u8BBE\u8BA1\u3002"}
    set name ""
    catch {set name [::QuickToolsDbo::String $lib GetName]}
    set key [list $lib $name]
    if {[llength $expected] && $key ne $expected} {error "\u6D3B\u52A8\u8BBE\u8BA1\u5DF2\u5207\u6362\uFF0C\u8BF7\u91CD\u65B0\u6253\u5F00\u6B64\u5DE5\u5177\u3002"}
    return [list $key $page]
}
proc ::QuickParts::Design {page} {
    set design [$page GetContainingLib]
    if {[llength [info commands ::DboLibToDboDesign]]} {set design [DboLibToDboDesign $design]}
    if {[::QuickToolsDbo::Null $design] || [catch {$design DesignHasReusedSchematics} reused]} {
        error "\u65E0\u6CD5\u6838\u5B9E\u539F\u7406\u56FE\u7684\u5C42\u6B21\u590D\u7528\u60C5\u51B5\uFF0C\u5DF2\u505C\u6B62\u3002"
    }
    if {$reused} {error "\u68C0\u6D4B\u5230\u5C42\u6B21\u590D\u7528\uFF0C\u540C\u4E00\u9875\u53EF\u80FD\u5BF9\u5E94\u4E0D\u540C\u5B9E\u4F8B\u3002\u5F53\u524D\u4EC5\u652F\u6301\u65E0\u590D\u7528\u7684\u8BBE\u8BA1\u3002"}
    return $design
}
proc ::QuickParts::Pages {page scope} {
    set design [Design $page]
    if {$scope eq "page"} {return [list [list [PageKey $page] $page]]}
    set list {}
    foreach pair [::QuickToolsDbo::SchematicPages $design] {
        set p [lindex $pair 1]
        set key [PageKey $p]
        if {[info exists seen($key)]} {
            if {$seen($key) ne $p} {error "\u539F\u7406\u56FE\u4E2D\u6709\u91CD\u540D\u7684\u9875\u9762\uFF0C\u65E0\u6CD5\u53EF\u9760\u5B9A\u4F4D\u3002"}
            continue
        }
        set seen($key) $p
        lappend list [list $key $p]
    }
    if {![info exists seen([PageKey $page])]} {error "\u6D3B\u52A8\u9875\u672A\u51FA\u73B0\u5728\u8BBE\u8BA1\u4E2D\uFF0C\u8BF7\u5207\u56DE\u539F\u7406\u56FE\u3002"}
    return [lsort -dictionary -index 0 $list]
}
proc ::QuickParts::Parts {page} {
    set placed 13
    if {[info exists ::DboBaseObject_PLACED_INSTANCE]} {set placed $::DboBaseObject_PLACED_INSTANCE}
    set list {}
    foreach part [::QuickToolsDbo::Objects $page NewPartInstsIter NextPartInst delete_DboPagePartInstsIter] {
        if {[DboBaseObject_GetObjectType $part] == $placed} {lappend list $part}
    }
    return $list
}
proc ::QuickParts::Fields {} {
    # The configured preview aliases also work with user-defined attributes.
    # Use AllFields so hiding a preview row does not drop it from finder or BOM.
    set sourceFields [expr {[llength [info commands ::PartPreview::AllFields]] ? [::PartPreview::AllFields] : [::PartPreview::Fields]}]
    set fields {}
    foreach field $sourceFields {
        if {[lindex $field 2] ne "GetReference"} {lappend fields $field}
    }
    lappend fields [list "\u6765\u6E90\u5E93" {{Source Library} {Source Library Name}} GetSourceLibName]
    lappend fields [list "\u5E93\u5668\u4EF6" {{Source Package} {Source Part}} GetSourcePackageName]
    return $fields
}
proc ::QuickParts::Field {part field} {
    foreach {label aliases getter} $field break
    foreach alias $aliases {
        set value [::PartPreview::ReadString $part $alias]
        if {$value ne ""} {return $value}
    }
    if {$getter ne ""} {return [::PartPreview::ReadString $part {} $getter]}
    return ""
}
proc ::QuickParts::SummaryFields {} {
    set value {Value Value GetPartValue}
    set footprint [list "\u5C01\u88C5" {{PCB Footprint} {PCB FOOTPRINT} Footprint} {}]
    foreach field [Fields] {
        if {[lindex $field 2] eq "GetPartValue"} {set value $field}
        foreach alias [lindex $field 1] {
            if {[string equal -nocase $alias "PCB Footprint"]} {set footprint $field}
        }
    }
    return [list $value $footprint]
}
proc ::QuickParts::Matches {part conditions} {
    foreach pair $conditions {
        foreach {field expected} $pair break
        if {($expected eq "" && [lindex $pair 2] ne "allowEmpty") || [Field $part $field] ne $expected} {return 0}
    }
    return 1
}
proc ::QuickParts::Seed {} {
    set identity [::PartPreview::Identity]
    if {[llength $identity]!=3} {error "\u8BF7\u9009\u62E9\u4E00\u4E2A\u5668\u4EF6\u672C\u4F53\u4F5C\u4E3A\u5339\u914D\u6837\u672C\u3002"}
    foreach {page part id} $identity break
    set ref [::PageReferenceFix::GetReference $part]
    set fields {}
    foreach field [Fields] {lappend fields [list $field [Field $part $field]]}
    if {[::PartPreview::Identity] ne $identity} {error "\u6240\u9009\u5668\u4EF6\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u8BD5\u3002"}
    return [list [PageKey $page] $id $ref $fields]
}
proc ::QuickParts::Criteria {} {
    variable chosen; variable seed
    set criteria {}
    set i 0
    foreach pair [lindex $seed 3] {
        if {$chosen($i) && [lindex $pair 1] ne ""} {lappend criteria $pair}
        incr i
    }
    if {![llength $criteria]} {error "\u8BF7\u81F3\u5C11\u52FE\u9009\u4E00\u9879\u6709\u503C\u7684\u5339\u914D\u6761\u4EF6\u3002"}
    return $criteria
}
# Rows are {page-key id reference value footprint}. The same reference can
# legitimately occur on more than one row. A hit never discards other units.
proc ::QuickParts::Collect {token scope keys criteria} {
    if {![llength $criteria] && ![llength $keys]} {error "\u672A\u6307\u5B9A\u4EFB\u4F55\u67E5\u627E\u6761\u4EF6\u3002"}
    foreach {owner page} [Current $token] break
    foreach key $keys {set wanted($key) 1}
    foreach {value footprint} [SummaryFields] break
    set rows {}; set unreadable 0
    foreach pair [Pages $page $scope] {
        foreach {key p} $pair break
        set local {}
        foreach part [Parts $p] {
            set ref [string trim [::PageReferenceFix::GetReference $part]]
            if {$ref eq "" || [string first "?" $ref]>=0} {incr unreadable; continue}
            set upper [string toupper $ref]
            if {[llength $keys] && ![info exists wanted($upper)]} {continue}
            if {![Matches $part $criteria]} {continue}
            set id [::QuickToolsDbo::Read $part GetId]
            set found($upper) 1
            lappend local [list $key $id $ref [Field $part $value] [Field $part $footprint]]
        }
        foreach row [lsort -dictionary -index 2 $local] {lappend rows $row}
    }
    if {[lindex [Current $token] 1] ne $page} {error "\u6D3B\u52A8\u9875\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u67E5\u627E\u3002"}
    set missed {}
    foreach key $keys {if {![info exists found($key)]} {lappend missed $key}}
    return [list $rows $missed $unreadable]
}
proc ::QuickParts::References {rows} {
    set list {}
    foreach row $rows {
        set ref [lindex $row 2]
        set key [string toupper $ref]
        if {![info exists seen($key)]} {lappend list $ref; set seen($key) 1}
    }
    return [lsort -dictionary $list]
}
proc ::QuickParts::Ids {} {
    set ids {}
    foreach object [GetSelectedObjects] {lappend ids [::QuickToolsDbo::Read $object GetId]}
    return [lsort -dictionary $ids]
}
proc ::QuickParts::ApplyIds {ids} {
    UnSelectAll
    foreach id $ids {SelectObjectById $id}
    if {[Ids] ne [lsort -dictionary $ids]} {
        error "Capture \u4EC5\u9009\u4E2D\u4E86\u90E8\u5206\u5BF9\u8C61\uFF0C\u5DF2\u505C\u6B62\u3002"
    }
}
proc ::QuickParts::OnPage {token key} {
    set p [lindex [Current $token] 1]
    if {[PageKey $p] ne $key} {error "Capture \u672A\u6253\u5F00\u9884\u671F\u7684\u76EE\u6807\u9875\u3002"}
    return $p
}
proc ::QuickParts::Recheck {page rows criteria} {
    set ids {}
    foreach row $rows {
        foreach {key id ref} $row break
        if {$id eq "" || [info exists expected($id)] || $key ne [PageKey $page]} {
            error "\u7ED3\u679C\u4E0D\u5C5E\u4E8E\u540C\u4E00\u9875\u6216\u5BF9\u8C61 ID \u4E0D\u660E\u786E\uFF0C\u8BF7\u91CD\u65B0\u67E5\u627E\u3002"
        }
        set expected($id) $ref
        lappend ids $id
    }
    foreach part [Parts $page] {
        set id [::QuickToolsDbo::Read $part GetId]
        if {![info exists expected($id)]} {continue}
        if {[info exists seen($id)] || [string trim [::PageReferenceFix::GetReference $part]] ne $expected($id) ||
            ![Matches $part $criteria]} {error "\u5668\u4EF6\u4F4D\u53F7\u6216\u53C2\u6570\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u67E5\u627E\u3002"}
        set seen($id) 1
    }
    if {[array size seen] != [llength $rows]} {error "\u76EE\u6807\u5668\u4EF6\u5DF2\u79FB\u52A8\u6216\u5220\u9664\uFF0C\u8BF7\u91CD\u65B0\u67E5\u627E\u3002"}
    return $ids
}
proc ::QuickParts::SelectRows {token rows {criteria {}}} {
    if {![llength $rows]} {error "\u6B64\u9875\u6CA1\u6709\u5339\u914D\u7684\u5668\u4EF6\u3002"}
    set key [lindex $rows 0 0]
    set page [lindex [Current $token] 1]
    Design $page
    if {[PageKey $page] ne $key} {
        OPage [lindex $key 0] [lindex $key 1]
        set page [OnPage $token $key]
    }
    set ids [Recheck $page $rows $criteria]
    set old [Ids]
    OnPage $token $key
    ::QuickPick::Interrupt
    ::ReferenceCopy::CancelPending
    if {[catch {
        ApplyIds $ids
        OnPage $token $key
    } message]} {
        if {[catch {OnPage $token $key; ApplyIds $old}]} {append message " \u539F\u9009\u533A\u672A\u80FD\u5B8C\u6574\u6062\u590D\u3002"}
        error $message
    }
    catch {ZoomSelection}
    return "\u5DF2\u5B9A\u4F4D\u5230 [lindex $key 1]\uFF0C\u9009\u4E2D [llength $ids] \u4E2A\u5668\u4EF6\u5355\u5143\u3002"
}

proc ::QuickParts::Report {message {failed 0}} {
    variable w
    ::QuickTable::Status $w $message $failed
    if {$failed} {::OrCADQuickTools::Log "\u5668\u4EF6\u67E5\u627E\u3000$message"}
}
# Only the reference finder starts as a small input panel. Measure the actual
# Tk widgets so the result rows and footer also fit at higher display scales.
proc ::QuickParts::LayoutLocator {{initial 0}} {
    variable w; variable mode; variable results; variable missing; variable hidden
    variable layout
    if {$mode ne "locate"} {return}
    set t $w.top
    set em $::QuickTable::data($w.table,em)
    set line $::QuickTable::data($w.table,line)
    if {$initial} {
        set layout(area) [::QuickDialogs::Area $w]
        set layout(custom) 0
    } elseif {![info exists layout(area)]} {return}
    foreach {left top right bottom} $layout(area) break
    set rows [llength $results]
    if {$rows} {
        pack $t.controls.fold -side left -padx 5
        pack $t.summary -after $t.controls -fill x -pady 2
        if {$rows == 1} {grid remove $w.table.y} else {grid $w.table.y}
        pack $w.table -fill both -expand 1 -padx 10
    } else {
        pack forget $w.table $t.controls.fold $t.summary
        if {$hidden} {
            set hidden 0
            pack $t.input -after $t.caption -fill x -pady 4
            $t.controls.fold configure -text "\u6536\u8D77\u6761\u4EF6"
            focus $t.input.text
        }
    }
    if {$rows || [llength $missing]} {
        if {$rows} {
            pack $w.bar.prev $w.bar.next $w.bar.page -side left -padx 2
            pack $w.bar.copy -side right -padx 2
        } else {
            pack forget $w.bar.prev $w.bar.next $w.bar.page $w.bar.copy
        }
        pack forget $w.bar.missing
        if {[llength $missing]} {pack $w.bar.missing -side right -padx 2}
        pack $w.bar -side bottom -before $w.status -fill x
    } else {
        pack forget $w.bar $t.summary
    }
    update idletasks
    set maxW [expr {$right-$left-30}]
    set maxH [expr {$bottom-$top-3*$line}]
    if {$initial} {
        set controls [::QuickTable::Max [winfo reqwidth $t] [winfo reqwidth $w.bar]]
        set layout(tableW) [expr {20+[winfo reqwidth $w.table.y]}]
        foreach col $::QuickTable::data($w.table,cols) {
            incr layout(tableW) [expr {$em*[lindex $col 1]}]
        }
        set layout(minW) [::QuickTable::Min $maxW [::QuickTable::Max $layout(tableW) [expr {$controls+8}]]]
        set width [::NetNavigator::Clamp [expr {60*$em}] $layout(minW) $maxW]
        set x [::QuickTable::Max $left [expr {$right-$width-10*$em}]]
        set anchor [expr {$bottom-3*$line}]
    } else {
        if {[wm state $w] ne "normal"} {return}
        set width [winfo width $w]
        set oldH [winfo height $w]
        set x [winfo x $w]
        set anchor [expr {[winfo y $w]+$oldH}]
        # Keep a height chosen by dragging the frame for subsequent results.
        if {abs($oldH-$layout(height))>2} {set layout(custom) $oldH}
    }
    set fixed [expr {[winfo reqheight $t]+[winfo reqheight $w.status]}]
    if {$rows || [llength $missing]} {incr fixed [winfo reqheight $w.bar]}
    if {$rows} {
        incr fixed $line
        if {$width < $layout(tableW)} {incr fixed [winfo reqheight $w.table.x]}
    }
    set minH [::QuickTable::Min $maxH [expr {$fixed+($rows ? $line : 0)}]]
    set visible [::QuickTable::Min 6 [expr {($maxH-$fixed)/$line}]]
    set height [expr {$fixed+[::QuickTable::Min $visible $rows]*$line}]
    if {$rows && $layout(custom)} {set height $layout(custom)}
    set height [::NetNavigator::Clamp $height $minH $maxH]
    set y [expr {$anchor-$height}]
    # Don't pull a manually moved window back from another monitor.
    if {$x >= $left && $x < $right && $anchor >= $top && $anchor <= $bottom} {
        set y [::QuickTable::Max $top $y]
    }
    set layout(height) $height
    wm minsize $w $layout(minW) $minH
    wm geometry $w [format "%dx%d+%d+%d" $width $height $x $y]
}
proc ::QuickParts::Fold {{hide auto}} {
    variable w; variable hidden; variable mode
    if {$hide eq "auto"} {set hide [expr {!$hidden}]}
    set hidden $hide
    set t $w.top
    set field $t.input
    if {$mode eq "similar"} {set field $t.fields}
    if {$hide} {
        pack forget $field
        $t.controls.fold configure -text "\u5C55\u5F00\u6761\u4EF6"
        focus $w.table.body
    } else {
        pack $field -after $t.caption -fill x -pady 4
        $t.controls.fold configure -text "\u6536\u8D77\u6761\u4EF6"
        if {$mode eq "locate"} {focus $field.text}
    }
    LayoutLocator
}
proc ::QuickParts::Reset {} {
    variable w; variable results; variable missing; variable conditions
    variable lastInput; variable lastKeys; variable busy; variable layout
    set results {}; set missing {}; set conditions {}
    set lastInput ""; set lastKeys {}
    ::QuickTable::SetRows $w.table {}
    $w.top.summary configure -text "\u53CC\u51FB\u6216\u6309\u56DE\u8F66\u5B9A\u4F4D\uFF0CCtrl+C \u590D\u5236\u5F53\u524D\u884C\u3002"
    foreach b [winfo children $w.bar] {$b configure -state disabled}
    if {[winfo exists $w.top.miss]} {pack forget $w.top.miss}
    # Search also resets the data. Wait for its final row count before resizing.
    if {!$busy && [info exists layout(hint)]} {
        Report $layout(hint)
        LayoutLocator
    }
}
# Compare the same ordered, deduplicated keys used by Collect. In particular,
# a line break after Return must not invalidate a double-click or a copy.
proc ::QuickParts::InputCurrent {} {
    variable mode; variable w; variable lastInput; variable lastKeys
    if {$mode ne "locate"} {return 1}
    if {![llength $lastKeys]} {return 0}
    set text [$w.top.input.text get 1.0 end-1c]
    if {$text eq $lastInput} {return 1}
    if {[catch {Parse $text} keys] || $keys ne $lastKeys} {return 0}
    set lastInput $text
    return 1
}
proc ::QuickParts::Search {} {
    variable w; variable mode; variable scope; variable busy
    variable results; variable missing; variable conditions; variable designKey
    variable lastInput; variable lastKeys
    if {$busy} {return}
    set busy 1
    set failed [catch {
        Reset
        set keys {}
        if {$mode eq "similar"} {
            set conditions [Criteria]
        } else {
            set lastInput [$w.top.input.text get 1.0 end-1c]
            set keys [Parse $lastInput]
            set lastKeys $keys
        }
        Report "\u6B63\u5728\u8BFB\u53D6\u5668\u4EF6\uFF0C\u8BF7\u7A0D\u5019\u2026"
        $w configure -cursor watch
        update idletasks
        foreach {results missing skipped} [Collect $designKey $scope $keys $conditions] break
        set cells {}; set here {}; set first 0
        set active [PageKey [lindex [Current $designKey] 1]]
        foreach row $results {
            foreach {key id ref value footprint} $row break
            if {$key eq $active} {
                if {![llength $here]} {set first [llength $cells]}
                lappend here $row
            }
            set pages($key) 1
            lappend cells [list $ref [lindex $key 1] $value $footprint [lindex $key 0]]
        }
        ::QuickTable::SetRows $w.table $cells $first
        set summary "\u5339\u914D [llength [References $results]] \u4E2A\u4F4D\u53F7 \u00B7 [llength $cells] \u4E2A\u5355\u5143 \u00B7 [array size pages] \u9875"
        if {[llength $missing]} {
            append summary " \u00B7 \u672A\u627E\u5230 [llength $missing] \u4E2A"
            set hint "\u672A\u627E\u5230\u3000[join [lrange $missing 0 6] {, }]"
            if {[llength $missing]>7} {append hint " \u2026"}
            $w.top.miss configure -text $hint
            pack $w.top.miss -fill x
            $w.bar.missing configure -state normal
        }
        if {$skipped} {append summary " \u00B7 \u8DF3\u8FC7 $skipped \u4E2A\u65E0\u4F4D\u53F7\u5355\u5143"}
        $w.top.summary configure -text $summary
        ::OrCADQuickTools::Log "\u5668\u4EF6\u67E5\u627E\u3000$summary"
        if {[llength $cells]} {
            foreach b {prev next page copy} {$w.bar.$b configure -state normal}
        }
        update idletasks
        if {$mode eq "similar" && [::QuickTable::Page $w.table] < 5 && [llength $cells]} {Fold 1}
        if {[llength $here]} {
            Report [SelectRows $designKey $here $conditions]
        } elseif {[llength $cells]} {
            Report "\u5F53\u524D\u9875\u6CA1\u6709\u5339\u914D\u9879\u3002\u53CC\u51FB\u7ED3\u679C\u8DF3\u8F6C\uFF0C\u6216\u9009\u4E2D\u4E00\u884C\u540E\u70B9\u51FB\u300C\u9009\u4E2D\u8BE5\u9875\u300D\u3002"
        } else {Report "\u672A\u627E\u5230\u5339\u914D\u7684\u5668\u4EF6\uFF0C\u539F\u9009\u533A\u5DF2\u4FDD\u7559\u3002"}
    } reason]
    set busy 0
    if {[winfo exists $w]} {
        $w configure -cursor ""
        ::QuickTable::KeepVisible $w
        if {$failed} {Report $reason 1}
        LayoutLocator
    }
}
proc ::QuickParts::Jump {i {whole 0}} {
    variable w; variable results; variable conditions; variable designKey; variable busy
    if {$busy || $i<0 || $i >= [llength $results]} {return}
    if {![InputCurrent]} {
        Reset
        Report "\u8F93\u5165\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u67E5\u627E\u3002" 1
        return
    }
    set busy 1
    set row [lindex $results $i]
    if {$whole} {
        set list {}
        foreach item $results {if {[lindex $item 0] eq [lindex $row 0]} {lappend list $item}}
    } else {set list [list $row]}
    set failed [catch {SelectRows $designKey $list $conditions} text]
    set busy 0
    if {[winfo exists $w]} {Report $text $failed; ::QuickTable::KeepVisible $w}
}
proc ::QuickParts::Here {} {variable w; Jump [::QuickTable::Index $w.table] 1}
proc ::QuickParts::Copy {kind} {
    variable results; variable missing
    if {![InputCurrent]} {
        Reset
        Report "\u4F4D\u53F7\u5217\u8868\u5DF2\u4FEE\u6539\uFF0C\u91CD\u65B0\u67E5\u627E\u540E\u518D\u590D\u5236\u3002" 1
        return
    }
    if {$kind eq "missing"} {set list $missing} else {set list [References $results]}
    if {![llength $list]} {return}
    if {[catch {::ReferenceCopy::CopyText [join $list ", "]} reason]} {
        Report $reason 1
    } else {Report "\u5DF2\u590D\u5236 [llength $list] \u4E2A\u4F4D\u53F7\u3002"}
}
proc ::QuickParts::Paste {} {
    variable w
    if {[catch {::clipboard get} text]} {Report "\u526A\u8D34\u677F\u4E2D\u6CA1\u6709\u6587\u672C\uFF0C\u8BF7\u590D\u5236\u4F4D\u53F7\u540E\u91CD\u8BD5\u3002" 1; return}
    if {[string length $text]>1048576} {Report "\u526A\u8D34\u677F\u5185\u5BB9\u8FC7\u957F\uFF0C\u8BF7\u5206\u6279\u7C98\u8D34\u3002" 1; return}
    $w.top.input.text delete 1.0 end
    $w.top.input.text insert 1.0 $text
    focus $w.top.input.text
    Reset
    Report "\u5DF2\u7C98\u8D34\uFF0C\u8BF7\u786E\u8BA4\u8303\u56F4\u540E\u67E5\u627E\u3002"
}
proc ::QuickParts::SamplePane {t} {
    variable seed; variable chosen
    ::QuickTable::Label $t.caption "\u6837\u672C\u3000[lindex $seed 2]    \u00B7    [lindex $seed 0 1]" 1
    pack $t.caption -fill x
    frame $t.fields -bg white
    pack $t.fields -fill x -pady 4
    set i 0; set count 0; set first -1
    set autoFields [SummaryFields]
    foreach pair [lindex $seed 3] {
        foreach {field value} $pair break
        set name [lindex $field 0]
        set chosen($i) [expr {$value ne "" && [lsearch -exact $autoFields $field]>=0}]
        if {$value ne "" && $first==-1} {set first $i}
        incr count $chosen($i)
        set width [expr {[font measure $::QuickTable::face 0]*31}]
        checkbutton $t.fields.c$i -text [::QuickTable::Fit "$name  \u00B7  $value" $width] \
            -variable ::QuickParts::chosen($i) -anchor w -bg white -fg #184772 -activebackground #eaf4ff \
            -highlightthickness 0 -font $::QuickTable::face -command ::QuickParts::Reset
        if {$value eq ""} {$t.fields.c$i configure -state disabled -text "$name  \u00B7  \u672A\u586B\u5199"}
        grid $t.fields.c$i -row [expr {$i/2}] -column [expr {$i%2}] -sticky ew
        incr i
    }
    foreach col {0 1} {grid columnconfigure $t.fields $col -weight 1}
    if {!$count && $first>=0} {set chosen($first) 1}
    return "\u6309\u6837\u672C\u5FEB\u7167\u7CBE\u786E\u5339\u914D\uFF0C\u52FE\u9009\u9879\u987B\u5168\u90E8\u76F8\u540C\u3002\u533A\u5206\u5927\u5C0F\u5199\uFF0C\u7ED3\u679C\u5305\u542B\u6837\u672C\u3002"
}
proc ::QuickParts::FocusInput {} {
    variable w; variable hidden
    if {$hidden} {Fold 0}
    set field $w.top.input.text
    focus $field
    $field mark set insert end-1c
    $field tag add sel 1.0 end-1c
    $field see insert
}
# Embedded Tk may get a key with only %A, or the key and then a second
# control character. Never let the generic Text binding insert that byte.
proc ::QuickParts::EditorKey {field sym char ms} {
    variable lastEdit
    set previous $lastEdit
    set lastEdit {}
    set action $sym
    if {$sym eq "BackSpace" || $sym eq "Delete"} {
        set lastEdit [list $action $ms]
    } elseif {$sym eq "??" || $sym eq "NoSymbol" || $sym eq "" ||
              $char eq "\x08" || $char eq "\x7f" || $char eq "\x06"} {
        switch -- $char {
            "\x08" {set action BackSpace}
            "\x7f" {set action Delete}
            "\x06" {FocusInput; return 1}
            default {return [regexp {^[\x00-\x1f\x7f]$} $char]}
        }
        if {[lindex $previous 0] eq $action && $ms >= [lindex $previous 1] &&
            $ms - [lindex $previous 1] <= 40} {return 1}
    } else {
        # Leave Ctrl+V, undo, navigation and printable characters to Tk.
        return 0
    }
    if {[$field tag nextrange sel 1.0 end] ne ""} {
        $field delete sel.first sel.last
    } elseif {$action eq "BackSpace"} {
        if {[$field compare insert > 1.0]} {$field delete insert-1c insert}
    } elseif {[$field compare insert < end-1c]} {
        $field delete insert insert+1c
    }
    $field see insert
    return 1
}
proc ::QuickParts::InputPane {t} {
    ::QuickTable::Label $t.caption "\u8F93\u5165\u4F4D\u53F7\u3000\u00B7\u3000\u652F\u6301\u4ECE Excel \u7C98\u8D34\uFF0C\u7528\u7A7A\u683C\u3001\u9017\u53F7\u6216\u6362\u884C\u5206\u9694" 1
    pack $t.caption -fill x
    frame $t.input -bg white
    pack $t.input -fill x -pady 4
    pack [::QuickTable::Button $t.input.paste "\u7C98\u8D34" ::QuickParts::Paste] -side right -padx 6
    text $t.input.text -height 2 -width 32 -wrap word -font $::QuickTable::face -padx 6 -pady 3 \
        -bd 0 -highlightthickness 1 -highlightbackground #bdcde0 -highlightcolor #1466ba \
        -yscrollcommand [list $t.input.scroll set] -undo 1
    scrollbar $t.input.scroll -command [list $t.input.text yview]
    pack $t.input.scroll -side right -fill y
    pack $t.input.text -side left -fill both -expand 1
    # Bind only the editor. The result table owns its own Return action.
    foreach key {Return KP_Enter} {
        bind $t.input.text <$key> {::QuickParts::Search; break}
        bind $t.input.text <Control-$key> {::QuickParts::Search; break}
        # Reuse Tk's normal newline behaviour, including selection and undo.
        bind $t.input.text <Shift-$key> "[bind Text <Return>]\nbreak"
    }
    bind $t.input.text <KeyPress> {if {[::QuickParts::EditorKey %W %K %A %t]} {break}}
    # Preserve the standard Windows Shift+Delete cut shortcut.
    bind $t.input.text <Shift-Delete> {event generate %W <<Cut>>; break}
    foreach key {f F a A} {
        bind $t.input.text <Control-$key> {::QuickParts::FocusInput; break}
    }
    return "Enter \u67E5\u627E\uFF0CShift+Enter \u6362\u884C\u3002\u4E5F\u53EF\u6309 Ctrl+Enter \u67E5\u627E\u3002"
}
proc ::QuickParts::Open {kind} {
    variable mode; variable scope; variable designKey; variable seed; variable w; variable busy
    if {$busy} {return}
    ::QuickPick::Interrupt
    foreach {token active} [Current] break
    Design $active
    # Repeating Find in the same design should not discard a pasted list.
    if {$kind eq "locate" && $mode eq "locate" && $designKey eq $token &&
        [winfo exists $w.top.input.text]} {
        if {[wm state $w] ne "normal" && [wm state $w] ne "zoomed"} {wm deiconify $w}
        raise $w
        FocusInput
        return
    }
    set sample {}
    if {$kind eq "similar"} {set sample [Seed]; set title "\u9009\u53D6\u540C\u7C7B\u5668\u4EF6"} else {set title "\u6279\u91CF\u4F4D\u53F7\u5B9A\u4F4D"}
    ::QuickTable::Window $w "$title \u00B7 OrCAD Quick Tools"
    set ::QuickParts::hidden 0
    bind $w <Destroy> +[list ::QuickParts::Released %W]
    set mode $kind; set designKey $token; set seed $sample
    set t $w.top
    if {$mode eq "similar"} {
        set scope page; set hint [SamplePane $t]
    } else {
        set scope all; set hint [InputPane $t]
        bind $w <Control-f> {::QuickParts::FocusInput; break}
        bind $w <Control-F> {::QuickParts::FocusInput; break}
    }
    frame $t.controls -bg white
    pack $t.controls -fill x -pady 3
    foreach {option label} [list page "\u5F53\u524D\u9875" all "\u5168\u8BBE\u8BA1"] {
        radiobutton $t.controls.$option -text $label -variable ::QuickParts::scope -value $option \
            -bg white -fg #1f405e -activebackground #edf5ff -font $::QuickTable::face -command ::QuickParts::Reset
        pack $t.controls.$option -side left -padx 2
    }
    pack [::QuickTable::Button $t.controls.fold "\u6536\u8D77\u6761\u4EF6" ::QuickParts::Fold] -side left -padx 5
    pack [::QuickTable::Button $t.controls.find "\u67E5\u627E\u5E76\u9009\u4E2D\u672C\u9875" ::QuickParts::Search 1] -side right
    pack [::QuickTable::Label $t.summary "" 1] -fill x -pady 3
    ::QuickTable::Label $t.miss ""
    $t.miss configure -fg #ad4e16 -width 1
    if {$mode eq "locate"} {
        set cols [list [list "\u4F4D\u53F7" 8 1] [list "\u9875\u9762" 12 2] [list Value 9 2] [list "\u5C01\u88C5" 8 2] [list "\u539F\u7406\u56FE" 8 1]]
    } else {
        set cols [list [list "\u4F4D\u53F7" 13 1] [list "\u9875\u9762" 19 2] [list Value 15 2] [list "\u5C01\u88C5" 16 2] [list "\u539F\u7406\u56FE" 13 1]]
    }
    ::QuickTable::Create $w.table $cols ::QuickParts::Jump
    if {$mode eq "similar"} {pack $w.table -fill both -expand 1 -padx 12}
    foreach {id title dir} [list prev "\u4E0A\u4E00\u4E2A" -1 next "\u4E0B\u4E00\u4E2A" 1] {
        pack [::QuickTable::Button $w.bar.$id $title [list ::QuickTable::Move $w.table $dir 1]] -side left -padx 2
    }
    pack [::QuickTable::Button $w.bar.page "\u9009\u4E2D\u8BE5\u9875" ::QuickParts::Here] -side left -padx 2
    pack [::QuickTable::Button $w.bar.copy "\u590D\u5236\u5339\u914D\u4F4D\u53F7" [list ::QuickParts::Copy found]] -side right -padx 2
    if {$mode eq "locate"} {
        pack [::QuickTable::Button $w.bar.missing "\u590D\u5236\u672A\u627E\u5230" [list ::QuickParts::Copy missing]] -side right -padx 2
        $t configure -padx 10 -pady 5
        $t.summary configure -width 1
        $w.bar configure -padx 6 -pady 5
        $w.status configure -padx 10 -pady 3
        foreach button [concat [winfo children $w.bar] [list $t.input.paste $t.controls.find $t.controls.fold]] {
            $button configure -padx 6 -pady 2
        }
        set ::QuickTable::data($w.table,line) [expr {[font metrics $::QuickTable::face -linespace]+6}]
        $w.table.head configure -height $::QuickTable::data($w.table,line)
    }
    Reset
    Report $hint
    if {$mode eq "locate"} {
        set ::QuickParts::layout(hint) $hint
        LayoutLocator 1
        ::QuickTable::Reveal $w 0 finder
        focus $t.input.text
    } else {
        ::QuickTable::Show $w 84 34
    }
}
proc ::QuickParts::Released {path} {
    variable w
    if {$path ne $w} {return}
    foreach key {results missing seed lastInput lastKeys lastEdit conditions designKey} {set ::QuickParts::$key {}}
    array unset ::QuickParts::chosen
    array unset ::QuickParts::layout
}
proc ::QuickParts::Launch {kind} {
    if {[catch {Open $kind} reason]} {
        ::OrCADQuickTools::Log "\u5668\u4EF6\u67E5\u627E\u3000$reason"
        catch {tk_messageBox -type ok -icon warning -title "\u5668\u4EF6\u67E5\u627E" -message $reason}
    }
}
proc ::QuickParts::Locate {args} {
    if {$::QuickFindKey::pending ne ""} {
        after cancel $::QuickFindKey::pending
        set ::QuickFindKey::pending ""
    }
    Launch locate
    set ::QuickFindKey::lastNative [clock clicks -milliseconds]
}
proc ::QuickParts::Similar {args} {Launch similar}

# Keep RegisterAction as fallback. The matching helper consumes a focused
# drawing's Ctrl+F before Capture runs Find. Older helpers only observed it.
namespace eval ::QuickFindKey {
    foreach {name initial} {pipe {} lastNative {} pending {} serial 0 relayToolbar 0} {
        if {![info exists $name]} {variable $name $initial}
    }
    unset name initial
}
proc ::QuickFindKey::ToolbarActive {} {
    variable pipe; variable relayToolbar
    return [expr {$pipe ne "" && $relayToolbar}]
}
proc ::QuickFindKey::Host {} {
    return [expr {![info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)] &&
        [llength [info commands ::RegisterAction]] && [llength [info commands ::GetActivePage]] &&
        [llength [info commands ::IsSchematicViewActive]]}]
}
proc ::QuickFindKey::Configured {} {
    foreach row [::OrCADQuickTools::EffectiveActions] {
        if {[lindex $row 4] eq "::QuickParts::Locate"} {return [expr {[lindex $row 1] eq "Ctrl+F"}]}
    }
    return 0
}
proc ::QuickFindKey::Close {} {
    variable pipe; variable pending; variable serial; variable relayToolbar
    incr serial
    set relayToolbar 0
    if {$pending ne ""} {after cancel $pending; set pending ""}
    if {$pipe eq ""} {return}
    set p $pipe; set pipe ""
    catch {fileevent $p readable {}}
    catch {puts $p stop; flush $p}
    catch {close $p}
}
proc ::QuickFindKey::Start {{state ""}} {
    variable pipe; variable serial; variable relayToolbar
    if {![Host]} {return 0}
    set wantFind [Configured]
    set wantToolbar [expr {[llength [info commands ::QuickPalette::RelayDesired]] && [::QuickPalette::RelayDesired]}]
    if {!$wantFind && !$wantToolbar} {Close; return 0}
    Close
    set exe [file join $::OrCADWheel::Directory OrCADWheelZoom.exe]
    if {$state ne ""} {
        set cmd [list | $exe --run [pid] $state]
        if {$wantFind} {lappend cmd --find}
        if {$wantToolbar} {lappend cmd --toolbar}
    } elseif {$wantFind} {
        set cmd [list | $exe --find-only [pid]]
        if {$wantToolbar} {lappend cmd --toolbar}
    } else {
        set cmd [list | $exe --watch-toolbar [pid]]
    }
    if {[catch {
        set pipe [open $cmd r+]
        fconfigure $pipe -blocking 0 -translation auto -encoding ascii -buffering line
        fileevent $pipe readable [list ::QuickFindKey::Read $pipe $serial]
        set relayToolbar $wantToolbar
    } why]} {
        Close
        catch {::QuickToolbar::Trace "Find unavailable: $why" {WARN find unavailable}}
        return 0
    }
    if {$wantToolbar && [llength [info commands ::QuickPalette::StopWatch]]} {
        ::QuickPalette::StopWatch
    }
    return 1
}
proc ::QuickFindKey::Read {p generation} {
    variable pipe; variable serial; variable pending
    if {$p ne $pipe || $serial != $generation} {return}
    if {[catch {gets $p line} n] || ($n < 0 && [eof $p])} {
        Close
        catch {::QuickToolbar::Trace "Find channel closed"}
    } elseif {$n >= 0} {
        if {$line eq "find-priority-ready"} {
            catch {::QuickToolbar::Trace "Find priority ready"}
        } elseif {$line eq "toolbar-watch-ready"} {
            catch {::QuickToolbar::Trace "toolbar watch ready"}
        } elseif {[regexp {^area (-?[0-9]+) (-?[0-9]+) (-?[0-9]+) (-?[0-9]+)$} $line _ l t r b]} {
            if {[llength [info commands ::QuickPalette::Relocate]]} {
                catch {::QuickPalette::Relocate [list $l $t $r $b]}
            }
        } elseif {$line eq "find-unavailable"} {
            catch {::QuickToolbar::Trace "Find priority unavailable, native handling retained" {WARN find priority unavailable}}
        } elseif {[regexp {^find-owned ([1-9][0-9]{9})$} $line _ seconds]} {
            # Already consumed. Do not wait for a native action that cannot arrive.
            Dispatch $generation $seconds 1
        } elseif {$line eq "find-ready"} {
            catch {::QuickToolbar::Trace "Legacy Find relay only; check EXE version" {WARN legacy find helper}}
        } elseif {[regexp {^find ([1-9][0-9]{9})$} $line _ seconds] && $pending eq ""} {
            # Give the native callback priority. A delayed event must never
            # start a second search or take focus back from a typing user.
            set pending [after 45 [list ::QuickFindKey::Dispatch $generation $seconds]]
        }
    }
}
proc ::QuickFindKey::Dispatch {generation seconds {owned 0}} {
    variable serial; variable lastNative; variable pending
    if {$generation != $serial} {return}
    if {$owned && $pending ne ""} {after cancel $pending}
    set pending ""
    set age [expr {[clock seconds]-$seconds}]
    if {$age < 0 || $age > 1 || ![Configured] || ![::QuickParts::Enabler] || $::QuickParts::busy} {
        catch {::QuickToolbar::Trace "Find ignored: stale, disabled, busy or no schematic"}
        return
    }
    if {!$owned && $lastNative ne ""} {
        set elapsed [expr {[clock clicks -milliseconds]-$lastNative}]
        if {$elapsed >= 0 && $elapsed < 350} {return}
    }
    catch {::QuickToolbar::Trace "Find dispatch priority=$owned"}
    ::QuickParts::Launch locate
    set w $::QuickParts::w
    if {[winfo exists $w.top.input.text]} {
        after idle [list ::QuickFindKey::Visible $w [winfo id $w]]
    } else {catch {::QuickToolbar::Trace "Find editor did not open" {ERROR find dialog unavailable}}}
}
proc ::QuickFindKey::Visible {w id} {
    if {[winfo exists $w] && [winfo id $w] eq $id} {
        catch {::QuickToolbar::Trace "Find editor mapped=[winfo ismapped $w]"}
    }
}
# END MODULE: 18 REFERENCE LOCATOR AND SIMILAR PARTS

# ============================================================================
# BEGIN MODULE: 19 READ-ONLY XLSX REPORTS
# Development source: src/OrCADQuickReports.tcl
# ============================================================================
# Tabular reports use the same deterministic ZIP writer, without interpreting
# cell values as numbers, formulae or hyperlinks. Limit reports to A..Z.
namespace eval ::QuickReports {}
proc ::QuickReports::Xml {title headings rows} {
    set n [llength $headings]
    if {$n < 1 || $n>26 || [llength $rows] > 1048574} {error "\u62A5\u8868\u5C3A\u5BF8\u8D85\u51FA\u652F\u6301\u8303\u56F4\u3002"}
    set letters ABCDEFGHIJKLMNOPQRSTUVWXYZ
    set right [string index $letters [expr {$n-1}]]
    set bottom [expr {2+[llength $rows]}]
    set cell ::OrCADQuickTools::PinNetXlsx::InlineCell
    set xml {<?xml version="1.0" encoding="UTF-8" standalone="yes"?>}
    append xml {<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">}
    append xml "<dimension ref=\"A1:$right$bottom\"/>"
    append xml {<sheetViews><sheetView showGridLines="0" workbookViewId="0"><pane ySplit="2" topLeftCell="A3" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>}
    set col 0
    foreach heading $headings {
        incr col
        set width [expr {$col==$n ? 54 : ($col==2 ? 30 : 21)}]
        append xml "<col min=\"$col\" max=\"$col\" width=\"$width\" customWidth=\"1\"/>"
    }
    append xml {</cols><sheetData><row r="1" ht="24" customHeight="1">} [$cell A1 $title 1] {</row>}
    set i 1
    foreach row [linsert $rows 0 $headings] {
        incr i
        if {[llength $row]!=$n} {error "\u62A5\u8868\u7B2C $i \u884C\u5217\u6570\u4E0D\u5339\u914D\u3002"}
        set style [expr {$i==2 ? 4 : ($i%2 ? 5 : 7)}]
        append xml "<row r=\"$i\" ht=\"19\" customHeight=\"1\">"
        set col 0
        foreach v $row {
            if {[string length $v] > 32767} {error "\u7B2C $i \u884C\u6587\u672C\u8FC7\u957F\uFF0C\u8BF7\u68C0\u67E5\u6570\u636E\u3002"}
            append xml [$cell [string index $letters $col]$i [::QuickTable::Clean $v] $style]
            incr col
        }
        append xml "</row>"
    }
    append xml "</sheetData><autoFilter ref=\"A2:$right$bottom\"/>"
    if {$n>1} {append xml "<mergeCells count=\"1\"><mergeCell ref=\"A1:[set right]1\"/></mergeCells>"}
    append xml "</worksheet>"
    return $xml
}
proc ::QuickReports::Workbook {path title headings rows} {
    if {![string equal -nocase [file extension $path] ".xlsx"]} {error "\u62A5\u8868\u6587\u4EF6\u540D\u987B\u4EE5 .xlsx \u7ED3\u5C3E\u3002"}
    return [::OrCADQuickTools::PinNetXlsx::WriteSheet $path [Xml $title $headings $rows] $title Report]
}
proc ::QuickReports::Save {w prefix title headings rows {protected ""}} {
    set path [tk_getSaveFile -parent $w -title "\u5BFC\u51FA $title" -defaultextension .xlsx \
        -filetypes {{{Excel Workbook} {.xlsx}}} -initialfile "$prefix-[clock format [clock seconds] -format %Y%m%d-%H%M%S].xlsx"]
    if {$path eq ""} {return ""}
    if {$protected ne "" && [string equal -nocase [file normalize $path] [file normalize $protected]]} {
        error "\u4E0D\u5141\u8BB8\u7528\u62A5\u8868\u8986\u76D6\u8F93\u5165\u6587\u4EF6\u3002\u8BF7\u4F7F\u7528\u5176\u4ED6\u6587\u4EF6\u540D\u3002"
    }
    return [Workbook $path $title $headings $rows]
}
# END MODULE: 19 READ-ONLY XLSX REPORTS

# ============================================================================
# BEGIN MODULE: 20 PHYSICAL NET CHECKS
# Development source: src/OrCADNetReview.tcl
# ============================================================================
# Read-only, design-wide review using Capture's primitive port occurrences.
# A physical net is a database object. Net names are only for display and
# optional spelling hints; they never drive the endpoint count.
namespace eval ::NetReview {
    variable w .oqtNetReview
    variable token {}
    variable issues {}
    variable visible {}
    variable ignored
    variable mode all
    variable text ""
    variable busy 0
    variable count 0
    variable unverified 0
    variable buses 0
}
proc ::NetReview::Flats {page} {
    set design [::QuickParts::Design $page]
    if {![info exists ::IterDefs_PRIMITIVES]} {
        error "\u5F53\u524D Capture \u672A\u63D0\u4F9B\u7269\u7406\u7AEF\u70B9\u7B5B\u9009\u63A5\u53E3\uFF0C\u65E0\u6CD5\u786E\u8BA4\u5B9E\u9645\u8FDE\u63A5\u6570\u3002"
    }
    set nets [::QuickToolsDbo::Objects $design NewFlatNetsIter NextFlatNet delete_DboDesignFlatNetsIter]
    if {![llength $nets]} {error "\u672A\u8BFB\u53D6\u5230\u5C55\u5E73\u7F51\u7EDC\u3002\u8BF7\u786E\u8BA4\u6D3B\u52A8\u8BBE\u8BA1\u53CA\u5176\u8FDE\u901A\u6027\uFF0C\u4E0D\u80FD\u636E\u6B64\u8BA4\u5B9A\u68C0\u67E5\u901A\u8FC7\u3002"}
    return $nets
}
proc ::NetReview::Endpoint {occ} {
    # Hidden pins may have an occurrence but no selectable placed pin.
    set ref ""; set number ""; set target {}; set nc 0; set pin ""
    if {![catch {$occ GetParent} parent] && ![::QuickToolsDbo::Null $parent]} {
        set ref [::PartPreview::ReadString $parent Reference]
    }
    set number [::PartPreview::ReadString $occ Number]
    if {![catch {::QuickToolsDbo::Read $occ GetPortInst} pin] && ![::QuickToolsDbo::Null $pin]} {
        set part [$pin GetOwner]
        set placed [string trim [::PageReferenceFix::GetReference $part]]
        if {$ref eq ""} {set ref $placed}
        if {$number eq ""} {set number [string trim [::QuickToolsDbo::String $pin GetPinNumber]]}
        catch {set nc [::QuickToolsDbo::Read $pin GetIsNoConnect]}
        if {![catch {
            set net [::QuickToolsDbo::Read $pin GetNet]
            set pg [::QuickParts::PageKey [$net GetOwner]]
            set id [::QuickToolsDbo::Read $part GetId]
        }]} {set target [list part $pg $id $placed $number]}
    }
    set key [PointKey $ref $number $pin]
    if {$number eq ""} {
        set number "\u672A\u7F16\u53F7"
        if {[llength $target]} {lset target 4 $number}
    }
    return [list $ref $number $target $nc $key]
}
proc ::NetReview::Connector {page object} {
    return [list off [::QuickParts::PageKey $page] [::QuickToolsDbo::Read $object GetId] \
        [::QuickToolsDbo::String $object GetName] ""]
}
# Snapshot: flat id, name, global flag, pin endpoints, off-page symbols, doubts.
# Resolve membership through net occurrences. FlatNet.NewNetsIter can
# expose proxy nets that are not the page objects returned by pin.GetNet.
proc ::NetReview::Groups {flat} {
    set it [$flat NewNetOccurrencesIter]
    if {[::QuickToolsDbo::Null $it]} {error "\u65E0\u6CD5\u8BFB\u53D6\u7F51\u7EDC\u5B9E\u4F8B\u3002"}
    set code [catch {
        set groups {}
        while {1} {
            set oc [::QuickToolsDbo::Next $it NextNetOccurrence]
            if {[::QuickToolsDbo::Null $oc]} {break}
            if {[info exists seen($oc)]} {error "\u7F51\u7EDC\u5B9E\u4F8B\u91CD\u590D\u3002"}
            set seen($oc) 1
            set group [::QuickToolsDbo::Read $oc GetNet]
            if {[::QuickToolsDbo::Null $group]} {error "\u7F51\u7EDC\u5B9E\u4F8B\u7F3A\u5C11\u539F\u7406\u56FE\u7F51\u7EDC\u3002"}
            if {![info exists found($group)]} {lappend groups $group; set found($group) 1}
        }
    } reason]
    catch {delete_DboFlatNetNetOccurrencesIter $it}
    if {$code} {error $reason}
    if {![llength $groups]} {error "\u6CA1\u6709\u53EF\u6838\u5B9E\u7684\u7F51\u7EDC\u5B9E\u4F8B\u3002"}
    return $groups
}
# A placement belongs to a schematic page, independently of connectivity.
# Keep buses and unassigned names in this check without counting them as pins.
proc ::NetReview::PageSymbols {page} {
    return [::QuickToolsDbo::Objects $page NewOffPageConnectorsIter NextOffPageConnector delete_DboPageOffPageConnectorsIter]
}
proc ::NetReview::DuplicateGroups {symbols} {
    foreach c $symbols {
        foreach {type page id rawName} $c break
        set name [string toupper [string trim $rawName]]
        if {$name eq "" || $id eq "" || $id eq "0"} {continue}
        set identity [list $page $id]
        if {[info exists seen($identity)]} {continue}
        set seen($identity) 1
        set key [list $page $name]
        lappend groups($key) $c
    }
    set result {}
    foreach key [array names groups] {
        if {[llength $groups($key)]>1} {
            lappend result [lsort -dictionary -index 2 $groups($key)]
        }
    }
    return $result
}
proc ::NetReview::DuplicateIssues {symbols} {
    set rows {}
    foreach members [DuplicateGroups $symbols] {
        set n [llength $members]; set i 0
        foreach c $members {
            set fields [list "\u540C\u9875\u91CD\u540D" [lindex $c 3] "\u2014" [lindex $c 1 1] "" "" "\u540C\u540D\u7B26\u53F7 [incr i]/$n"]
            lappend rows [list duplicate $fields $c $members]
        }
    }
    return $rows
}
proc ::NetReview::CheckDuplicates {owner target members} {
    set page [lindex [::QuickParts::Current $owner] 1]
    foreach pair [::QuickParts::Pages $page all] {
        if {[lindex $pair 0] ne [lindex $target 1]} {continue}
        set p [lindex $pair 1]; set symbols {}
        foreach obj [PageSymbols $p] {lappend symbols [Connector $p $obj]}
        if {[lsearch -exact [DuplicateGroups $symbols] $members]>=0 && [lsearch -exact $members $target]>=0} {return}
        break
    }
    error "\u540C\u9875\u8DE8\u9875\u7B26\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"
}
proc ::NetReview::Index {page cacheName} {
    variable w
    upvar 1 $cacheName cache
    set cache(bus) 0; set cache(off) {}; set cache(symbols) {}
    set allPages [::QuickParts::Pages $page all]
    set total [llength $allPages]; set idx 0
    foreach pair $allPages {
        incr idx
        if {[winfo exists $w.status] && ($idx == 1 || $idx % 10 == 0 || $idx == $total)} {
            ::QuickTable::Status $w "\u6B63\u5728\u68C0\u67E5\u7B2C $idx / $total \u9875\u8DE8\u9875\u7B26\u2026"
            update idletasks
        }
        set p [lindex $pair 1]
        ::QuickNetData::Page $p cache 1
        foreach obj [PageSymbols $p] {
            set c [Connector $p $obj]
            lappend cache(symbols) $c
            set net [::QuickNetData::Optional $obj GetNet]
            if {![::QuickToolsDbo::Null $net]} {
                if {[info exists ::DboBaseObject_NET_BUS] && [DboBaseObject_GetObjectType $net]==$::DboBaseObject_NET_BUS} {
                    incr cache(bus); continue
                }
                set group [$net GetSchematicNet]
                if {![::QuickToolsDbo::Null $group]} {lappend cache(off,$group) $c}
            }
            lappend cache(off) $c
        }
    }
}
proc ::NetReview::PointKey {ref number pin} {
    if {$ref eq "" || [string first "?" $ref]>=0 || [string first "?" $number]>=0} {
        error "\u5668\u4EF6\u6216\u5F15\u811A\u672A\u5B8C\u6574\u6807\u6CE8\uFF0C\u65E0\u6CD5\u6309\u7269\u7406\u5F15\u811A\u53BB\u91CD\u3002"
    }
    if {$number ne ""} {return [list number [string toupper $ref] [string toupper $number]]}
    # Some Capture symbols have an empty physical number. Never substitute
    # their pin name for a number. Count the database object when identifiable.
    if {[::QuickToolsDbo::Null $pin]} {error "\u9690\u85CF\u5F15\u811A\u7F3A\u5C11\u53EF\u6838\u5B9E\u7684\u7F16\u53F7\u3002"}
    set id [::QuickToolsDbo::Read $pin GetId]
    set part [::QuickToolsDbo::Read [$pin GetOwner] GetId]
    if {$id eq "" || $id eq "0" || $part eq "" || $part eq "0"} {error "\u672A\u7F16\u53F7\u5F15\u811A\u7F3A\u5C11\u5BF9\u8C61\u6807\u8BC6\u3002"}
    set net [::QuickNetData::Net $pin]
    if {[::QuickToolsDbo::Null $net]} {error "\u672A\u7F16\u53F7\u5F15\u811A\u7684\u9875\u9762\u65E0\u6CD5\u6838\u5B9E\u3002"}
    return [list object [::QuickParts::PageKey [$net GetOwner]] $part $id]
}
proc ::NetReview::ReadFlat {flat {cacheName ""}} {
    if {$cacheName ne ""} {upvar 1 $cacheName cache} else {Index [GetActivePage] cache}
    set name [::QuickToolsDbo::String $flat GetName]
    set id [::QuickToolsDbo::Read $flat GetId]
    set global 0
    catch {set global [::QuickToolsDbo::Read $flat GetIsGlobal]}
    set notes {}; set pins {}; set off {}
    if {[catch {
        set ports [::QuickToolsDbo::Objects $flat NewPortOccurrencesIter NextPortOccurrence \
            delete_DboFlatNetPortOccurrencesIter $::IterDefs_PRIMITIVES]
    } reason]} {
        set ports {}
        lappend notes "\u672A\u8BFB\u5230\u7269\u7406\u7AEF\u70B9\u3002$reason"
    }
    foreach occ $ports {
        if {[catch {Endpoint $occ} p]} {lappend notes $p; continue}
        set key [lindex $p 4]
        if {![info exists point($key)] || ![llength [lindex $point($key) 2]]} {set point($key) $p}
    }
    foreach key [lsort -dictionary [array names point]] {lappend pins $point($key)}
    # An independent page scan guards against incomplete occurrence data.
    if {[catch {
        foreach group [Groups $flat] {
            if {[info exists cache(off,$group)]} {
                foreach c $cache(off,$group) {lappend off $c}
            }
            if {[llength $pins]<2 && [info exists cache(pins,$group)]} {
                foreach pin $cache(pins,$group) {
                    set ref [string trim [::PageReferenceFix::GetReference [$pin GetOwner]]]
                    set no [string trim [::QuickToolsDbo::String $pin GetPinNumber]]
                    if {![info exists point([PointKey $ref $no $pin])]} {
                        lappend notes "\u9875\u9762\u4E0E\u7269\u7406\u7AEF\u70B9\u8BB0\u5F55\u4E0D\u4E00\u81F4\uFF0C\u8BF7\u6838\u5BF9\u5C42\u6B21\u548C\u9690\u85CF\u5F15\u811A\u3002"
                        break
                    }
                }
            }
        }
    } reason]} {lappend notes "\u65E0\u6CD5\u6838\u5BF9\u56FE\u9875\u8FDE\u63A5\u3002$reason"}
    return [list $id $name $global $pins [lsort -dictionary $off] [lsort -unique $notes]]
}
proc ::NetReview::Single {snapshot} {
    return [expr {[llength [lindex $snapshot 3]]==1 && ![llength [lindex $snapshot 5]] &&
        ![lindex $snapshot 3 0 3]}]
}
proc ::NetReview::Candidate {snapshot} {
    foreach p [lindex $snapshot 3] {if {[llength [lindex $p 2]]} {return $p}}
    return [lindex $snapshot 3 0]
}
proc ::NetReview::Record {kind label net detail {point {}} {target {}}} {
    set ref ""; set pin ""
    if {[llength $point]} {foreach {ref pin target} $point break}
    set page [lindex $target 1 1]
    set name [lindex $net 1]
    if {$name eq ""} {set name "\uFF08\u65E0\u7F51\u7EDC\u540D\uFF09"}
    set fields [list $label $name [llength [lindex $net 3]] $page $ref $pin $detail]
    return [list $kind $fields $target $net]
}
proc ::NetReview::Analyze {net} {
    foreach {id name global pins off notes} $net break
    set issues {}
    if {[llength $notes]} {
        lappend issues [Record incomplete "\u672A\u6838\u5B9E" $net [join $notes " "] [Candidate $net]]
    } elseif {[Single $net]} {
        set label "\u5355\u5F15\u811A"
        if {$global} {set label "\u5168\u5C40\u5355\u5F15\u811A"}
        set detail "\u4EC5\u63A5 1 \u4E2A\u5F15\u811A"
        if {[lindex $pins 0 4 0] eq "object"} {append detail "\uFF08\u672A\u7F16\u53F7\uFF09"}
        lappend issues [Record single $label $net $detail [lindex $pins 0]]
    } elseif {[llength $pins]==1 && [lindex $pins 0 3]} {
        lappend issues [Record nc "\u4E0D\u8FDE\u63A5" $net "\u552F\u4E00\u5F15\u811A\u6807\u6709 NC" [lindex $pins 0]]
    } elseif {[llength $pins]>1} {
        set functional {}; set test {}
        foreach p $pins {
            if {[regexp -nocase {^TP[0-9]} [lindex $p 0]]} {lappend test $p} else {lappend functional $p}
        }
        if {[llength $test] && [llength $functional]<=1} {
            set p [lindex $functional 0]
            if {![llength $p]} {set p [lindex $test 0]}
            lappend issues [Record test "\u6D4B\u8BD5\u70B9" $net "\u6D4B\u8BD5\u70B9 [llength $test]\uFF0C\u5176\u4ED6\u5F15\u811A [llength $functional]" $p]
        }
    } elseif {[llength $off]} {
        lappend issues [Record empty "\u65E0\u5F15\u811A" $net "\u8DE8\u9875\u7B26\u672A\u63A5\u5F15\u811A" {} [lindex $off 0]]
    }
    foreach c $off {set pages([lindex $c 1]) 1}
    if {[llength $off] && [array size pages]==1 && ![llength $notes]} {
        lappend issues [Record cross "\u8DE8\u9875\u5F85\u6838" $net "\u4EC5\u672C\u9875\u6709\u8DE8\u9875\u7B26" {} [lindex $off 0]]
    }
    return $issues
}
# Build a small deletion index rather than comparing every pair of names.
# Exclude numeric-only changes (such as DATA1 and DATA2).
proc ::NetReview::SpellKeys {name} {
    regsub -all {[_./ \t-]} [string toupper $name] "" normal
    if {[string length $normal]<4 || [string length $normal]>80 || [regexp {^N[0-9]+$} $normal]} {return {}}
    set keys [list [list exact $normal]]
    for {set i 0} {$i<[string length $normal]} {incr i} {
        if {[regexp {[A-Z]} [string index $normal $i]]} {
            lappend keys [list letter $i [string replace $normal $i $i]]
        }
    }
    return $keys
}
proc ::NetReview::Spelling {nets} {
    set issues {}
    foreach net $nets {
        foreach key [SpellKeys [lindex $net 1]] {
            if {![info exists matches($key)]} {set matches($key) {}}
            if {[llength $matches($key)]<12} {lappend matches($key) [lindex $net 1]}
        }
    }
    foreach net $nets {
        set name [lindex $net 1]
        set other ""
        foreach key [SpellKeys $name] {
            if {[lindex $key 0] eq "letter" && ![Single $net]} {continue}
            foreach candidate $matches($key) {
                if {$candidate eq $name} {continue}
                set pair [lsort [list $candidate $name]]
                if {[info exists emitted($pair)]} {continue}
                set other $candidate; set emitted($pair) 1; break
            }
            if {$other ne ""} {break}
        }
        if {$other ne ""} {
            lappend issues [Record name "\u8FD1\u4F3C\u7F51\u540D" $net "\u8FD1\u4F3C $other" [Candidate $net]]
        }
    }
    return $issues
}

proc ::NetReview::Collect {owner} {
    variable w
    set page [lindex [::QuickParts::Current $owner] 1]
    set all {}; set issues {}; set count 0; set unresolved 0; set read 0
    set flats [Flats $page]
    set totalFlats [llength $flats]
    Index $page cache
    foreach flat $flats {
        incr count
        if {[winfo exists $w.status] && ($count == 1 || $count % 25 == 0 || $count == $totalFlats)} {
            ::QuickTable::Status $w "\u6B63\u5728\u68C0\u67E5\u7B2C $count / $totalFlats \u6761\u7269\u7406\u7F51\u7EDC\u2026"
            update idletasks
        }
        if {[catch {ReadFlat $flat cache} record]} {
            set record [list "" "" 0 {} {} [list "\u7B2C $count \u4E2A\u7269\u7406\u7F51\u7EDC\u8BFB\u53D6\u5931\u8D25\u3002$record"]]
        }
        if {[llength [lindex $record 5]]} {incr unresolved}
        incr read [llength [lindex $record 3]]
        foreach c [lindex $record 4] {set accounted($c) 1}
        foreach issue [Analyze $record] {lappend issues $issue}
        lappend all $record
    }
    foreach c $cache(off) {
        if {[info exists accounted($c)]} {continue}
        incr unresolved
        set empty [list "" [lindex $c 3] 0 {} [list $c] {}]
        lappend issues [Record orphan "\u672A\u5F52\u5C5E" $empty "\u672A\u5339\u914D\u7269\u7406\u7F51\u7EDC" {} $c]
    }
    if {!$read} {
        incr unresolved
        lappend issues [Record incomplete "\u672A\u8BFB\u5230\u5F15\u811A" [list "" "" 0 {} {} {}] "\u672A\u53D1\u73B0\u53EF\u6838\u5B9E\u7684\u7269\u7406\u7AEF\u70B9\u3002\u8BF7\u68C0\u67E5\u8BBE\u8BA1\u8FDE\u63A5\u548C Capture \u8FD4\u56DE\u72B6\u6001\u3002"]
    }
    foreach issue [DuplicateIssues $cache(symbols)] {lappend issues $issue}
    foreach issue [Spelling $all] {lappend issues $issue}
    if {[lindex [::QuickParts::Current $owner] 1] ne $page} {error "\u6D3B\u52A8\u9875\u5DF2\u66F4\u6539\uFF0C\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
    return [list $count [lsort -dictionary -index 1 $issues] $unresolved $cache(bus)]
}
proc ::NetReview::CheckProof {owner snapshot} {
    set page [lindex [::QuickParts::Current $owner] 1]
    set id [lindex $snapshot 0]
    Index $page cache
    if {$id eq ""} {
        if {![llength [lindex $snapshot 4]]} {error "\u6B64\u9879\u6CA1\u6709\u53EF\u5B9A\u4F4D\u7684\u5BF9\u8C61\u3002"}
        # An unassigned connector must still be absent from the physical nets.
        set target [lindex $snapshot 4 0]
        if {[lsearch -exact $cache(off) $target]<0} {error "\u8FDE\u63A5\u7B26\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
        foreach flat [Flats $page] {
            if {[lsearch -exact [lindex [ReadFlat $flat cache] 4] $target]>=0} {error "\u8FDE\u63A5\u5173\u7CFB\u5DF2\u6709\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
        }
        return
    }
    foreach flat [Flats $page] {
        if {[::QuickToolsDbo::Read $flat GetId] ne $id} {continue}
        if {[ReadFlat $flat cache] eq $snapshot} {return}
    }
    error "\u8FDE\u63A5\u5173\u7CFB\u5DF2\u6709\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"
}
proc ::NetReview::Locate {owner item} {
    foreach {kind fields target snapshot} $item break
    if {![llength $target]} {error "\u672A\u53D6\u5F97\u53EF\u9009\u4E2D\u7684\u9875\u9762\u5BF9\u8C61\uFF0C\u8BF7\u6309\u7F51\u7EDC\u540D\u6838\u5BF9\u3002"}
    if {$kind eq "duplicate"} {
        CheckDuplicates $owner $target $snapshot
    } else {
        CheckProof $owner $snapshot
    }
    foreach {type key id ref no} $target break
    if {$type eq "part"} {
        set msg [::QuickParts::SelectRows $owner [list [list $key $id $ref]]]
        return "$msg  $ref \u00B7 \u5F15\u811A $no"
    }
    set page [lindex [::QuickParts::Current $owner] 1]
    if {[::QuickParts::PageKey $page] ne $key} {OPage [lindex $key 0] [lindex $key 1]}
    set page [::QuickParts::OnPage $owner $key]
    set connector [$page GetOffPageConnectorFromID $id]
    if {[::QuickToolsDbo::Null $connector] || [Connector $page $connector] ne $target} {
        error "\u8DE8\u9875\u7B26\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"
    }
    set old [::QuickParts::Ids]
    ::QuickPick::Interrupt
    ::ReferenceCopy::CancelPending
    if {[catch {::QuickParts::ApplyIds [list $id]} reason]} {
        if {[catch {::QuickParts::ApplyIds $old}]} {append reason " \u539F\u9009\u533A\u672A\u80FD\u5B8C\u6574\u6062\u590D\u3002"}
        error $reason
    }
    catch {ZoomSelection}
    set message "\u5DF2\u5B9A\u4F4D\u5230 [lindex $key 1] \u7684\u8DE8\u9875\u7B26 $ref"
    if {$kind eq "duplicate"} {append message " \u00B7 [lindex $fields end]"}
    return $message
}
proc ::NetReview::Refresh {args} {
    variable w; variable issues; variable visible; variable ignored
    variable mode; variable text; variable count; variable unverified
    if {![winfo exists $w.table]} {return}
    variable pressed
    set pressed -1
    set visible {}; set cells {}; set n -1
    set query [string tolower [string trim $text]]
    foreach item $issues {
        incr n
        if {[info exists ignored($n)]} {continue}
        set kind [lindex $item 0]
        if {$mode ne "all" && [lsearch -exact $mode $kind]<0} {continue}
        set fields [lindex $item 1]
        if {$query ne "" && [string first $query [string tolower [join $fields " "]]]<0} {continue}
        lappend visible $n
        lappend cells $fields
    }
    set summary "\u7269\u7406\u7F51\u7EDC $count \u00B7 \u663E\u793A [llength $cells] / [llength $issues] \u9879"
    if {$unverified} {append summary " \u00B7 \u672A\u6838\u5B9E $unverified"}
    if {[array size ignored]} {append summary " \u00B7 \u5DF2\u5FFD\u7565 [array size ignored]"}
    if {$::NetReview::buses} {append summary " \u00B7 \u603B\u7EBF\u8DE8\u9875\u7B26 $::NetReview::buses"}
    $w.top.summary configure -text $summary
    $w.bar.restore configure -state [expr {[array size ignored] ? "normal" : "disabled"}]
    foreach b {hide export} {$w.bar.$b configure -state [expr {[llength $cells] ? "normal" : "disabled"}]}
    ::QuickTable::SetRows $w.table $cells
    if {![llength $cells]} {
        ::QuickTable::Status $w "\u5F53\u524D\u65E0\u5339\u914D\u9879\uFF0C\u4ECD\u9700\u6267\u884C DRC\u3002"
    }
}
proc ::NetReview::At {i} {
    variable visible; variable issues
    if {$i<0 || $i>=[llength $visible]} {return {}}
    return [lindex $issues [lindex $visible $i]]
}
proc ::NetReview::Detail {i} {
    variable w
    set fields [lindex [At $i] 1]
    ::QuickTable::Status $w "[lindex $fields 1]   \u00B7   [lindex $fields end]"
}
# Keep the first press's selection when a partially visible row scrolls.
# Reuse already painted rows, including when the detail callback is active.
proc ::NetReview::Click {y open} {
    variable w; variable busy; variable pressed
    if {$busy} {return}
    set table $w.table
    if {$open} {
        if {[info exists pressed] && $pressed >= 0 && $pressed == [::QuickTable::Index $table]} {
            set pressed -1
            ::QuickTable::Activate $table
        }
        return
    }
    set pressed -1
    set i [expr {$::QuickTable::data($table,top)+$y/$::QuickTable::data($table,line)}]
    if {$y < 0 || ![llength [At $i]]} {return}
    focus $table.body
    set pressed $i
    if {$i == [::QuickTable::Index $table]} {Detail $i} else {::QuickTable::Select $table $i}
}
proc ::NetReview::Jump {i} {
    variable w; variable token; variable busy
    if {$busy || ![llength [set item [At $i]]]} {return}
    set windowId [winfo id $w]
    set busy 1
    set failed [catch {Locate $token $item} message]
    set busy 0
    if {![winfo exists $w] || [winfo id $w] ne $windowId} {return}
    ::QuickTable::Status $w $message $failed
    ::QuickTable::KeepVisible $w
}
proc ::NetReview::Ignore {all} {
    variable w; variable ignored; variable visible
    if {$all} {
        array unset ignored
    } else {
        set i [::QuickTable::Index $w.table]
        if {$i<0} {return}
        set ignored([lindex $visible $i]) 1
    }
    Refresh
}
proc ::NetReview::Export {} {
    variable w; variable count
    set heading [list "\u7C7B\u578B" "\u7F51\u7EDC" "\u7269\u7406\u5F15\u811A\u6570" "\u9875\u9762" "\u4F4D\u53F7" "\u5F15\u811A" "\u6838\u5BF9\u8BF4\u660E"]
    if {[catch {
        set path [::QuickReports::Save $w NetReview "\u7F51\u7EDC\u68C0\u67E5 \u00B7 \u5171 $count \u4E2A\u7269\u7406\u7F51\u7EDC \u00B7 \u5F53\u524D\u7B5B\u9009\u7ED3\u679C" \
            $heading $::QuickTable::data($w.table,rows)]
    } why]} {
        ::QuickTable::Status $w $why 1
    } elseif {$path ne ""} {::QuickTable::Status $w "\u5DF2\u5BFC\u51FA\u5F53\u524D\u7B5B\u9009\u7ED3\u679C\u3002$path"}
}
proc ::NetReview::Scan {} {
    variable w; variable busy; variable token; variable issues; variable ignored
    variable count; variable mode; variable text; variable unverified
    if {$busy} {return}
    variable buses
    set busy 1; set count 0; set issues {}; set mode all; set text ""; set unverified 0; set buses 0
    array unset ignored
    Refresh
    $w configure -cursor watch
    if {[winfo exists $w.top.head.scan]} {$w.top.head.scan configure -state disabled}
    ::QuickTable::Status $w "\u6B63\u5728\u6309\u7269\u7406\u7F51\u7EDC\u68C0\u67E5\u5F15\u811A\u548C\u8DE8\u9875\u7B26\uFF0C\u8BF7\u7A0D\u5019\u2026"
    update idletasks
    set failed [catch {foreach {count issues unverified buses} [Collect $token] break} why]
    set busy 0
    if {![winfo exists $w]} {return}
    $w configure -cursor ""
    if {[winfo exists $w.top.head.scan]} {$w.top.head.scan configure -state normal}
    Refresh
    if {$failed} {
        ::QuickTable::Status $w "\u68C0\u67E5\u672A\u5B8C\u6210\u3002$why" 1
        ::OrCADQuickTools::Log "\u7F51\u7EDC\u68C0\u67E5\u672A\u5B8C\u6210\u3002$why"
    } else {
        ::OrCADQuickTools::Log "\u7F51\u7EDC\u68C0\u67E5\u3000[$w.top.summary cget -text]"
    }
}
proc ::NetReview::Dispose {path} {
    variable w; variable issues; variable visible
    if {$path ne $w} {return}
    catch {trace remove variable ::NetReview::text write ::NetReview::Refresh}
    set issues {}; set visible {}
}
proc ::NetReview::Build {} {
    variable w; variable token
    ::QuickPick::Interrupt
    set current [lindex [::QuickParts::Current] 0]
    ::QuickTable::Window $w "\u5168\u8BBE\u8BA1\u7F51\u7EDC\u68C0\u67E5 \u00B7 \u53EA\u8BFB"
    set token $current
    set t $w.top
    $t configure -padx 9 -pady 5
    $w.bar configure -padx 6 -pady 4
    $w.status configure -padx 9 -pady 3
    frame $t.head -bg white
    pack $t.head -fill x
    pack [::QuickTable::Button $t.head.scan "\u91CD\u65B0\u68C0\u67E5" ::NetReview::Scan 1] -side right
    pack [::QuickTable::Label $t.head.search "\u641C\u7D22"] -side left -padx {1 6}
    entry $t.head.query -textvariable ::NetReview::text -font $::QuickTable::face -width 14 -relief flat \
        -highlightthickness 1 -highlightcolor #155aa9 -highlightbackground #bcd2e6
    pack $t.head.query -side left -expand 1 -fill x -padx {0 10} -ipady 3
    frame $t.kinds -bg white
    pack $t.kinds -fill x -pady 4
    set i 0
    foreach {key label} [list all "\u5168\u90E8" single "\u5355\u5F15\u811A" test "\u6D4B\u8BD5\u70B9" {cross empty orphan duplicate} "\u8DE8\u9875" name "\u8FD1\u4F3C\u7F51\u540D" {incomplete orphan} "\u672A\u6838\u5B9E" nc "\u4E0D\u8FDE\u63A5" duplicate "\u540C\u9875\u91CD\u540D"] {
        radiobutton $t.kinds.k$i -text $label -variable ::NetReview::mode -value $key -indicatoron 0 \
            -relief flat -bd 0 -font $::QuickTable::face -bg #f1f5fa -fg #15395e -selectcolor #cfe6ff \
            -padx 7 -pady 2 -cursor hand2 -command ::NetReview::Refresh
        pack $t.kinds.k$i -side left -padx 1
        incr i
    }
    pack [::QuickTable::Label $t.summary "" 1] -fill x
    set cols [list [list "\u7C7B\u578B" 11] [list "\u7F51\u7EDC" 16 3] [list "\u5F15\u811A\u6570" 8] [list "\u9875\u9762" 11 2] \
        [list "\u4F4D\u53F7" 8] [list "\u5F15\u811A" 6] [list "\u6838\u5BF9\u8BF4\u660E" 17 1]]
    ::QuickTable::Create $w.table $cols ::NetReview::Jump ::NetReview::Detail
    set ::QuickTable::data($w.table,line) [expr {[font metrics $::QuickTable::face -linespace]+6}]
    $w.table.head configure -height $::QuickTable::data($w.table,line)
    # Size the initial panel for six full rows at the actual Tk font scale.
    $w.table.body configure -height [expr {6*$::QuickTable::data($w.table,line)}]
    grid remove $w.table.x
    bind $w.table.body <Button-1> {::NetReview::Click %y 0}
    bind $w.table.body <Double-Button-1> {::NetReview::Click %y 1}
    pack $w.table -fill both -expand 1 -padx 8
    pack [::QuickTable::Button $w.bar.jump "\u5B9A\u4F4D" [list ::QuickTable::Activate $w.table] 1] -side left -padx 3
    pack [::QuickTable::Button $w.bar.hide "\u672C\u6B21\u5FFD\u7565" {::NetReview::Ignore 0}] -side left -padx 3
    pack [::QuickTable::Button $w.bar.restore "\u6062\u590D\u5168\u90E8" {::NetReview::Ignore 1}] -side left -padx 3
    pack [::QuickTable::Button $w.bar.export "\u5BFC\u51FA\u7B5B\u9009\u7ED3\u679C" ::NetReview::Export] -side right
    bind $w <Control-f> [list focus $t.head.query]
    bind $w <Destroy> +[list ::NetReview::Dispose %W]
    trace add variable ::NetReview::text write ::NetReview::Refresh
    foreach b [concat [winfo children $w.bar] [list $t.head.scan]] {$b configure -padx 7 -pady 2}
    ::QuickTable::Show $w 84 requested right 0 netreview
    Scan
}
proc ::NetReview::Open {args} {
    if {[catch {Build} why]} {
        ::OrCADQuickTools::Log "\u65E0\u6CD5\u6253\u5F00\u7F51\u7EDC\u68C0\u67E5\u3002$why"
        catch {::QuickDialogs::Native tk_messageBox -title "\u7F51\u7EDC\u68C0\u67E5" -type ok -icon warning -message $why}
    }
}
# END MODULE: 20 PHYSICAL NET CHECKS

# ============================================================================
# BEGIN MODULE: 21 REFERENCE MAPPING PREVIEW AND SESSION RECEIPT
# Development source: src/OrCADReferencePlan.tcl
# ============================================================================
# The plan view and last successful receipt contain plain strings only. The
# separate equality proof is local to one Reannotate operation and never saved.
namespace eval ::QuickRefPlan {
    variable w .oqtRefPlan
    variable last {}
    variable rows {}
    variable mode all
    variable query ""
    variable accepted 0
    variable reportTitle ""
}
proc ::QuickRefPlan::Describe {plan groupsName reserved retained {writesName ""}} {
    upvar 1 $groupsName groups
    # A package can span several sheets. Only members marked Change in the
    # preview belong in the write and rollback journal, even for a shared base.
    if {$writesName ne ""} {upvar 1 $writesName writes}
    set rows {}; set changed {}; set units 0
    foreach item $plan {
        foreach {key old new prefix anchor anchorName} $item break
        set parts $groups($key)
        set count [llength $parts]
        set change 0
        foreach record $parts {
            foreach {part page name x y pageObject occ instance occurrence unitInfo} $record break
            set instanceTo [::PageAutoAnnotate::ReferenceTarget $new $instance]
            set effective $instance; set future $instanceTo
            set note ""; set multi [expr {$count>1 || [llength $unitInfo]}]
            if {$multi} {
                set note "\u540C\u5C01\u88C5 $count \u4E2A\u5355\u5143"
                if {[lindex $unitInfo 2] ne ""} {append note " \u00B7 \u5355\u5143 [lindex $unitInfo 2]"}
            }
            if {$page ne $anchor} {append note " \u00B7 \u8DDF\u968F\u7B2C $anchor \u9875"}
            if {$occurrence ne ""} {
                set effective $occurrence
                set future [::PageAutoAnnotate::ReferenceTarget $new $occurrence]
                if {$occurrence ne $instance || $instanceTo ne $future} {
                    append note " \u00B7 \u5668\u4EF6\u5B9E\u4F8B $instance \u2192 $instanceTo"
                }
            }
            set state same; set label "\u4E0D\u53D8"
            if {![string equal -nocase $instance $instanceTo] || ![string equal -nocase $effective $future]} {
                set state change; set label "\u53D8\u66F4"; set change 1; incr units
                if {$writesName ne ""} {lappend writes($key) $record}
            }
            lappend rows [list $state $multi [list $label $page $name $effective $future [string trimleft $note " \u00B7"]]]
        }
        if {$change} {lappend changed $item}
    }
    foreach entry $reserved {
        foreach {page ref pages} $entry break
        lappend rows [list skip 0 [list "\u8DF3\u8FC7\u5360\u7528" $page "" $ref "" "\u5DF2\u7531[join $pages "\u3001"]\u5360\u7528"]]
    }
    foreach entry $retained {
        foreach {page name ref reason} $entry break
        lappend rows [list skip 0 [list "\u4FDD\u7559\u539F\u53F7" $page $name $ref $ref $reason]]
    }
    return [list $rows $changed $units]
}
proc ::QuickRefPlan::Seal {mode design page plan groupsName pageNumbersName reserved retained stats} {
    upvar 1 $groupsName groups $pageNumbersName numbers
    set records {}; set pages {}
    foreach key [lsort [array names groups]] {lappend records [list $key [lsort $groups($key)]]}
    foreach no [lsort [array names numbers]] {lappend pages [list $no [lsort $numbers($no)]]}
    return [list $mode $design $page $plan $records $pages $reserved $retained $stats]
}
proc ::QuickRefPlan::Filter {rows mode query} {
    set query [string tolower [string trim $query]]
    set output {}
    foreach row $rows {
        foreach {state multi fields} $row break
        if {$mode eq "multi"} {
            if {!$multi} {continue}
        } elseif {$mode ne "all" && $state ne $mode} {continue}
        if {$query ne "" && [string first $query [string tolower [join $fields " "]]]<0} {continue}
        lappend output $fields
    }
    return $output
}
proc ::QuickRefPlan::Refresh {args} {
    variable w; variable rows; variable mode; variable query
    if {![winfo exists $w.table]} {return}
    set cells [Filter $rows $mode $query]
    ::QuickTable::SetRows $w.table $cells
    $w.top.options.count configure -text "[llength $cells] / [llength $rows]"
    if {![llength $cells]} {::QuickTable::Status $w "\u5F53\u524D\u7B5B\u9009\u6761\u4EF6\u4E0B\u6CA1\u6709\u9879\u76EE\u3002"}
}
proc ::QuickRefPlan::Detail {i} {
    variable w
    set row [lindex $::QuickTable::data($w.table,rows) $i]
    set text "[lindex $row 0]   [lindex $row 2]  [lindex $row 3]"
    if {[lindex $row 4] ne ""} {append text " \u2192 [lindex $row 4]"}
    ::QuickTable::Status $w "$text    [lindex $row end]"
}
proc ::QuickRefPlan::Export {} {
    variable w; variable rows; variable reportTitle
    set headings [list "\u72B6\u6001" "\u9875\u7801" "\u9875\u9762" "\u539F\u4F4D\u53F7" "\u76EE\u6807\u4F4D\u53F7" "\u8BF4\u660E"]
    if {[catch {set path [::QuickReports::Save $w RefMap $reportTitle $headings [Filter $rows all ""]]} why]} {
        ::QuickTable::Status $w $why 1
    } elseif {$path ne ""} {::QuickTable::Status $w "\u5DF2\u5BFC\u51FA\u5B8C\u6574\u6620\u5C04\u3002$path"}
}
proc ::QuickRefPlan::Dismiss {choice} {
    variable accepted; variable w
    if {$choice && [winfo exists $w.bar.apply] && [$w.bar.apply cget -state] eq "normal"} {set accepted 1}
    destroy $w
}
proc ::QuickRefPlan::Show {title summary warning data canApply {receipt 0}} {
    variable w; variable rows; variable mode; variable query; variable accepted; variable reportTitle
    ::QuickPalette::EnsureTk
    if {[winfo exists $w]} {raise $w; return cancel}
    set accepted 0; set rows $data; set reportTitle $title; set mode all; set query ""
    ::QuickTable::Window $w $title
    set t $w.top
    pack [::QuickTable::Label $t.heading $summary 1] -fill x
    frame $t.options -bg white
    pack $t.options -fill x -pady 7
    foreach {key label} [list all "\u5168\u90E8" change "\u53D8\u66F4" multi "\u591A\u5355\u5143" skip "\u8DF3\u8FC7\u4E0E\u4FDD\u7559"] {
        radiobutton $t.options.$key -text $label -value $key -variable ::QuickRefPlan::mode -indicatoron 0 \
            -relief flat -bd 0 -font $::QuickTable::face -bg #f1f5fa -fg #15395e -selectcolor #cfe6ff \
            -padx 9 -pady 5 -cursor hand2 -command ::QuickRefPlan::Refresh
        pack $t.options.$key -side left -padx 1
    }
    pack [::QuickTable::Label $t.options.label "\u641C\u7D22"] -side left -padx 6
    entry $t.options.input -textvariable ::QuickRefPlan::query -width 10 -font $::QuickTable::face \
        -relief flat -highlightthickness 1 -highlightcolor #166ab7 -highlightbackground #b5c7db
    pack $t.options.input -side left -expand 1 -fill both
    pack [::QuickTable::Label $t.options.count ""] -side right -padx 6
    label $t.warning -text $warning -fg #84511a -bg #fff6e4 -anchor w -justify left \
        -font $::QuickTable::face -padx 8 -pady 5 -width 1
    bind $t.warning <Configure> {if {%w > 30} {%W configure -wraplength [expr {%w-20}]}}
    pack $t.warning -fill x
    set cols [list [list "\u72B6\u6001" 12] [list "\u9875\u7801" 7] [list "\u9875\u9762" 18 2] [list "\u539F\u4F4D\u53F7" 14 1] \
        [list "\u76EE\u6807\u4F4D\u53F7" 14 1] [list "\u8BF4\u660E" 24 3]]
    ::QuickTable::Create $w.table $cols "" ::QuickRefPlan::Detail
    ::QuickTable::Tints $w.table [list "\u53D8\u66F4" #145fb0 "\u8DF3\u8FC7\u5360\u7528" #a14016 "\u4FDD\u7559\u539F\u53F7" #89590b "\u4E0D\u53D8" #536778]
    pack $w.table -fill both -expand 1 -padx 12
    pack [::QuickTable::Button $w.bar.export "\u5BFC\u51FA\u5B8C\u6574\u6620\u5C04" ::QuickRefPlan::Export] -side left -padx 2
    set close "\u53D6\u6D88"
    if {$receipt} {set close "\u5173\u95ED"}
    pack [::QuickTable::Button $w.bar.cancel $close {::QuickRefPlan::Dismiss 0}] -side right -padx 3
    if {!$receipt} {
        pack [::QuickTable::Button $w.bar.apply "\u786E\u8BA4\u5168\u90E8\u53D8\u66F4" {::QuickRefPlan::Dismiss 1} 1] -side right -padx 3
        if {!$canApply} {$w.bar.apply configure -state disabled}
    }
    wm protocol $w WM_DELETE_WINDOW {::QuickRefPlan::Dismiss 0}
    bind $w <Escape> {::QuickRefPlan::Dismiss 0; break}
    bind $w <Control-f> [list focus $t.options.input]
    set previous [grab current $w]
    set policy ""
    if {$previous ne ""} {set policy [grab status $previous]}
    trace add variable ::QuickRefPlan::query write ::QuickRefPlan::Refresh
    set failed [catch {
        Refresh
        ::QuickTable::Show $w 105 31 center 1
        grab set $w
        focus $w.bar.cancel
        tkwait window $w
    } why]
    catch {trace remove variable ::QuickRefPlan::query write ::QuickRefPlan::Refresh}
    catch {destroy $w}
    if {$previous ne "" && [winfo exists $previous]} {
        if {$policy eq "global"} {catch {grab set -global $previous}} else {catch {grab set $previous}}
    }
    set rows {}
    if {$failed} {error "\u65E0\u6CD5\u5B8C\u6574\u663E\u793A\u4F4D\u53F7\u6620\u5C04\uFF0C\u672A\u6267\u884C\u64CD\u4F5C\u3002$why"}
    if {$accepted && !$receipt} {return ok}
    return cancel
}
proc ::QuickRefPlan::Confirm {summary warning rows canApply nativeSummary} {
    if {[catch {Show "\u91CD\u6392\u4F4D\u53F7 \u00B7 \u4FEE\u6539\u524D\u9884\u89C8" $summary "$warning\n\u8BF7\u5148\u5907\u4EFD\u3002\u7B5B\u9009\u53EA\u5F71\u54CD\u67E5\u770B\uFF0C\u786E\u8BA4\u4F1A\u5904\u7406\u5168\u90E8\u53D8\u66F4\u3002" $rows $canApply} reply]} {
        ::OrCADQuickTools::Log "\u9884\u89C8\u65E0\u6CD5\u6253\u5F00\u3002$nativeSummary"
        error $reply
    }
    return $reply
}
proc ::QuickRefPlan::Remember {design summary rows} {
    variable last
    set last [list $design $summary [clock format [clock seconds] -format "%Y-%m-%d %H:%M:%S"] $rows]
}
proc ::QuickRefPlan::OpenLast {args} {
    variable last
    if {![llength $last] || [::TitleBlockSync::GetActiveDesign] ne [lindex $last 0]} {
        ::QuickDialogs::Native tk_messageBox -type ok -icon info -title "\u6700\u8FD1\u4F4D\u53F7\u91CD\u6392" \
            -message "\u672C\u6B21\u4F1A\u8BDD\u8FD8\u6CA1\u6709\u5F53\u524D\u8BBE\u8BA1\u7684\u6210\u529F\u91CD\u6392\u8BB0\u5F55\u3002"
        return
    }
    foreach {owner summary timestamp rows} $last break
    Show "\u4F4D\u53F7\u91CD\u6392\u8BB0\u5F55 \u00B7 $timestamp" $summary "\u4EC5\u8BB0\u5F55\u4E0A\u6B21\u56DE\u8BFB\u6210\u529F\u7684\u7ED3\u679C\u3002\u540E\u7EED\u7F16\u8F91\u548C\u4FDD\u5B58\u72B6\u6001\u672A\u8BA1\u5165\u3002" $rows 0 1
}
# END MODULE: 21 REFERENCE MAPPING PREVIEW AND SESSION RECEIPT

# ============================================================================
# BEGIN MODULE: 22 WORKSPACE PREFERENCES AND DIAGNOSTICS
# Development source: src/OrCADWorkspace.tcl
# ============================================================================
# Data-only preferences. Imported files cannot choose a destination or a Tcl command.
namespace eval ::QuickWorkspace {
    variable Preference [::QuickPreferences::Path toolbar.layout]
    variable Window .oqtLayout
    variable Draft
    variable Original
    variable flags {toolbar continuous wheel preview updates}
}
proc ::QuickWorkspace::Defaults {} {
    set rows {}
    foreach id {help ncadd ncremove offpage pins allpins title page allpages numbers fix navigate locate similar replace accumulate settings} {
        lappend rows [list $id 1]
    }
    foreach id {inspect refmap bom} {lappend rows [list $id 0]}
    return $rows
}
proc ::QuickWorkspace::Normalize {rows} {
    set known [Defaults]
    foreach row $known {set ok([lindex $row 0]) 1}
    set count 0; set result {}
    foreach row $rows {
        foreach {id on} $row break
        if {[llength $row]!=2 || ![info exists ok($id)] || [info exists seen($id)] || ($on ne "0" && $on ne "1")} {
            error "\u5DE5\u5177\u680F\u65B9\u6848\u4E2D\u5B58\u5728\u672A\u77E5\u6309\u94AE\u3001\u91CD\u590D\u9879\u6216\u65E0\u6548\u72B6\u6001\u3002"
        }
        set seen($id) 1
        incr count $on
        lappend result [list $id $on]
    }
    if {!$count} {error "\u8BF7\u81F3\u5C11\u4FDD\u7559\u4E00\u4E2A\u5DE5\u5177\u6309\u94AE\u3002\u6574\u680F\u663E\u9690\u53EF\u5728\u529F\u80FD\u8BBE\u7F6E\u4E2D\u5207\u6362\u3002"}
    # Preserve order and append buttons introduced after this scheme was saved.
    foreach row $known {
        set id [lindex $row 0]
        if {![info exists seen($id)]} {lappend result [list $id 0]}
    }
    return $result
}
proc ::QuickWorkspace::Snapshot {path} {
    if {$path eq ""} {error "\u627E\u4E0D\u5230\u7528\u6237\u914D\u7F6E\u76EE\u5F55\u3002"}
    if {![file exists $path]} {return [list absent]}
    if {![file isfile $path]} {error "\u914D\u7F6E\u6587\u4EF6\u8DEF\u5F84\u5F02\u5E38\u3002"}
    return [list exists [::QuickPreferences::Read $path]]
}
proc ::QuickWorkspace::Layout {state} {
    if {[lindex $state 0] eq "absent"} {return [Defaults]}
    set data [lindex $state 1]
    if {[llength $data]!=2 || [lindex $data 0] ne "OrCADQuickTools-Layout-1"} {error "\u65E0\u6548\u7684\u5DE5\u5177\u680F\u914D\u7F6E\u3002"}
    return [Normalize [lindex $data 1]]
}
proc ::QuickWorkspace::IDs {rows} {
    set result {}
    foreach row $rows {if {[lindex $row 1]} {lappend result [lindex $row 0]}}
    return $result
}
proc ::QuickWorkspace::Visible {} {
    variable Preference
    if {[catch {set layout [Layout [Snapshot $Preference]]}]} {
        puts "\u5DE5\u5177\u680F\u914D\u7F6E\u4E0D\u53EF\u7528\uFF0C\u672C\u6B21\u4F7F\u7528\u9ED8\u8BA4\u5E03\u5C40\u3002"
        set layout [Defaults]
    }
    return [IDs $layout]
}
proc ::QuickWorkspace::Open {} {
    variable Window; variable Draft; variable Original; variable Preference
    set w $Window
    if {[winfo exists $w]} {wm deiconify $w; raise $w; return}
    set Original [Snapshot $Preference]
    set invalid [catch {set Draft [Layout $Original]}]
    if {$invalid} {set Draft [Defaults]}
    ::QuickTable::Window $w "\u5DE5\u5177\u680F\u5E03\u5C40"
    if {[winfo exists $::QuickKeys::Window]} {wm transient $w $::QuickKeys::Window}
    pack [::QuickTable::Label $w.top.heading "\u52FE\u9009\u8981\u663E\u793A\u7684\u6309\u94AE" 1] -side left
    foreach {id name op} {down "\u4E0B\u79FB" 1 up "\u4E0A\u79FB" -1 toggle "\u663E\u793A / \u9690\u85CF" 0} {
        pack [::QuickTable::Button $w.top.$id $name [list ::QuickWorkspace::Move $op]] -side right -padx 3
    }
    pack [::QuickTable::Button $w.bar.reset "\u6062\u590D\u9ED8\u8BA4" ::QuickWorkspace::Reset] -side left
    pack [::QuickTable::Button $w.bar.save "\u4FDD\u5B58\u5E03\u5C40" ::QuickWorkspace::Commit 1] -side right
    pack [::QuickTable::Button $w.bar.cancel "\u53D6\u6D88" [list destroy $w]] -side right -padx 5
    set cols [list [list "\u663E\u793A" 7] [list "\u5DE5\u5177\u6309\u94AE" 24 1] [list "\u5F53\u524D\u5FEB\u6377\u952E" 18]]
    pack [::QuickTable::Create $w.table $cols ::QuickWorkspace::Flip] -expand 1 -fill both
    ::QuickTable::CheckColumn $w.table "\u663E\u793A"
    bind $w.table.body <space> {::QuickWorkspace::Move 0; break}
    bind $w.table.body <Alt-Up> {::QuickWorkspace::Move -1; break}
    bind $w.table.body <Alt-Down> {::QuickWorkspace::Move 1; break}
    Paint 0
    if {$invalid} {::QuickTable::Status $w "\u5E03\u5C40\u6587\u4EF6\u65E0\u6548\u3002\u4FDD\u5B58\u5C06\u7528\u65B0\u5E03\u5C40\u66FF\u6362\u539F\u8BBE\u7F6E\u3002" 1}
    ::QuickTable::Show $w 64 29 center 1
    focus $w.table.body
}
proc ::QuickWorkspace::Paint {at} {
    variable Window; variable Draft
    set w $Window; set rows {}; set n 0
    foreach item [::OrCADQuickTools::EffectiveActions] {set keys([lindex $item 4]) [lindex $item 1]}
    foreach item [::OrCADQuickTools::Catalog] {
        set labels([lindex $item 0]) [lindex $item 2]
        set cmd([lindex $item 0]) [lindex $item 3]
    }
    foreach row $Draft {
        foreach {id on} $row break
        set key ""
        if {[info exists keys($cmd($id))]} {set key $keys($cmd($id))}
        incr n $on
        lappend rows [list [expr {$on ? "\u663E\u793A" : "\u9690\u85CF"}] $labels($id) $key]
    }
    ::QuickTable::SetCheckRows $w.table $rows $at
    if {$::QuickToolbar::State eq "loaded"} {
        set hint "\u91CD\u542F Capture \u540E\u66F4\u65B0\u539F\u751F\u680F"
    } elseif {!$::QuickToolbar::Enabled} {
        set hint "\u5DE5\u5177\u680F\u5DF2\u5173\u95ED"
    } elseif {$::QuickToolbar::State eq "palette"} {
        set hint "\u4FDD\u5B58\u540E\u5237\u65B0\u6D6E\u52A8\u680F"
    } else {
        set hint "\u4FDD\u5B58\u540E\u5E94\u7528\u5E03\u5C40"
    }
    ::QuickTable::Status $w "\u5DF2\u9009 $n / [llength $rows]    $hint\uFF0C\u9690\u85CF\u6309\u94AE\u4E0D\u5F71\u54CD\u5FEB\u6377\u952E\u3002"
}
proc ::QuickWorkspace::Flip {i} {
    variable Draft
    if {$i<0 || $i>=[llength $Draft]} {return}
    lset Draft $i 1 [expr {![lindex $Draft $i 1]}]
    Paint $i
}
proc ::QuickWorkspace::Move {by} {
    variable Window; variable Draft
    set i [::QuickTable::Index $Window.table]
    if {!$by} {Flip $i; return}
    set j [expr {$i+$by}]
    if {$i<0 || $j<0 || $j>=[llength $Draft]} {return}
    set tmp [lindex $Draft $i]
    lset Draft $i [lindex $Draft $j]; lset Draft $j $tmp
    Paint $j
}
proc ::QuickWorkspace::Reset {} {variable Draft; set Draft [Defaults]; Paint 0}
proc ::QuickWorkspace::Commit {} {
    variable Window; variable Draft; variable Original; variable Preference
    if {[catch {
        set data [list OrCADQuickTools-Layout-1 [Normalize $Draft]]
        if {[Snapshot $Preference] ne $Original} {error "\u5E03\u5C40\u5DF2\u5728\u522B\u5904\u53D8\u66F4\uFF0C\u8BF7\u5173\u95ED\u540E\u91CD\u65B0\u6253\u5F00\u3002"}
        ::QuickPreferences::Write $Preference $data
    } reason]} {::QuickTable::Status $Window $reason 1; return}
    set state $::QuickToolbar::State
    set msg "\u5E03\u5C40\u5DF2\u4FDD\u5B58\u3002"
    if {$state eq "loaded"} {append msg "\u91CD\u542F Capture \u540E\u66F4\u65B0\u539F\u751F\u680F\u3002"}
    if {$state eq "palette"} {
        ::QuickPick::Cancel
        set area $::QuickPalette::Area
        set ::QuickPalette::Area {}
        if {$::QuickToolbar::Enabled && [::QuickPalette::Visible]} {
            if {[catch {::QuickPalette::Show $area}]} {
                set ::QuickToolbar::State failed
                catch {::QuickPalette::Hide}
                append msg "\u6D6E\u52A8\u680F\u672A\u80FD\u5237\u65B0\uFF0C\u8BF7\u91CD\u65B0\u6253\u5F00\u5DE5\u5177\u680F\u3002"
            }
        }
    }
    destroy $Window
    set w $::QuickKeys::Window
    if {[winfo exists $w.note.info]} {raise $w; focus $w; $w.note.info configure -text $msg}
}
# The version-specific shortcut file and layout are separate from both legacy
# shared boolean preferences. No paths, library identifiers or part fields travel.
proc ::QuickWorkspace::Paths {} {
    variable Preference
    return [list keys $::QuickKeys::Preference layout $Preference toolbar $::QuickToolbar::Preference \
        continuous $::QuickPick::Preference wheel $::OrCADWheel::Preference \
        preview $::PartPreview::Preference updates $::QuickUpdate::Preference]
}
proc ::QuickWorkspace::SnapshotAll {} {
    set result {}
    foreach {name path} [Paths] {lappend result $name [Snapshot $path]}
    return $result
}
proc ::QuickWorkspace::ReadFlag {state} {
    if {[lindex $state 0] eq "absent"} {return 1}
    set value [string trim [lindex $state 1]]
    if {$value ne "0" && $value ne "1"} {error "\u5F00\u5173\u914D\u7F6E\u5F02\u5E38\uFF0C\u8BF7\u68C0\u67E5\u5E76\u91CD\u65B0\u4FDD\u5B58\u3002"}
    return $value
}
proc ::QuickWorkspace::FromSnapshot {all} {
    variable flags; array set st $all
    set overrides {}
    if {[lindex $st(keys) 0] eq "exists"} {set overrides [::QuickKeys::Decode [lindex $st(keys) 1]]}
    set records [::QuickKeys::Apply [::OrCADQuickTools::Defaults] $overrides]
    set states {}
    foreach name $flags {lappend states $name [ReadFlag $st($name)]}
    return [list OrCADQuickTools-Workspace-1 [::QuickKeys::ChangeList $records 1] [Layout $st(layout)] $states]
}
proc ::QuickWorkspace::Encode {} {return [FromSnapshot [SnapshotAll]]}
proc ::QuickWorkspace::Decode {data} {
    variable flags
    if {[string length $data]>65536 || [llength $data]!=4 || [lindex $data 0] ne "OrCADQuickTools-Workspace-1"} {
        error "\u8BF7\u9009\u62E9\u6709\u6548\u7684 Quick Tools \u914D\u7F6E\u5305\u3002"
    }
    set keys [lindex $data 1]
    if {![llength $keys]} {error "\u5FEB\u6377\u952E\u6570\u636E\u7F3A\u5931\u3002"}
    set rows [::QuickKeys::Apply [::OrCADQuickTools::Defaults] $keys]
    set layout [Normalize [lindex $data 2]]
    set toggles [lindex $data 3]
    if {[llength $toggles] != 2*[llength $flags]} {error "\u5F00\u5173\u8BB0\u5F55\u4E0D\u5B8C\u6574\u3002"}
    foreach {name value} $toggles {
        if {[lsearch -exact $flags $name]<0 || [info exists seen($name)] || ($value ne "1" && $value ne "0")} {
            error "\u5F00\u5173\u914D\u7F6E\u4E2D\u5B58\u5728\u91CD\u590D\u9879\u6216\u65E0\u6548\u6570\u636E\u3002"
        }
        set seen($name) $value
    }
    set result {}
    foreach name $flags {lappend result $name $seen($name)}
    return [list OrCADQuickTools-Workspace-1 [::QuickKeys::ChangeList $rows 1] $layout $result]
}
proc ::QuickWorkspace::Diff {before after} {
    array set old [lindex $before 1]
    array set now [lindex $after 1]
    set lines {}
    foreach row [::OrCADQuickTools::Defaults] {
        set name [lindex $row 0]
        if {$old($name) ne $now($name)} {
            lappend lines [list [lindex $row 2] [::QuickKeys::Label $old($name)] [::QuickKeys::Label $now($name)]]
        }
    }
    foreach item [::OrCADQuickTools::Catalog] {set label([lindex $item 0]) [lindex $item 2]}
    foreach {side idx} {a 0 b 1} {
        set pos 0
        foreach row [lindex [lindex [list $before $after] $idx] 2] {
            set place($side,[lindex $row 0]) "\u9690\u85CF"
            if {[lindex $row 1]} {set place($side,[lindex $row 0]) "\u7B2C [incr pos] \u9879"}
        }
    }
    foreach row [lindex $after 2] {
        set id [lindex $row 0]
        if {$place(a,$id) ne $place(b,$id)} {
            lappend lines [list "\u5DE5\u5177\u680F \u00B7 $label($id)" $place(a,$id) $place(b,$id)]
        }
    }
    if {[lindex $before 2] ne [lindex $after 2] && [IDs [lindex $before 2]] eq [IDs [lindex $after 2]]} {
        lappend lines [list "\u9690\u85CF\u6309\u94AE\u987A\u5E8F" "\u672C\u673A\u987A\u5E8F" "\u5BFC\u5165\u987A\u5E8F"]
    }
    array set title {toolbar "\u663E\u793A\u5DE5\u5177\u680F" continuous "\u53CC\u51FB\u8FDE\u7EED" wheel "\u9F20\u6807\u5BFC\u822A\uFF08\u5171\u4EAB\uFF09" preview "\u5355\u51FB\u9884\u89C8\uFF08\u5171\u4EAB\uFF09" updates "\u81EA\u52A8\u68C0\u67E5\u66F4\u65B0"}
    array set oldFlag [lindex $before 3]
    foreach {id value} [lindex $after 3] {
        if {$value ne $oldFlag($id)} {
            lappend lines [list $title($id) [expr {$oldFlag($id) ? "\u5F00\u542F" : "\u5173\u95ED"}] [expr {$value ? "\u5F00\u542F" : "\u5173\u95ED"}]]
        }
    }
    return $lines
}
proc ::QuickWorkspace::Apply {snapshot data} {
    set after [Decode $data]
    set before [FromSnapshot $snapshot]
    if {[SnapshotAll] ne $snapshot} {error "\u672C\u5730\u8BBE\u7F6E\u5728\u9884\u89C8\u671F\u95F4\u5DF2\u66F4\u6539\uFF0C\u8BF7\u91CD\u65B0\u5BFC\u5165\u3002"}
    array set paths [Paths]
    array set initial $snapshot
    set todo {}
    if {[lindex $before 1] ne [lindex $after 1]} {
        set keys [::QuickKeys::Apply [::OrCADQuickTools::Defaults] [lindex $after 1]]
        lappend todo keys [::QuickKeys::Encode [::QuickKeys::ChangeList $keys]]
    }
    if {[lindex $before 2] ne [lindex $after 2]} {
        lappend todo layout [list OrCADQuickTools-Layout-1 [lindex $after 2]]
    }
    array set prev [lindex $before 3]
    foreach {name flag} [lindex $after 3] {
        if {$flag ne $prev($name)} {lappend todo $name $flag}
    }
    set restore {}
    if {[catch {
        foreach {name value} $todo {
            if {[Snapshot $paths($name)] ne $initial($name)} {error "\u5199\u5165\u671F\u95F4\u672C\u5730\u914D\u7F6E\u5DF2\u66F4\u6539\u3002"}
            ::QuickPreferences::Write $paths($name) $value
            set restore [linsert $restore 0 $name]
            set written($name) [list exists $value]
            if {[Snapshot $paths($name)] ne $written($name)} {error "\u914D\u7F6E\u56DE\u8BFB\u4E0D\u4E00\u81F4\u3002"}
        }
        if {[Encode] ne $after} {error "\u5BFC\u5165\u540E\u6838\u5BF9\u5931\u8D25\u3002"}
    } problem]} {
        set failures {}
        foreach name $restore {
            if {[catch {
                if {[Snapshot $paths($name)] ne $written($name)} {error "concurrent edit"}
                if {[lindex $initial($name) 0] eq "absent"} {
                    file delete -- $paths($name)
                } else {
                    ::QuickPreferences::Write $paths($name) [lindex $initial($name) 1]
                }
                if {[Snapshot $paths($name)] ne $initial($name)} {error "restore verification"}
            }]} {lappend failures $name}
        }
        if {[llength $failures]} {error "\u4EE5\u4E0B\u914D\u7F6E\u672A\u80FD\u81EA\u52A8\u6062\u590D\uFF0C\u8BF7\u68C0\u67E5 [join $failures {, }]\u3002"}
        error "\u5BFC\u5165\u4E2D\u6B62\uFF0C\u5DF2\u64A4\u56DE\u672C\u6B21\u5199\u5165\u3002$problem"
    }
    return [expr {[llength $todo]/2}]
}
proc ::QuickWorkspace::Preview {rows} {
    variable Accepted
    set Accepted 0; set w .oqtSettingsPreview
    ::QuickTable::Window $w "\u5BFC\u5165\u914D\u7F6E \u00B7 \u6838\u5BF9\u53D8\u66F4"
    if {[winfo exists $::QuickKeys::Window]} {wm transient $w $::QuickKeys::Window}
    pack [::QuickTable::Label $w.top.heading "\u5171 [llength $rows] \u9879\u53D8\u5316     \u5F53\u524D\u4FDD\u5B58\u7684\u8BBE\u7F6E \u2192 \u5BFC\u5165\u540E" 1] -side left
    pack [::QuickTable::Button $w.bar.ok "\u786E\u8BA4\u5BFC\u5165" {set ::QuickWorkspace::Accepted 1; destroy .oqtSettingsPreview} 1] -side right
    pack [::QuickTable::Button $w.bar.cancel "\u53D6\u6D88" [list destroy $w]] -side right -padx 5
    pack [::QuickTable::Create $w.table [list [list "\u9879\u76EE" 28 1] [list "\u5F53\u524D" 17] [list "\u5BFC\u5165\u540E" 17]] ""] -expand 1 -fill both
    ::QuickTable::SetRows $w.table $rows
    ::QuickTable::Status $w "\u786E\u8BA4\u540E\u8BF7\u91CD\u542F Capture\u3002\u9F20\u6807\u5BFC\u822A\u548C\u5355\u51FB\u9884\u89C8\u5F00\u5173\u7531\u4E24\u4E2A\u7248\u672C\u5171\u4EAB\u3002"
    ::QuickTable::Show $w 76 23 center 1
    if {[catch {grab set $w; focus $w.bar.cancel; tkwait window $w} reason]} {catch {destroy $w}; error $reason}
    return $Accepted
}
proc ::QuickWorkspace::Diagnostics {} {
    set tk "-"
    if {[info exists ::tk_patchLevel]} {set tk $::tk_patchLevel}
    set bits [expr {8*$::tcl_platform(wordSize)}]
    if {[info exists ::tcl_platform(pointerSize)]} {set bits [expr {8*$::tcl_platform(pointerSize)}]}
    set state $::QuickToolbar::State
    if {[lsearch -exact {idle inserting opening waiting loaded palette failed} $state]<0} {set state unknown}
    set count 0
    foreach item [::OrCADQuickTools::EffectiveActions] {if {[lindex $item 1] ne ""} {incr count}}
    set info [list "OrCAD Quick Tools v$::QuickToolsHelp::ToolsVersion ($::QuickToolsHelp::ReleaseVersion)" \
        "Tcl [info patchlevel] / Tk $tk / $bits bit" \
        "\u5DE5\u5177\u680F $state \u00B7 \u5DF2\u914D\u7F6E [llength [Visible]] \u4E2A\u6309\u94AE" \
        "\u5DF2\u7ED1\u5B9A $count \u00B7 \u6CE8\u518C\u5931\u8D25 [array size ::OrCADQuickTools::RejectedKeys]" \
        "\u8F85\u52A9\u7A0B\u5E8F [expr {[file isfile $::QuickUpdate::Helper] ? "\u5B58\u5728" : "\u672A\u627E\u5230"}]"]
    foreach {label val} [list "\u9F20\u6807\u5BFC\u822A" $::OrCADWheel::Enabled "\u8F85\u52A9\u8FDB\u7A0B" $::OrCADWheel::Running \
        "\u53CC\u51FB\u8FDE\u7EED" $::QuickPick::DoubleEnabled "\u53C2\u6570\u9884\u89C8" $::PartPreview::Enabled "\u542F\u52A8\u68C0\u67E5" $::QuickUpdate::Enabled] {
        lappend info "$label [expr {$val ? "\u5F00" : "\u5173"}]"
    }
    return [join $info "\n"]
}
proc ::QuickWorkspace::CheckDraft {} {
    variable Window
    if {[winfo exists $Window]} {error "\u8BF7\u5148\u4FDD\u5B58\u6216\u5173\u95ED\u5DE5\u5177\u680F\u5E03\u5C40\u7A97\u53E3\u3002"}
    if {[::QuickKeys::Changed]} {error "\u5FEB\u6377\u952E\u5C1A\u672A\u4FDD\u5B58\uFF0C\u8BF7\u5148\u4FDD\u5B58\u6216\u653E\u5F03\u4FEE\u6539\u3002"}
    if {[::QuickKeys::Snapshot] ne $::QuickKeys::LastFile} {error "\u5DF2\u4FDD\u5B58\u7684\u5FEB\u6377\u952E\u53D1\u751F\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u6253\u5F00\u8BBE\u7F6E\u3002"}
}
proc ::QuickWorkspace::Action {op} {
    set w $::QuickKeys::Window
    set errorCode [catch {Run $w $op} reason]
    if {$errorCode && [winfo exists $w]} {
        tk_messageBox -parent $w -type ok -icon warning -title "\u914D\u7F6E\u4E0E\u8BCA\u65AD" -message $reason
    }
}
proc ::QuickWorkspace::Run {w op} {
    if {$op eq "layout"} {Open; return}
    if {$op eq "diagnostic"} {
        set data [Diagnostics]
        clipboard clear -displayof $w
        clipboard append -displayof $w -- $data
        $w.note.info configure -text "\u8BCA\u65AD\u6458\u8981\u5DF2\u590D\u5236\u3002\u4EC5\u5305\u542B\u7248\u672C\u3001\u529F\u80FD\u72B6\u6001\u548C\u6570\u91CF\u3002"
        return
    }
    CheckDraft
    set types [list [list "Quick Tools \u914D\u7F6E" .oqtsettings]]
    if {$op eq "export"} {
        set path [tk_getSaveFile -parent $w -title "\u5BFC\u51FA\u5DF2\u4FDD\u5B58\u7684\u914D\u7F6E" -filetypes $types \
            -defaultextension .oqtsettings -initialfile "OrCADQuickTools.oqtsettings"]
        if {$path eq ""} {return}
        if {![string equal -nocase [file extension $path] .oqtsettings]} {error "\u8BF7\u4F7F\u7528 .oqtsettings \u6269\u5C55\u540D\u3002"}
        CheckDraft
        ::QuickPreferences::Write $path [Encode]
        $w.note.info configure -text "\u5DF2\u5BFC\u51FA\u5FEB\u6377\u952E\u3001\u5DE5\u5177\u680F\u5E03\u5C40\u548C\u529F\u80FD\u5F00\u5173\u3002"
    } elseif {$op eq "import"} {
        set path [tk_getOpenFile -parent $w -title "\u5BFC\u5165 Quick Tools \u914D\u7F6E" -filetypes $types]
        if {$path eq ""} {return}
        set data [Decode [::QuickPreferences::Read $path]]
        set snapshot [SnapshotAll]
        set rows [Diff [FromSnapshot $snapshot] $data]
        if {![llength $rows]} {$w.note.info configure -text "\u914D\u7F6E\u4E0E\u672C\u673A\u4E00\u81F4\uFF0C\u65E0\u9700\u5BFC\u5165\u3002"; return}
        if {![Preview $rows]} {return}
        CheckDraft
        Apply $snapshot $data
        tk_messageBox -parent $w -type ok -icon info -title "\u914D\u7F6E\u5DF2\u5BFC\u5165" \
            -message "\u914D\u7F6E\u5DF2\u4FDD\u5B58\u3002\u8BF7\u91CD\u542F Capture \u540E\u4F7F\u7528\u65B0\u8BBE\u7F6E\u3002"
        destroy $w
    }
}
# END MODULE: 22 WORKSPACE PREFERENCES AND DIAGNOSTICS

# ============================================================================
# BEGIN MODULE: 23 READ-ONLY BOM COMPARISON
# Development source: src/OrCADBomCompare.tcl
# ============================================================================
# Read-only BOM comparison. No imported text is treated as Tcl, a command
# name, an Excel expression, or a Capture attribute name.
namespace eval ::QuickBom {
    variable w .oqtBom
    variable Helper [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]
    variable sourceRows; variable heading; variable columns
    variable selection; variable accepted
    variable token; variable source; variable path; variable sheet
    variable records; variable mapping; variable query; variable mode; variable shown
    variable ignoreCase 0; variable rcEquiv 0
    variable categories {ref value footprint mpn maker}
    variable labels
    array set labels {ref "\u4F4D\u53F7" value "Value" footprint "\u5C01\u88C5" mpn "\u5382\u5BB6\u578B\u53F7" maker "\u5382\u5BB6"}
    variable aliases
    array set aliases {
        ref {Reference References Ref RefDes {Ref Des} {Part Reference} Designator Designators
             {Reference Designator} {Reference Designators} {Ref. Des.} "\u4F4D\u53F7" "\u5143\u4EF6\u4F4D\u53F7" "\u5668\u4EF6\u4F4D\u53F7" "\u4F4D\u7F6E" "\u5143\u4EF6\u4F4D\u7F6E" "\u53C2\u8003\u7F16\u53F7" "\u6807\u53F7"}
        value {Value {Part Value} {Component Value} "\u503C" "\u53C2\u6570" "\u5143\u4EF6\u503C" "\u5668\u4EF6\u503C" "\u6807\u79F0\u503C" "\u89C4\u683C\u503C"}
        footprint {{PCB Footprint} Footprint Package {PCB Package} "\u5C01\u88C5" "\u5C01\u88C5\u89C4\u683C" "\u5C01\u88C5\u540D\u79F0" "PCB\u5C01\u88C5"}
        mpn {{Manufacturer P/N} {Manufacturer Part Number} MPN {Mfr Part Number} {Mfr P/N} {Mfr Part #}
             "\u5382\u5BB6\u578B\u53F7" "\u5382\u5546\u578B\u53F7" "\u5236\u9020\u5546\u578B\u53F7" "\u5236\u9020\u5546\u6599\u53F7" "\u539F\u5382\u578B\u53F7" "\u539F\u5382\u6599\u53F7" "\u578B\u53F7"}
        maker {Manufacturer MFR {Manufacturer Name} "\u5382\u5BB6" "\u5236\u9020\u5546" "\u5382\u5546" "\u54C1\u724C"}
    }
}
proc ::QuickBom::Unhex {str} {
    if {[string length $str]%2 || [regexp {[^0-9a-f]} $str]} {error "BOM \u6570\u636E\u7F16\u7801\u9519\u8BEF\u3002"}
    return [encoding convertfrom utf-8 [binary format H* $str]]
}
proc ::QuickBom::ReadFile {file sheetIndex} {
    variable Helper
    if {![file isfile $file]} {error "\u627E\u4E0D\u5230\u6240\u9009 BOM \u6587\u4EF6\u3002"}
    if {![file isfile $Helper] || [catch {set payload [exec $Helper --bom-read [file nativename [file normalize $file]] $sheetIndex]}]} {
        error "\u8BFB\u53D6\u672A\u5B8C\u6210\uFF0C\u8BF7\u68C0\u67E5\u540C\u76EE\u5F55\u4E2D\u7684\u914D\u5957\u7A0B\u5E8F\u662F\u5426\u4E3A\u5F53\u524D\u7248\u672C\u3002"
    }
    set lines [split [string map [list "\r" ""] $payload] "\n"]
    if {[lindex $lines 0] ne "OQTBOM1" || [lindex $lines end] ne "END"} {error "BOM \u6570\u636E\u63A5\u6536\u4E0D\u5B8C\u6574\uFF0C\u8BF7\u68C0\u67E5\u914D\u5957\u7A0B\u5E8F\u3002"}
    set start [split [lindex $lines 1] "\t"]
    switch -- [lindex $start 0] {
        E {
            switch -- [lindex $start 1] {
                LIMIT {error "BOM \u592A\u5927\u3002\u8BF7\u590D\u5236\u9700\u8981\u7684\u5217\u5206\u6279\u68C0\u67E5\uFF0C\u6216\u53E6\u5B58\u4E3A\u8F83\u5C0F\u7684\u5DE5\u4F5C\u8868\u3002"}
                FILE {error "\u6587\u4EF6\u65E0\u6CD5\u8BFB\u53D6\u3002\u8BF7\u68C0\u67E5\u662F\u5426\u88AB\u9501\u5B9A\u6216\u7F3A\u5C11\u6743\u9650\u3002"}
                EXT {error "\u652F\u6301 XLSX\u3001CSV\u3001TSV\u3002\u65E7\u7248 XLS \u53EF\u590D\u5236\u8868\u683C\u540E\u7C98\u8D34\u3002"}
                default {error "\u8868\u683C\u7ED3\u6784\u6216\u7F16\u7801\u65E0\u6CD5\u8BC6\u522B\u3002\u8BF7\u53E6\u5B58\u4E3A XLSX \u6216\u590D\u5236\u8868\u683C\u7C98\u8D34\u3002"}
            }
        }
        T {return [list {} [Delimited [Unhex [lindex $start 1]]]]}
        S {}
        default {error "\u65E0\u6CD5\u8BC6\u522B\u7684 BOM \u8BFB\u53D6\u7ED3\u679C\u3002"}
    }
    set tabs {}
    foreach cell [lrange $start 1 end] {lappend tabs [Unhex $cell]}
    set rows {}; set last 0
    foreach line [lrange $lines 2 end-1] {
        set parts [split $line "\t"]
        set n [lindex $parts 1]
        if {[lindex $parts 0] ne "R" || ![string is integer -strict $n] || $n<=$last} {error "\u8868\u683C\u884C\u53F7\u65E0\u6548\u3002"}
        set last $n; set data {}; set issues {}
        foreach item [lrange $parts 2 end] {
            switch -- $item {
                !formula {set why "\u516C\u5F0F"}
                !error {set why "\u9519\u8BEF\u503C"}
                !format {set why "\u7279\u6B8A\u683C\u5F0F"}
                default {lappend data [Unhex $item]; continue}
            }
            lappend issues [llength $data] $why
            lappend data ""
        }
        lappend rows [list $n $data $issues]
    }
    return [list $tabs $rows]
}
proc ::QuickBom::Separator {text} {
    # Reference lists may contain many more commas than the column delimiter.
    # Prefer a separator that actually splits a recognizable header row.
    set sample [string range $text 0 8191]
    set winner ","; set best 0
    foreach line [lrange [split $sample "\n"] 0 99] {
        foreach ch [list "\t" "," ";"] {
            if {[string first $ch $line]<0} {continue}
            set fields {}
            foreach v [split $line $ch] {lappend fields [string trim $v " \""]}
            set score 0
            foreach {id ix} [Guess $fields] {
                if {$ix<0} {continue}
                incr score
                if {$id eq "ref"} {incr score 8}
            }
            if {$score>$best} {set winner $ch; set best $score}
            if {$score>=10} {return $ch}
        }
    }
    if {$best} {return $winner}
    if {[string first "\t" $sample]>=0} {return "\t"}
    if {[regexp -all {;} $sample]>[regexp -all {,} $sample]} {return ";"}
    return ","
}
proc ::QuickBom::Delimited {text} {
    if {[string length $text]>4194304} {error "\u7C98\u8D34\u5185\u5BB9\u8FC7\u957F\uFF0C\u8BF7\u5206\u6279\u6BD4\u8F83\u3002"}
    set text [string trimleft [string map [list "\r\n" "\n" "\r" "\n"] $text] "\uFEFF"]
    if {[string trim $text] eq ""} {error "\u6CA1\u6709\u53EF\u7528\u7684\u8868\u683C\u6570\u636E\uFF0C\u8BF7\u8FDE\u540C\u8868\u5934\u590D\u5236\u3002"}
    set sep [Separator $text]
    append text "\n"
    set pos 0; set line 1; set start 1; set n [string length $text]
    set pattern [format {[%s\n]} $sep]
    set row {}; set issues {}; set rows {}; set total 0
    while {$pos < $n} {
        if {[string index $text $pos] eq "\""} {
            incr pos
            set value ""
            while {1} {
                set end [string first "\"" $text $pos]
                if {$end<0} {error "\u7B2C $start \u884C\u5F15\u53F7\u6CA1\u6709\u6210\u5BF9\u51FA\u73B0\u3002"}
                append value [string range $text $pos [expr {$end-1}]]
                set pos [expr {$end+1}]
                if {[string index $text $pos] ne "\""} {break}
                append value "\""; incr pos
            }
            incr line [regexp -all {\n} $value]
            if {$sep ne [string index $text $pos] && [string index $text $pos] ne "\n"} {
                error "\u7B2C $start \u884C\u5F15\u7528\u7B26\u53F7\u540E\u5B58\u5728\u989D\u5916\u5185\u5BB9\u3002"
            }
        } else {
            if {![regexp -indices -start $pos $pattern $text idx]} {error "\u7B2C $start \u884C\u65E0\u6CD5\u8BFB\u53D6\u3002"}
            set end [lindex $idx 0]
            set value [string range $text $pos [expr {$end-1}]]
            set pos $end
        }
        set value [string trim $value]
        if {[string length $value]>32767 || [llength $row]>=256 || [incr total]>220000} {error "\u8868\u683C\u8FC7\u5927\u6216\u5305\u542B\u5F02\u5E38\u957F\u7684\u6587\u672C\uFF0C\u8BF7\u5206\u6279\u5BF9\u6BD4\u3002"}
        if {[string index $value 0] eq "="} {lappend issues [llength $row] "\u516C\u5F0F\u6587\u672C"; set value ""}
        lappend row $value
        if {[string index $text $pos] eq "\n"} {
            if {[llength $issues] || [string trim [join $row ""]] ne ""} {
                if {[llength $rows]>=30000} {error "\u8BB0\u5F55\u8D85\u51FA 30000 \u884C\uFF0C\u8BF7\u5206\u6279\u68C0\u67E5\u3002"}
                lappend rows [list $start $row $issues]
            }
            incr line; set start $line; set row {}; set issues {}
        }
        incr pos
    }
    return $rows
}
proc ::QuickBom::HeaderKey {str} {
    regsub -all {[-_ \t./:#\uFF1A\u3000]+} [string tolower [string trim $str]] {} str
    return $str
}
proc ::QuickBom::Guess {cells} {
    variable categories; variable aliases
    foreach field $categories {
        foreach name $aliases($field) {set lookup([HeaderKey $name]) $field}
    }
    set i -1
    foreach cell $cells {
        incr i
        set key [HeaderKey $cell]
        if {$key eq "" || ![info exists lookup($key)]} {continue}
        set field $lookup($key)
        if {[info exists guess($field)]} {set guess($field) -1} else {set guess($field) $i}
    }
    set result {}
    foreach field $categories {
        if {![info exists guess($field)]} {set guess($field) -1}
        lappend result $field $guess($field)
    }
    return $result
}
proc ::QuickBom::FindHeading {rows} {
    set best -1; set top 0; set i -1
    foreach row [lrange $rows 0 99] {
        incr i
        set score 0
        foreach {key idx} [Guess [lindex $row 1]] {
            if {$idx<0} {continue}
            incr score
            if {$key eq "ref"} {incr score 8}
        }
        if {$score>$best} {set best $score; set top $i}
    }
    return $top
}
proc ::QuickBom::Validate {pairs maxcol} {
    variable categories
    array set map $pairs
    if {![info exists map(ref)] || $map(ref)<0} {error "\u8BF7\u6307\u5B9A BOM \u4F4D\u53F7\u5217\u3002"}
    set result {}
    foreach field $categories {
        if {![info exists map($field)] || $map($field)==-1} {continue}
        set index $map($field)
        if {![string is integer -strict $index] || $index<0 || $index>=$maxcol} {error "\u6240\u9009\u7684 BOM \u5217\u65E0\u6548\u3002"}
        if {[info exists used($index)]} {error "\u540C\u4E00\u5217\u4E0D\u80FD\u6620\u5C04\u5230\u591A\u4E2A\u5C5E\u6027\u3002"}
        set used($index) 1
        lappend result $field $index
    }
    if {[llength $result]<4} {error "\u8BF7\u81F3\u5C11\u9009\u62E9\u4E00\u4E2A\u8981\u6838\u5BF9\u7684\u53C2\u6570\u5217\u3002"}
    return $result
}
proc ::QuickBom::ReadFields {} {
    foreach {val footprint} [::QuickParts::SummaryFields] break
    set fields(value) $val; set fields(footprint) $footprint
    set fields(mpn) [list MPN {{Manufacturer P/N} MPN {Manufacturer Part Number} {Mfr Part Number} "\u5382\u5BB6\u578B\u53F7"} ""]
    set fields(maker) [list Manufacturer {Manufacturer MFR} ""]
    foreach field [::QuickParts::Fields] {
        foreach alias [lindex $field 1] {
            if {[string equal -nocase $alias MPN] || [string equal -nocase $alias "Manufacturer P/N"]} {set fields(mpn) $field}
            if {[string equal -nocase $alias Manufacturer]} {set fields(maker) $field}
        }
    }
    return [array get fields]
}
proc ::QuickBom::Issue {row idx} {
    foreach {col why} [lindex $row 2] {if {$col==$idx} {return $why}}
    return ""
}
proc ::QuickBom::Cell {row idx} {return [string trim [lindex $row 1 $idx]]}
proc ::QuickBom::Row {state ref target field designValue bomValue numbers note {criteria {}}} {
    set location ""
    if {[llength $target]} {set location [join [lindex $target 0] " / "]}
    return [list [list $state $ref $location $field $designValue $bomValue $numbers $note] $target $criteria]
}
proc ::QuickBom::Numbers {rows} {
    set numbers {}
    foreach r [lrange $rows 0 11] {lappend numbers [lindex $r 0]}
    if {[llength $rows]>12} {lappend numbers "... ([llength $rows])"}
    return [join $numbers ", "]
}
proc ::QuickBom::ParseRC {raw} {
    set s [string trim $raw]
    if {$s eq "" || [string match "* *" $s] || [string match "*\t*" $s]} {return {}}
    set s [string map [list "\u03A9" "Ohm" "\u2126" "Ohm" "\u00B5" "u" "\u03BC" "u" "\u039C" "M"] $s]
    set kind ""; set scale 1.0; set num ""
    if {[regexp {^([0-9]+)(m|r|R|k|K|M)([0-9]+)$} $s _ a u b]} {
        set num "$a.$b"
        set kind res
        switch -exact -- $u {
            m {set scale 0.001}
            r - R {set scale 1.0}
            k - K {set scale 1000.0}
            M {set scale 1000000.0}
        }
    } elseif {[regexp {^([0-9]+)(p|n|u|U)([0-9]+)$} $s _ a u b]} {
        set num "$a.$b"
        set kind cap
        switch -exact -- $u {
            p {set scale 1.0}
            n {set scale 1000.0}
            u - U {set scale 1000000.0}
        }
    } elseif {[regexp {^([0-9]+(?:\.[0-9]+)?)(m(?:Ohm|ohm|OHM|R|r)|(?:Ohm|ohm|OHM|R|r)|[kK](?:Ohm|ohm|OHM|R|r)?|(?:M|MEG|Meg|meg)(?:Ohm|ohm|OHM|R|r)?)$} $s _ num u]} {
        set kind res
        if {[string match "m*" $u]} {
            set scale 0.001
        } elseif {[string match -nocase "k*" $u]} {
            set scale 1000.0
        } elseif {[string match "M*" $u] || [string match -nocase "meg*" $u]} {
            set scale 1000000.0
        } else {
            set scale 1.0
        }
    } elseif {[regexp {^([0-9]+(?:\.[0-9]+)?)(pF|pf|PF|p|nF|nf|NF|n|uF|uf|UF|u|U|mF)$} $s _ num u]} {
        set kind cap
        if {[string match -nocase "p*" $u]} {
            set scale 1.0
        } elseif {[string match -nocase "n*" $u]} {
            set scale 1000.0
        } elseif {[string match -nocase "u*" $u]} {
            set scale 1000000.0
        } elseif {$u eq "mF"} {
            set scale 1000000000.0
        }
    } else {
        return {}
    }
    if {[scan $num %f val] != 1 || $val < 0} {return {}}
    set scaled [expr {$val * $scale}]
    return [list $kind [format "%.6g" $scaled]]
}
proc ::QuickBom::EqualValues {field actual wanted} {
    variable ignoreCase; variable rcEquiv
    if {$actual eq $wanted} {return exact}
    if {$rcEquiv && $field eq "value"} {
        set pa [ParseRC $actual]
        if {[llength $pa] && $pa eq [ParseRC $wanted]} {return rc}
    }
    if {$ignoreCase && [string equal -nocase $actual $wanted]} {return nocase}
    return ""
}
proc ::QuickBom::Reapply {} {
    variable mapping
    if {[llength $mapping]} {Do refresh}
}
proc ::QuickBom::Compare {owner table head pairs} {
    variable labels; variable w
    if {![string is integer -strict $head] || $head<0 || $head>=[llength $table]-1} {error "\u8BF7\u8F93\u5165\u5305\u542B\u8868\u5934\u548C\u6570\u636E\u884C\u7684 BOM\u3002"}
    set pairs [Validate $pairs [llength [lindex $table $head 1]]]
    array set col $pairs
    set results {}; set valid 0
    foreach r [lrange $table [expr {$head+1}] end] {
        set number [lindex $r 0]; set ref [Cell $r $col(ref)]; set why [Issue $r $col(ref)]
        if {$why ne "" || $ref eq ""} {
            set meaningful 0
            foreach {id ix} $pairs {if {[Issue $r $ix] ne "" || [Cell $r $ix] ne ""} {set meaningful 1; break}}
            if {$meaningful} {
                if {$why eq ""} {set why "\u7A7A\u767D"}
                lappend results [Row "\u5F85\u6838\u5B9E" "" {} "\u4F4D\u53F7" "" "" $number "BOM \u4F4D\u53F7\u4E3A$why"]
            }
            continue
        }
        if {[string length $ref]>32767} {error "BOM \u7B2C $number \u884C\u4F4D\u53F7\u8FC7\u957F\u3002"}
        regsub -all {[\s,;\uFF0C\uFF1B\u3001\u00A0\u3000]+} $ref " " ref
        foreach token [split $ref " "] {
            set key [string toupper [string trim $token "\""]]
            if {$key eq ""} {continue}
            if {[incr valid]>50000} {error "BOM \u8D85\u8FC7 50000 \u4E2A\u4F4D\u53F7\uFF0C\u8BF7\u5206\u6279\u6838\u5BF9\u3002"}
            if {[string length $key]>160 || [string first "?" $key]>=0 || [regexp {[0-9][~\uFF5E\-][A-Za-z_]*[0-9]} $key]} {
                lappend results [Row "\u5F85\u6838\u5B9E" $key {} "\u4F4D\u53F7" "" "" $number "\u8303\u56F4\u6216\u672A\u7F16\u53F7\u9879\uFF0C\u8BF7\u5C55\u5F00\u4E3A\u5355\u72EC\u7684\u4F4D\u53F7"]
                continue
            }
            lappend bom($key) $r
            set all($key) 1
        }
    }
    if {![array size bom]} {error "\u8868\u5934\u4E0B\u6CA1\u6709\u53EF\u6838\u5BF9\u7684\u4F4D\u53F7\u3002\u8BF7\u68C0\u67E5\u6240\u9009\u5DE5\u4F5C\u8868\u3001\u8868\u5934\u548C\u4F4D\u53F7\u5217\u3002"}
    set page [lindex [::QuickParts::Current $owner] 1]
    array set fields [ReadFields]
    set designCount 0
    set allPages [::QuickParts::Pages $page all]
    set totalPages [llength $allPages]
    set pageIdx 0
    foreach pair $allPages {
        incr pageIdx
        if {[winfo exists $w.status]} {
            ::QuickTable::Status $w "\u6B63\u5728\u626B\u63CF\u539F\u7406\u56FE\u7B2C $pageIdx / $totalPages \u9875\u2026"
            update idletasks
        }
        foreach {pageKey p} $pair break
        foreach part [::QuickParts::Parts $p] {
            if {[incr designCount]>50000} {error "\u8BBE\u8BA1\u8FC7\u5927\uFF0C\u8BF7\u7F29\u5C0F\u6838\u5BF9\u8303\u56F4\u3002"}
            set ref [string trim [::PageReferenceFix::GetReference $part]]
            set key [string toupper $ref]
            set target [list $pageKey [::QuickToolsDbo::Read $part GetId] $ref]
            if {$key eq "" || [string first "?" $key]>=0} {
                lappend results [Row "\u5F85\u6838\u5B9E" $ref $target "\u4F4D\u53F7" "" "" "" "\u539F\u7406\u56FE\u4F4D\u53F7\u4E3A\u7A7A\u6216\u672A\u7F16\u53F7"]
                continue
            }
            set criteria {}; set values {}
            if {[info exists bom($key)]} {
                foreach {id ix} $pairs {
                    if {$id eq "ref"} {continue}
                    set value [::QuickParts::Field $part $fields($id)]
                    lappend criteria [list $fields($id) $value allowEmpty]
                    lappend values $id [string trim $value]
                }
            }
            lappend design($key) [list $target $values $criteria]
            set all($key) 1
        }
    }
    if {[lindex [::QuickParts::Current $owner] 1] ne $page} {error "\u6D3B\u52A8\u9875\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u5BF9\u6BD4\u3002"}
    foreach key [lsort -dictionary [array names all]] {
        if {[llength $results]>80000} {error "\u5BF9\u6BD4\u8BB0\u5F55\u8FC7\u591A\uFF0C\u8BF7\u51CF\u5C11\u53C2\u6570\u5217\u540E\u91CD\u8BD5\u3002"}
        set br {}; set dr {}
        if {[info exists bom($key)]} {set br $bom($key)}
        if {[info exists design($key)]} {set dr $design($key)}
        set numbers [Numbers $br]
        if {[llength $br]>1} {
            if {![llength $dr]} {set dr [list [list {} {} {}]]}
            foreach item $dr {
                lappend results [Row "\u91CD\u590D" $key [lindex $item 0] "\u4F4D\u53F7" "" "" $numbers \
                    "BOM \u6709 [llength $br] \u5904\u76F8\u540C\u4F4D\u53F7\uFF0C\u8BF7\u6838\u5B9E\u884C\u53F7\u540E\u91CD\u65B0\u5BF9\u6BD4" [lindex $item 2]]
            }
            continue
        }
        if {![llength $dr]} {
            set details {}
            foreach {id ix} $pairs {
                if {$id ne "ref"} {lappend details "$labels($id)=[Cell [lindex $br 0] $ix]"}
            }
            lappend results [Row "\u4EC5 BOM" $key {} "\u4F4D\u53F7" "" "" $numbers "\u672A\u627E\u5230\u540C\u540D\u5668\u4EF6    [join $details {  }]"]
            continue
        }
        if {[llength $dr]>1} {
            foreach item $dr {
                lappend results [Row "\u5F85\u6838\u5B9E" $key [lindex $item 0] "\u4F4D\u53F7" "" "" $numbers \
                    "\u540C\u540D\u5668\u4EF6\u6709 [llength $dr] \u4E2A\u5355\u5143\uFF0C\u8BF7\u6838\u5B9E\u8DE8\u9875\u5355\u5143\u6216\u91CD\u53F7" [lindex $item 2]]
            }
            continue
        }
        foreach {target values criteria} [lindex $dr 0] break
        if {![llength $br]} {
            lappend results [Row "\u4EC5\u539F\u7406\u56FE" $key $target "\u4F4D\u53F7" "" "" "" "BOM \u65E0\u6B64\u9879\uFF0C\u8BF7\u6838\u5B9E\u672A\u88C5\u4EF6\u6216\u6392\u9664\u9879"]
            continue
        }
        set r [lindex $br 0]
        foreach {id actual} $values {
            set wanted [Cell $r $col($id)]
            set issue [Issue $r $col($id)]
            if {$issue ne ""} {
                set state "\u5F85\u6838\u5B9E"; set note "BOM \u4E3A$issue\uFF0C\u8BF7\u590D\u5236\u4E3A\u503C\u518D\u6838\u5BF9"
            } elseif {$actual eq "" && $wanted eq ""} {
                set state "\u5F85\u6838\u5B9E"; set note "\u4E24\u4FA7\u5747\u65E0\u53EF\u8BFB\u503C"
            } elseif {$actual eq "" || $wanted eq ""} {
                set state "\u7F3A\u9879"; set note [expr {$actual eq "" ? "\u539F\u7406\u56FE\u5C5E\u6027\u4E3A\u7A7A\u6216\u4E0D\u53EF\u8BFB\u53D6" : "BOM \u5355\u5143\u683C\u4E3A\u7A7A"}]
            } else {
                set eqMode [EqualValues $id $actual $wanted]
                if {$eqMode eq "exact"} {
                    set state "\u4E00\u81F4"; set note ""
                } elseif {$eqMode eq "rc"} {
                    set state "\u4E00\u81F4"; set note "\u963B\u5BB9\u503C\u7B49\u4EF7"
                } elseif {$eqMode eq "nocase"} {
                    set state "\u4E00\u81F4"; set note "\u5FFD\u7565\u5927\u5C0F\u5199\u4E00\u81F4"
                } else {
                    set state "\u5DEE\u5F02"; set note "\u6587\u672C\u4E0D\u540C"
                }
            }
            lappend results [Row $state $key $target $labels($id) $actual $wanted $numbers $note $criteria]
        }
    }
    return $results
}
# Header and column selection happens before any design scan.
proc ::QuickBom::SetColumn {field index} {
    variable selection; variable columns
    set selection($field) $index
    set caption "\u4E0D\u6BD4\u8F83"
    if {$field eq "ref"} {set caption "\u8BF7\u9009\u62E9"}
    if {$index>=0} {set caption "[expr {$index+1}]  [lindex $columns $index]"}
    .oqtBomMap.top.fields.b$field configure -text $caption
}
proc ::QuickBom::SetHeader {idx} {
    variable heading; variable sourceRows; variable columns; variable categories
    set heading $idx
    set h .oqtBomMap
    set row [lindex $sourceRows $idx]
    set columns [lindex $row 1]
    array set guess [Guess $columns]
    $h.top.chooser.header configure -text "\u7B2C [lindex $row 0] \u884C"
    foreach id $categories {
        set m $h.top.fields.b$id.m
        $m delete 0 end
        if {$id ne "ref"} {$m add command -label "\u4E0D\u6BD4\u8F83" -command [list ::QuickBom::SetColumn $id -1]}
        set i -1
        foreach col $columns {
            incr i
            set text [string range [::QuickTable::Clean $col] 0 44]
            set first [::QuickTable::Clean [lindex $sourceRows [expr {$idx+1}] 1 $i]]
            if {$first ne ""} {append text "    \u00B7    [string range $first 0 24]"}
            $m add command -label "[expr {$i+1}]  $text" -command [list ::QuickBom::SetColumn $id $i] \
                -columnbreak [expr {$i>0 && !($i%22)}]
        }
        SetColumn $id $guess($id)
    }
    set preview {}
    set i 0
    foreach col $columns {
        set line [list [expr {$i+1}] [::QuickTable::Clean $col]]
        for {set k 1} {$k<=3} {incr k} {
            set r [lindex $sourceRows [expr {$idx+$k}]]
            set issue [Issue $r $i]
            if {$issue ne ""} {lappend line "($issue)"} else {lappend line [::QuickTable::Clean [Cell $r $i]]}
        }
        lappend preview $line
        incr i
    }
    ::QuickTable::SetRows $h.table $preview
    ::QuickTable::Status $h "\u8BF7\u9009\u62E9\u4F4D\u53F7\u548C\u81F3\u5C11\u4E00\u9879\u53C2\u6570\u3002\u7A7A\u767D\u5C5E\u6027\u548C\u516C\u5F0F\u5C06\u5355\u72EC\u63D0\u793A\u3002"
}
proc ::QuickBom::ButtonMenu {p width} {
    menubutton $p -menu $p.m -font $::QuickTable::face -width $width -anchor w -indicatoron 1 \
        -relief flat -background #eaf1fa -foreground #10447c -padx 6 -pady 4 -cursor hand2
    menu $p.m -tearoff 0 -font $::QuickTable::face
    return $p
}
proc ::QuickBom::Mapped {} {
    variable accepted; variable selection; variable heading; variable columns
    if {[catch {set pairs [Validate [array get selection] [llength $columns]]} reason]} {
        ::QuickTable::Status .oqtBomMap $reason 1; return
    }
    set accepted [list $heading $pairs]
    destroy .oqtBomMap
}
proc ::QuickBom::Map {rows} {
    variable accepted; variable sourceRows; variable labels; variable categories; variable w
    if {[llength $rows]<2} {error "\u8868\u683C\u6CA1\u6709\u6570\u636E\u3002\u8BF7\u8FDE\u540C\u8868\u5934\u548C\u81F3\u5C11\u4E00\u884C\u5668\u4EF6\u4FE1\u606F\u4E00\u8D77\u5BFC\u5165\u3002"}
    set sourceRows $rows; set accepted {}
    set h .oqtBomMap
    ::QuickTable::Window $h "BOM \u5BF9\u6BD4 \u00B7 \u9009\u62E9\u8868\u5934\u548C\u53C2\u6570"
    wm transient $h $w
    set a $h.top.chooser; set f $h.top.fields
    frame $a -bg white; frame $f -bg white
    pack $a $f -side top -fill x -pady 3
    pack [::QuickTable::Label $a.label "\u8868\u5934" 1] -side left
    pack [ButtonMenu $a.header 11] -side left -padx 6
    pack [::QuickTable::Label $a.note "\u4E0B\u65B9\u6309\u5217\u663E\u793A\u524D\u4E09\u6761\u6837\u672C"] -side left -padx 5
    set i -1
    foreach row [lrange $rows 0 99] {
        incr i
        if {$i>=[llength $rows]-1} {break}
        set snippet [string range [::QuickTable::Clean [join [lindex $row 1] { }]] 0 35]
        $a.header.m add command -label "[lindex $row 0]    $snippet" -command [list ::QuickBom::SetHeader $i] -columnbreak [expr {$i>0 && !($i%22)}]
    }
    set i 0
    foreach id $categories {
        set x [expr {2*($i%2)}]; set y [expr {$i/2}]
        grid [::QuickTable::Label $f.l$id $labels($id)] -row $y -column $x -sticky w
        grid [ButtonMenu $f.b$id 16] -row $y -column [expr {$x+1}] -sticky ew -padx 7 -pady 2
        incr i
    }
    grid columnconfigure $f 1 -weight 1
    grid columnconfigure $f 3 -weight 1
    pack [::QuickTable::Button $h.bar.ok "\u5F00\u59CB\u5BF9\u6BD4" ::QuickBom::Mapped 1] -side right
    pack [::QuickTable::Button $h.bar.cancel "\u53D6\u6D88" [list destroy $h]] -side right -padx 6
    set cols [list [list "\u5217" 5] [list "\u8868\u5934" 16 1] [list "\u6837\u672C 1" 13 1] [list "\u6837\u672C 2" 13 1] [list "\u6837\u672C 3" 13 1]]
    pack [::QuickTable::Create $h.table $cols ""] -fill both -expand 1
    if {[catch {
        SetHeader [FindHeading $rows]
        ::QuickTable::Show $h 82 26 center 1
        grab set $h; focus $h.bar.ok; tkwait window $h
    } reason]} {catch {destroy $h}; set sourceRows {}; error $reason}
    set sourceRows {}
    return $accepted
}
proc ::QuickBom::ChooseSheet {tabs} {
    variable w; variable selectedSheet
    if {[llength $tabs]<=1} {return 0}
    set selectedSheet -1; set d .oqtBomSheet
    ::QuickTable::Window $d "BOM \u5BF9\u6BD4 \u00B7 \u9009\u62E9\u5DE5\u4F5C\u8868"
    wm transient $d $w
    pack [::QuickTable::Label $d.top.label "\u8BF7\u9009\u62E9 BOM \u6240\u5728\u5DE5\u4F5C\u8868" 1] -side left
    pack [::QuickTable::Button $d.bar.open "\u6253\u5F00" [list ::QuickTable::Activate $d.table] 1] -side right
    pack [::QuickTable::Button $d.bar.cancel "\u53D6\u6D88" [list destroy $d]] -side right -padx 4
    pack [::QuickTable::Create $d.table [list [list "\u5E8F\u53F7" 8] [list "\u5DE5\u4F5C\u8868" 20 1]] ::QuickBom::Sheet] -fill both -expand 1
    set rows {}; set n 0
    foreach tab $tabs {lappend rows [list [incr n] $tab]}
    ::QuickTable::SetRows $d.table $rows
    ::QuickTable::Status $d "\u53EA\u5217\u51FA\u53EF\u89C1\u5DE5\u4F5C\u8868\u3002"
    ::QuickTable::Show $d 46 19 center 1
    if {[catch {grab set $d; focus $d.table.body; tkwait window $d} why]} {catch {destroy $d}; error $why}
    return $selectedSheet
}
proc ::QuickBom::Sheet {i} {variable selectedSheet; set selectedSheet $i; destroy .oqtBomSheet}
proc ::QuickBom::Read {how} {
    variable w; variable sheet; variable token; variable records; variable mapping; variable source; variable path
    variable mode; variable query
    ::QuickParts::Current $token
    set file ""; set title "\u526A\u8D34\u677F"; set selection $mapping
    if {$how eq "paste"} {
        if {[catch {clipboard get -displayof $w} data]} {error "\u8BF7\u5148\u5728 Excel \u4E2D\u590D\u5236\u8868\u5934\u548C\u6570\u636E\u884C\u3002"}
        set rows [Delimited $data]
    } elseif {$how eq "file"} {
        set types [list [list "BOM \u8868\u683C" {.xlsx .csv .tsv .txt}] [list "Excel" {.xlsx}] [list "CSV / TSV" {.csv .tsv .txt}]]
        set file [tk_getOpenFile -parent $w -filetypes $types -title "\u9009\u62E9 BOM \u8868\u683C"]
        if {$file eq ""} {return}
        set title [file tail $file]
        set selected 0
        if {[string equal -nocase [file extension $file] .xlsx]} {
            $w configure -cursor watch
            ::QuickTable::Status $w "\u6B63\u5728\u8BFB\u53D6 BOM \u8868\u683C\uFF0C\u8BF7\u7A0D\u5019\u2026"
            update idletasks
            set names [lindex [ReadFile $file -1] 0]
            $w configure -cursor ""
            set selected [ChooseSheet $names]
            if {$selected<0} {return}
        }
        $w configure -cursor watch
        ::QuickTable::Status $w "\u6B63\u5728\u8BFB\u53D6 BOM \u8868\u683C\uFF0C\u8BF7\u7A0D\u5019\u2026"
        update idletasks
        foreach {book rows} [ReadFile $file $selected] break
        $w configure -cursor ""
        if {[llength $book]} {
            if {$book ne $names} {error "\u5DE5\u4F5C\u8868\u5217\u8868\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u6587\u4EF6\u3002"}
            append title "  /  [lindex $book $selected]"
        }
    } else {
        if {![llength $mapping]} {error "\u8BF7\u5148\u5BFC\u5165\u6216\u7C98\u8D34 BOM\u3002"}
        set rows $sheet; set title $source; set file $path
    }
    if {$how ne "refresh"} {
        set selection [Map $rows]
        if {![llength $selection]} {return}
    }
    $w configure -cursor watch
    ::QuickTable::Status $w "\u6B63\u5728\u6838\u5BF9\u539F\u7406\u56FE\u5668\u4EF6\uFF0C\u8BF7\u7A0D\u5019\u2026"
    update idletasks
    set result [Compare $token $rows [lindex $selection 0] [lindex $selection 1]]
    $w configure -cursor ""
    set path $file; set source $title; set sheet $rows; set mapping $selection; set records $result
    if {$how ne "refresh"} {
        set mode "\u4EC5\u95EE\u9898"
        trace vdelete ::QuickBom::query w ::QuickBom::Filter
        set query ""
        trace variable ::QuickBom::query w ::QuickBom::Filter
    }
    $w.top.source configure -text "BOM \u5FEB\u7167    $title    \u00B7    \u8868\u5934\u7B2C [lindex $rows [lindex $selection 0] 0] \u884C"
    foreach button [list $w.top.actions.refresh $w.top.actions.map] {$button configure -state normal}
    Filter
}
proc ::QuickBom::Do {op} {
    variable w
    set failed [catch {Read $op} reason]
    if {[winfo exists $w]} {$w configure -cursor ""}
    if {$failed} {
        ::QuickTable::Status $w "\u5BF9\u6BD4\u672A\u5B8C\u6210\uFF0C\u539F\u5217\u8868\u4FDD\u6301\u4E0D\u53D8\u3002$reason" 1
    }
}
proc ::QuickBom::Details {index} {
    variable w; variable shown
    if {$index<0 || $index>=[llength $shown]} {return}
    foreach {state ref site field actual target rows why} [lindex $shown $index 0] break
    set message "$ref   $field"
    if {$field ne "\u4F4D\u53F7"} {
        append message "    \u56FE\u7EB8  [string range $actual 0 69]    BOM  [string range $target 0 69]"
    }
    if {$rows ne ""} {append message "    BOM \u884C $rows"}
    if {$why ne ""} {append message "    [string range $why 0 125]"}
    ::QuickTable::Status $w $message
}
proc ::QuickBom::Filter {args} {
    variable w; variable records; variable query; variable mode; variable shown
    if {![winfo exists $w.table]} {return}
    set shown {}; set rows {}; set issues 0
    set find [string toupper [string trim $query]]
    foreach item $records {
        set row [lindex $item 0]; set state [lindex $row 0]
        if {$state ne "\u4E00\u81F4"} {incr issues}
        if {$mode eq "\u4EC5\u95EE\u9898"} {
            if {$state eq "\u4E00\u81F4"} {continue}
        } elseif {$mode ne "\u5168\u90E8" && $state ne $mode} {continue}
        if {$find ne "" && [string first $find [string toupper [join $row " "]]]<0} {continue}
        lappend shown $item; lappend rows $row
    }
    set count [llength $records]
    $w.top.filters.count configure -text "\u663E\u793A [llength $rows] / $count    \u95EE\u9898 $issues"
    set state [expr {[llength $rows] ? "normal" : "disabled"}]
    foreach id {jump copy export} {$w.bar.$id configure -state $state}
    ::QuickTable::SetRows $w.table $rows
    if {![llength $rows]} {
        if {!$count} {
            ::QuickTable::Status $w "\u5BFC\u5165\u8868\u683C\u6216\u7C98\u8D34\u542B\u8868\u5934\u7684\u6570\u636E\u3002\u53EA\u8BFB\u6838\u5BF9\uFF0C\u53CC\u51FB\u7ED3\u679C\u53EF\u5B9A\u4F4D\u5668\u4EF6\u3002"
        } elseif {!$issues && $mode eq "\u4EC5\u95EE\u9898" && $query eq ""} {
            ::QuickTable::Status $w "\u672C\u6B21\u6838\u5BF9\u7684 $count \u9879\u5747\u4E00\u81F4\u3002\u5207\u6362\u81F3\u300C\u5168\u90E8\u300D\u67E5\u770B\u660E\u7EC6\u3002"
        } else {::QuickTable::Status $w "\u6CA1\u6709\u7B26\u5408\u6761\u4EF6\u7684\u8BB0\u5F55\u3002"}
    }
}
proc ::QuickBom::Jump {index} {
    variable w; variable shown; variable token
    set item [lindex $shown $index]
    if {![llength [lindex $item 1]]} {::QuickTable::Status $w "\u8FD9\u6761\u8BB0\u5F55\u6CA1\u6709\u53EF\u5B9A\u4F4D\u7684\u56FE\u7EB8\u5BF9\u8C61\u3002"; return}
    set failed [catch {::QuickParts::SelectRows $token [list [lindex $item 1]] [lindex $item 2]} msg]
    ::QuickTable::Status $w $msg $failed
    ::QuickTable::KeepVisible $w
}
proc ::QuickBom::Copy {} {
    variable w; variable shown
    set refs {}
    foreach item $shown {
        set key [lindex $item 0 1]
        if {$key eq "" || [info exists seen($key)]} {continue}
        set seen($key) 1; lappend refs $key
    }
    if {![llength $refs]} {::QuickTable::Status $w "\u6240\u9009\u8303\u56F4\u5185\u6CA1\u6709\u53EF\u590D\u5236\u7684\u4F4D\u53F7\u3002"; return}
    if {[catch {::ReferenceCopy::CopyText [join $refs ", "]} reason]} {::QuickTable::Status $w $reason 1; return}
    ::QuickTable::Status $w "\u5DF2\u590D\u5236\u5F53\u524D\u5217\u8868\u7684 [llength $refs] \u4E2A\u4E0D\u540C\u4F4D\u53F7\u3002"
}
proc ::QuickBom::Headings {} {return [list "\u7ED3\u679C" "\u4F4D\u53F7" "\u539F\u7406\u56FE / \u9875\u9762" "\u5C5E\u6027" "\u539F\u7406\u56FE\u503C" "BOM \u503C" "BOM \u884C" "\u8BF4\u660E"]}
proc ::QuickBom::Export {} {
    variable w; variable shown; variable path; variable source
    set rows {}
    foreach item $shown {lappend rows [lindex $item 0]}
    if {![llength $rows]} {return}
    if {[catch {
        set saved [::QuickReports::Save $w BOM-Check "BOM \u5BF9\u6BD4 \u00B7 $source" [Headings] $rows $path]
    } reason]} {::QuickTable::Status $w "\u5BFC\u51FA\u672A\u5B8C\u6210\u3002$reason" 1; return}
    if {$saved ne ""} {::QuickTable::Status $w "\u5DF2\u5BFC\u51FA\u5F53\u524D\u5217\u8868\uFF0C\u5171 [llength $rows] \u6761\u3002"}
}
proc ::QuickBom::Closed {widget} {
    variable w
    if {$widget ne $w} {return}
    catch {trace vdelete ::QuickBom::query w ::QuickBom::Filter}
    foreach key {records shown sheet source sourceRows path mapping token columns query} {set ::QuickBom::$key {}}
}
proc ::QuickBom::Build {} {
    variable w; variable records; variable shown; variable token; variable mapping; variable query; variable mode
    ::QuickPick::Interrupt
    foreach {owner page} [::QuickParts::Current] break
    ::QuickParts::Design $page
    if {[winfo exists $w] && $owner eq $token} {wm deiconify $w; raise $w; return}
    ::QuickTable::Window $w "BOM \u5BF9\u6BD4 \u00B7 \u53EA\u8BFB"
    set token $owner; set records {}; set shown {}; set mapping {}; set mode "\u4EC5\u95EE\u9898"; set query ""
    bind $w <Destroy> +[list ::QuickBom::Closed %W]
    set a $w.top.actions; set f $w.top.filters
    frame $a -bg white
    pack $a -fill x
    foreach {id title op} {file "\u5BFC\u5165\u8868\u683C" file paste "\u7C98\u8D34\u8868\u683C" paste map "\u5217\u8BBE\u7F6E" map refresh "\u91CD\u8BFB\u56FE\u7EB8" refresh} {
        pack [::QuickTable::Button $a.$id $title [list ::QuickBom::Do $op] [expr {$id eq "file"}]] -side left -padx 2
    }
    $a.map configure -state disabled; $a.refresh configure -state disabled
    foreach {id text var} [list rcequiv "\u963B\u5BB9\u503C\u7B49\u4EF7" ::QuickBom::rcEquiv nocase "\u5FFD\u7565\u5927\u5C0F\u5199" ::QuickBom::ignoreCase] {
        checkbutton $a.$id -text $text -variable $var -command ::QuickBom::Reapply \
            -font $::QuickTable::face -bg white -activebackground white -fg #193554 \
            -selectcolor white -cursor hand2 -bd 0
        pack $a.$id -side right -padx 5
    }
    ::QuickTable::Label $w.top.source "\u652F\u6301 XLSX\u3001CSV \u548C TSV\uFF0C\u4E5F\u53EF\u4ECE Excel \u590D\u5236\u540E\u7C98\u8D34\u3002"
    $w.top.source configure -width 1
    pack $w.top.source -fill x -pady 6
    frame $f -bg white
    pack $f -fill x
    pack [ButtonMenu $f.mode 8] -side left
    $f.mode configure -textvariable ::QuickBom::mode
    foreach option [list "\u4EC5\u95EE\u9898" "\u5168\u90E8" "\u5DEE\u5F02" "\u7F3A\u9879" "\u4EC5 BOM" "\u4EC5\u539F\u7406\u56FE" "\u91CD\u590D" "\u5F85\u6838\u5B9E" "\u4E00\u81F4"] {
        $f.mode.m add radiobutton -label $option -variable ::QuickBom::mode -value $option -command ::QuickBom::Filter
    }
    pack [::QuickTable::Label $f.label "\u641C\u7D22"] -side left -padx 6
    entry $f.text -width 10 -textvariable ::QuickBom::query -font $::QuickTable::face -relief solid -bd 1
    pack $f.text -side left -fill x -expand 1 -padx 4
    pack [::QuickTable::Button $f.clear "\u6E05\u7A7A" {set ::QuickBom::query ""}] -side left
    pack [::QuickTable::Label $f.count "" 1] -side right -padx 6
    $f.count configure -width 23
    set cols {}
    foreach name [Headings] width {11 12 18 11 16 16 10 20} stretch {0 0 1 0 1 1 0 1} {
        lappend cols [list $name $width $stretch]
    }
    pack [::QuickTable::Create $w.table $cols ::QuickBom::Jump ::QuickBom::Details] -fill both -expand 1
    ::QuickTable::Tints $w.table [list "\u5DEE\u5F02" #b03512 "\u4E00\u81F4" #067562 "\u7F3A\u9879" #925001 "\u5F85\u6838\u5B9E" #925001 "\u91CD\u590D" #b03512]
    pack [::QuickTable::Button $w.bar.jump "\u5B9A\u4F4D\u5668\u4EF6" [list ::QuickTable::Activate $w.table]] -side left
    pack [::QuickTable::Button $w.bar.copy "\u590D\u5236\u4F4D\u53F7" ::QuickBom::Copy] -side left -padx 5
    pack [::QuickTable::Button $w.bar.export "\u5BFC\u51FA\u5F53\u524D\u5217\u8868" ::QuickBom::Export 1] -side right
    bind $w <Control-f> [list focus $f.text]
    bind $f.text <Return> [list ::QuickTable::Activate $w.table]
    trace variable ::QuickBom::query w ::QuickBom::Filter
    Filter
    ::QuickTable::Show $w 122 32 center
}
proc ::QuickBom::Open {args} {
    if {[catch {Build} reason]} {
        ::OrCADQuickTools::Log "BOM \u5BF9\u6BD4\u672A\u80FD\u6253\u5F00\u3002$reason"
        catch {tk_messageBox -type ok -title "BOM \u5BF9\u6BD4" -icon warning -message $reason}
    }
}
# END MODULE: 23 READ-ONLY BOM COMPARISON

# ============================================================================
# BEGIN MODULE: 24 DIAGNOSTIC LOGGING AND RETENTION
# Development source: src/OrCADQuickLog.tcl
# ============================================================================
# Capture 16.6 / 17.4 share the explicit opt-in. Do not include it in profile
# import/export. Neither diagnostics nor maintenance may interrupt design work.
namespace eval ::QuickLog {
    variable Helper [file normalize [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]]
    if {![info exists Scheduled]} {variable Scheduled 0}
}
proc ::QuickLog::Preference {} {
    if {![info exists ::env(LOCALAPPDATA)] || [file pathtype $::env(LOCALAPPDATA)] ne "absolute"} {return ""}
    return [::OrCADQuickTools::PreferencePath debug-logging.enabled]
}
proc ::QuickLog::Debug {} {
    if {[catch {
        set file [Preference]
        expr {[file isfile $file] && [file size $file] == 1 && [::QuickPreferences::Read $file] eq "1"}
    } enabled]} {return 0}
    return $enabled
}
proc ::QuickLog::Toggle {} {
    set next [expr {![Debug]}]
    if {[catch {::QuickPreferences::Write [Preference] $next}] || [Debug] != $next} {
        error "\u65E0\u6CD5\u4FDD\u5B58\u8C03\u8BD5\u65E5\u5FD7\u8BBE\u7F6E\uFF0C\u8BF7\u68C0\u67E5\u672C\u673A\u914D\u7F6E\u76EE\u5F55\u7684\u5199\u5165\u6743\u9650\u3002"
    }
    return $next
}

# Keep this set in sync with QuickDiagnostics.Current. Five Tcl and three
# native files at 512 KiB leave 1 MiB for retained logs of earlier versions.
# The third argument is a fixed event code only, never the original error.
proc ::QuickLog::Write {path detail {safe ""}} {
    set channel ""
    set failed [catch {
        if {![Debug]} {
            if {![regexp {^(WARN|ERROR) [a-zA-Z0-9 ._-]+$} $safe]} {return 0}
            set detail $safe
        }
        set name [file tail $path]
        if {[lsearch -exact {OrCADWheelZoom-controller.log OrCADQuickTools-Toolbar.log OrCADOffPageToggle.log OrCADSignalsNavigation.log OrCADPinNetExport.log} $name] < 0 ||
            $path ne [::OrCADQuickTools::TempPath $name]} {return 0}
        if {[string length $detail] > 32768} {set detail "[string range $detail 0 32767] ..."}
        set now [clock seconds]
        set bytes [encoding convertto utf-8 "[clock format $now -format {%Y-%m-%dT%H:%M:%S}] $detail\r\n"]
        if {[file exists $path] && [file type $path] ne "file"} {return 0}
        # Check and write through the same handle. Never append to a new
        # file after a concurrent cleanup, or extend beyond the checked end.
        set channel [open $path {RDWR CREAT}]
        fconfigure $channel -translation binary
        set prefix [read $channel 17]
        seek $channel 0 end
        set size [tell $channel]
        if {$size && ($size + [string length $bytes] > 524288 || [file mtime $path] <= $now-604800 ||
            ![regexp {^# OQT ([1-9][0-9]{9})\n} $prefix -> created] ||
            $created <= $now-604800 || $created > $now+60)} {
            # Tcl 8.4 does not have chan truncate.
            close $channel
            set channel [open $path w]
            fconfigure $channel -translation binary
            set size 0
        }
        if {!$size} {puts -nonewline $channel "# OQT $now\n"}
        puts -nonewline $channel $bytes
        close $channel
        set channel ""
    }]
    if {$channel ne ""} {catch {close $channel}}
    return [expr {!$failed}]
}

# The EXE owns the exact allow-list, PID checks and size/age policy. No TEMP
# scan in Capture's UI thread, even when mouse navigation is disabled.
proc ::QuickLog::Initialize {} {
    variable Scheduled
    if {!$Scheduled && [::QuickUpdate::CaptureHost]} {
        set Scheduled 1
        after idle ::QuickLog::Maintain
    }
}
proc ::QuickLog::Maintain {} {
    variable Helper
    if {[catch {exec $Helper --logs-clean < NUL >& NUL &}]} {
        catch {puts "\u5FEB\u6377\u5DE5\u5177\u65E0\u6CD5\u542F\u52A8\u65E5\u5FD7\u6E05\u7406\uFF0C\u8BF7\u68C0\u67E5\u914D\u5957 EXE\u3002"}
    }
}
proc ::QuickLog::Clear {} {
    variable Helper
    if {[catch {exec $Helper --logs-clear} result] ||
        ![regexp {^OQT-LOGS ([0-9]+) ([0-9]+)$} [string trim $result] -> removed skipped]} {
        error "\u65E5\u5FD7\u6E05\u7406\u672A\u5B8C\u6210\uFF0C\u8BF7\u68C0\u67E5\u4E34\u65F6\u76EE\u5F55\u6743\u9650\u548C\u914D\u5957 EXE \u7248\u672C\u3002"
    }
    if {$skipped} {return "\u5DF2\u6E05\u7406 $removed \u4E2A\u65E5\u5FD7\u6587\u4EF6\uFF0C\u8DF3\u8FC7 $skipped \u4E2A\u5360\u7528\u6216\u53D7\u4FDD\u62A4\u7684\u6587\u4EF6\u3002"}
    if {!$removed} {return "\u6682\u65E0\u53EF\u6E05\u7406\u7684\u5FEB\u6377\u5DE5\u5177\u65E5\u5FD7\u3002"}
    return "\u5DF2\u6E05\u7406 $removed \u4E2A\u5FEB\u6377\u5DE5\u5177\u65E5\u5FD7\u6587\u4EF6\u3002"
}
# END MODULE: 24 DIAGNOSTIC LOGGING AND RETENTION

# ============================================================================
# 25 INITIALIZATION - keep this after ALL module definitions.
# ============================================================================
::OrCADQuickTools::Initialize
