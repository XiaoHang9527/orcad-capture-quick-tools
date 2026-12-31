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
