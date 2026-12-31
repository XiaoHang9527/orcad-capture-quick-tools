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
