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
