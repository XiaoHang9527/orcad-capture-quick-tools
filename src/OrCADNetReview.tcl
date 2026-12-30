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
proc ::NetReview::Index {page cacheName} {
    upvar 1 $cacheName cache
    set cache(bus) 0; set cache(off) {}
    foreach pair [::QuickParts::Pages $page all] {
        set p [lindex $pair 1]
        ::QuickNetData::Page $p cache 1
        foreach obj [::QuickToolsDbo::Objects $p NewOffPageConnectorsIter NextOffPageConnector delete_DboPageOffPageConnectorsIter] {
            set c [Connector $p $obj]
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
        set detail "\u6574\u4E2A\u7269\u7406\u7F51\u7EDC\u53EA\u8FDE\u63A5 1 \u4E2A\u5668\u4EF6\u5F15\u811A\uFF0C\u8BF7\u786E\u8BA4\u662F\u5426\u6709\u610F\u4FDD\u7559\u3002"
        if {[lindex $pins 0 4 0] eq "object"} {append detail " \u7F3A\u5C11\u5F15\u811A\u53F7\uFF0C\u6309\u5F15\u811A\u5BF9\u8C61\u6838\u5BF9\u3002"}
        lappend issues [Record single $label $net $detail [lindex $pins 0]]
    } elseif {[llength $pins]==1 && [lindex $pins 0 3]} {
        lappend issues [Record nc "\u6709\u4E0D\u8FDE\u63A5\u6807\u8BB0" $net "\u552F\u4E00\u5F15\u811A\u6807\u8BB0\u4E86 No Connect\uFF0C\u5355\u72EC\u5217\u51FA\u4F9B\u6838\u5BF9\u3002" [lindex $pins 0]]
    } elseif {[llength $pins]>1} {
        set functional {}; set test {}
        foreach p $pins {
            if {[regexp -nocase {^TP[0-9]} [lindex $p 0]]} {lappend test $p} else {lappend functional $p}
        }
        if {[llength $test] && [llength $functional]<=1} {
            set p [lindex $functional 0]
            if {![llength $p]} {set p [lindex $test 0]}
            lappend issues [Record test "\u6D4B\u8BD5\u70B9" $net "\u542B [llength $test] \u4E2A\u6D4B\u8BD5\u70B9\u5F15\u811A\uFF0C\u5176\u4ED6\u5668\u4EF6\u5F15\u811A [llength $functional] \u4E2A\u3002\u8BF7\u6838\u5BF9\u7528\u9014\u3002" $p]
        }
    } elseif {[llength $off]} {
        lappend issues [Record empty "\u65E0\u5668\u4EF6\u5F15\u811A" $net "\u6709\u8DE8\u9875\u7B26\uFF0C\u672A\u53D1\u73B0\u5668\u4EF6\u5F15\u811A\u3002" {} [lindex $off 0]]
    }
    foreach c $off {set pages([lindex $c 1]) 1}
    if {[llength $off] && [array size pages]==1 && ![llength $notes]} {
        lappend issues [Record cross "\u8DE8\u9875\u5F85\u6838" $net "\u8DE8\u9875\u7B26\u4EC5\u89C1\u4E8E\u4E00\u4E2A\u9875\u9762\u3002\u5168\u5C40\u8FDE\u63A5\u6216\u9884\u7559\u63A5\u53E3\u4E5F\u53EF\u80FD\u51FA\u73B0\u6B64\u60C5\u51B5\u3002" {} [lindex $off 0]]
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
            lappend issues [Record name "\u8FD1\u4F3C\u7F51\u540D" $net "\u4E0E $other \u62FC\u5199\u63A5\u8FD1\u3002\u8BF7\u6838\u5BF9\u540D\u79F0\uFF0C\u8FDE\u63A5\u6570\u6309\u5404\u81EA\u7684\u7269\u7406\u7F51\u7EDC\u8BA1\u7B97\u3002" [Candidate $net]]
        }
    }
    return $issues
}

proc ::NetReview::Collect {owner} {
    set page [lindex [::QuickParts::Current $owner] 1]
    set all {}; set issues {}; set count 0; set unresolved 0; set read 0
    set flats [Flats $page]
    Index $page cache
    foreach flat $flats {
        incr count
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
        lappend issues [Record orphan "\u8DE8\u9875\u672A\u5F52\u5C5E" $empty "\u672A\u5728\u7269\u7406\u7F51\u7EDC\u4E2D\u627E\u5230\u8BE5\u7B26\u53F7\uFF0C\u8BF7\u6838\u5BF9\u8FDE\u63A5\u70B9\u548C\u7F51\u7EDC\u7C7B\u578B\u3002" {} $c]
    }
    if {!$read} {
        incr unresolved
        lappend issues [Record incomplete "\u672A\u8BFB\u5230\u5F15\u811A" [list "" "" 0 {} {} {}] "\u672A\u53D1\u73B0\u53EF\u6838\u5B9E\u7684\u7269\u7406\u7AEF\u70B9\u3002\u8BF7\u68C0\u67E5\u8BBE\u8BA1\u8FDE\u63A5\u548C Capture \u8FD4\u56DE\u72B6\u6001\u3002"]
    }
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
    CheckProof $owner $snapshot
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
    return "\u5DF2\u5B9A\u4F4D\u5230 [lindex $key 1] \u7684\u8DE8\u9875\u7B26 $ref\u3002"
}
proc ::NetReview::Refresh {args} {
    variable w; variable issues; variable visible; variable ignored
    variable mode; variable text; variable count; variable unverified
    if {![winfo exists $w.table]} {return}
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
    $w.top.summary configure -text "\u68C0\u67E5 $count \u4E2A\u7269\u7406\u7F51\u7EDC \u00B7 \u663E\u793A [llength $cells] / [llength $issues] \u9879 \u00B7 \u672A\u6838\u5B9E $unverified \u00B7 \u5DF2\u5FFD\u7565 [array size ignored] \u00B7 \u603B\u7EBF\u8DE8\u9875\u7B26 $::NetReview::buses"
    $w.bar.restore configure -state [expr {[array size ignored] ? "normal" : "disabled"}]
    foreach b {hide export} {$w.bar.$b configure -state [expr {[llength $cells] ? "normal" : "disabled"}]}
    ::QuickTable::SetRows $w.table $cells
    if {![llength $cells]} {
        ::QuickTable::Status $w "\u5F53\u524D\u6761\u4EF6\u4E0B\u6CA1\u6709\u53EF\u663E\u793A\u7684\u9879\u76EE\u3002\u68C0\u67E5\u4EC5\u4F9B\u590D\u6838\uFF0C\u4ECD\u9700\u6267\u884C\u6B63\u5F0F DRC\u3002"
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
proc ::NetReview::Jump {i} {
    variable w; variable token; variable busy
    if {$busy} {return}
    set busy 1
    set failed [catch {Locate $token [At $i]} message]
    set busy 0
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
    ::QuickTable::Status $w "\u6B63\u5728\u6309\u7269\u7406\u7F51\u7EDC\u68C0\u67E5\u5F15\u811A\u548C\u8DE8\u9875\u7B26\uFF0C\u8BF7\u7A0D\u5019\u2026"
    update idletasks
    set failed [catch {foreach {count issues unverified buses} [Collect $token] break} why]
    set busy 0
    if {![winfo exists $w]} {return}
    $w configure -cursor ""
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
    frame $t.head -bg white
    pack $t.head -fill x
    pack [::QuickTable::Button $t.head.scan "\u91CD\u65B0\u68C0\u67E5" ::NetReview::Scan 1] -side right
    pack [::QuickTable::Label $t.head.label "\u7F51\u7EDC\u68C0\u67E5" 1] -side left
    pack [::QuickTable::Label $t.head.search "\u641C\u7D22"] -side left -padx {16 5}
    entry $t.head.query -textvariable ::NetReview::text -font $::QuickTable::face -width 14 -relief flat \
        -highlightthickness 1 -highlightcolor #155aa9 -highlightbackground #bcd2e6
    pack $t.head.query -side left -expand 1 -fill x -padx {0 10} -ipady 3
    frame $t.kinds -bg white
    pack $t.kinds -fill x -pady 7
    set i 0
    foreach {key label} [list all "\u5168\u90E8" single "\u5355\u5F15\u811A" test "\u6D4B\u8BD5\u70B9" {cross empty orphan} "\u8DE8\u9875" name "\u8FD1\u4F3C\u7F51\u540D" {incomplete orphan} "\u672A\u6838\u5B9E" nc "\u4E0D\u8FDE\u63A5"] {
        radiobutton $t.kinds.k$i -text $label -variable ::NetReview::mode -value $key -indicatoron 0 \
            -relief flat -bd 0 -font $::QuickTable::face -bg #f1f5fa -fg #15395e -selectcolor #cfe6ff \
            -padx 9 -pady 4 -cursor hand2 -command ::NetReview::Refresh
        pack $t.kinds.k$i -side left -padx 1
        incr i
    }
    pack [::QuickTable::Label $t.summary "" 1] -fill x
    set cols [list [list "\u7C7B\u578B" 14] [list "\u7F51\u7EDC" 18 2] [list "\u5F15\u811A\u6570" 8] [list "\u9875\u9762" 13 1] \
        [list "\u4F4D\u53F7" 10] [list "\u5F15\u811A" 7] [list "\u6838\u5BF9\u8BF4\u660E" 20 3]]
    ::QuickTable::Create $w.table $cols ::NetReview::Jump ::NetReview::Detail
    pack $w.table -fill both -expand 1 -padx 12
    pack [::QuickTable::Button $w.bar.jump "\u5B9A\u4F4D" [list ::QuickTable::Activate $w.table] 1] -side left -padx 3
    pack [::QuickTable::Button $w.bar.hide "\u672C\u6B21\u5FFD\u7565" {::NetReview::Ignore 0}] -side left -padx 3
    pack [::QuickTable::Button $w.bar.restore "\u6062\u590D\u5168\u90E8" {::NetReview::Ignore 1}] -side left -padx 3
    pack [::QuickTable::Button $w.bar.export "\u5BFC\u51FA\u7B5B\u9009\u7ED3\u679C" ::NetReview::Export] -side right
    bind $w <Control-f> [list focus $t.head.query]
    bind $w <Destroy> +[list ::NetReview::Dispose %W]
    trace add variable ::NetReview::text write ::NetReview::Refresh
    ::QuickTable::Show $w 105 30
    Scan
}
proc ::NetReview::Open {args} {
    if {[catch {Build} why]} {
        ::OrCADQuickTools::Log "\u65E0\u6CD5\u6253\u5F00\u7F51\u7EDC\u68C0\u67E5\u3002$why"
        catch {::QuickDialogs::Native tk_messageBox -title "\u7F51\u7EDC\u68C0\u67E5" -type ok -icon warning -message $why}
    }
}
