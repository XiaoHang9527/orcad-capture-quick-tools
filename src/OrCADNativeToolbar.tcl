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
