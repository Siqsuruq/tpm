# Internal helper, launched by installer in a fresh Tcl process.
lassign $argv requestFile resultFile
set ch [open $requestFile r]
set request [read $ch]
close $ch
::tcl::tm::path list
set auto_path [concat [dict get $request paths] $auto_path]
foreach path [dict get $request module_paths] {::tcl::tm::path add $path}
set missing {}
set loadedRequirements {}
rename ::package ::original_package
proc ::package {args} {
    if {[catch {::original_package {*}$args} value options]} {
        if {[lindex $args 0] eq "require" &&
            [dict get $options -errorcode] eq {TCL PACKAGE UNFOUND}} {
            lappend ::missing [dict create require [lrange $args 1 end] message $value]
        }
        return -options $options $value
    }
    # Tk creates a root window and installs a main loop in tclsh. Hide the
    # root before returning to the package loader, without processing events.
    if {[lindex $args 0] eq "require" && [llength [info commands ::wm]] &&
        [llength [info commands ::winfo]] && [::winfo exists .]} {
        ::wm withdraw .
    }
    if {[lindex $args 0] eq "require"} {lappend ::loadedRequirements [lrange $args 1 end]}
    return $value
}
set requireArgs [dict get $request require]
proc prepare_target {paths requirement selectLatest} {
    set exact [expr {[lindex $requirement 0] eq "-exact"}]
    set name [lindex $requirement $exact]
    set constraints [lrange $requirement [expr {$exact + 1}] end]
    # Stop once a staged index registers the target. Helper indexes can then
    # be discovered by Tcl after the target has initialized its dependencies.
    foreach dir $paths {
        set index [file join $dir pkgIndex.tcl]
        if {[file isfile $index]} {source $index}
        foreach module [glob -nocomplain -directory $dir *.tm] {
            if {[regexp {^(.+)-([0-9][[:alnum:].]*)\.tm$} [file tail $module] -> moduleName version] && $moduleName eq $name} {
                package ifneeded $name $version [list source $module]
            }
        }
        set latest ""
        foreach version [package versions $name] {
            if {!$selectLatest} {
                if {$exact && [package vcompare $version [lindex $constraints 0]] == 0} {
                    return $requirement
                }
                if {!$exact && ($constraints eq "" || [package vsatisfies $version {*}$constraints])} {
                    return $requirement
                }
            } elseif {$latest eq "" || [package vcompare $version $latest] > 0} {
                set latest $version
            }
        }
        if {$latest ne ""} {return [list -exact $name $latest]}
    }
    error "Staged archive does not register a matching version for: $requirement"
}
if {[catch {
    if {[dict exists $request target_paths] && [llength [dict get $request target_paths]]} {
        set selectLatest 1
        if {[dict exists $request discover_version]} {set selectLatest [dict get $request discover_version]}
        set requireArgs [prepare_target [dict get $request target_paths] $requireArgs $selectLatest]
    }
    package require {*}$requireArgs
} value options]} {
    if {$missing ne "" && [dict get $options -errorcode] eq {TCL PACKAGE UNFOUND}} {
        # Ignore earlier, caught optional errors: find the original failure
        # that actually propagated out of the root require.
        set requirement $requireArgs
        foreach failure $missing {
            if {[dict get $failure message] eq $value} {
                set requirement [dict get $failure require]
                break
            }
        }
        set result [dict create status missing require $requirement message $value]
    } else {
        set result [dict create status error message $value options $options]
        # A loader may catch require errors and replace them with its own
        # diagnostic. Only consider failed requires named in that diagnostic;
        # unrelated optional probes must not become installation dependencies.
        set words [regexp -all -inline {[[:alnum:]_:.-]+} $value]
        set alternatives {}
        foreach failure $missing {
            set requirement [dict get $failure require]
            set name [lindex $requirement [expr {[lindex $requirement 0] eq "-exact" ? 1 : 0}]]
            if {$name in $words && [lsearch -exact $alternatives $requirement] < 0} {
                lappend alternatives $requirement
            }
        }
        if {[llength $alternatives]} {
            dict set result status alternatives
            dict set result requirements $alternatives
        }
    }
} else {
    set result [dict create status ok version $value requirements [lsort -unique $loadedRequirements]]
}
set ch [open $resultFile w]
puts $ch $result
close $ch
# Loading Tk otherwise makes tclsh enter Tk's main loop at script completion.
exit 0
