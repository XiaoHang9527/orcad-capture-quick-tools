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
