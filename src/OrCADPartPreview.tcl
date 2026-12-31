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
