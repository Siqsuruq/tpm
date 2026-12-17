namespace eval ::tpm {
    variable release_url https://code.cloudz.cv/tpm

    proc update_read {path} {
        set channel [open $path r]
        try {return [string trim [read $channel]]} finally {close $channel}
    }

    proc update_fetch {url args} {
        set token [::http::geturl $url -timeout 30000 {*}$args]
        try {
            if {[::http::status $token] ne "ok"} {
                error "Release request failed: [::http::status $token]"
            }
            if {[::http::ncode $token] != 200} {
                error "Release server returned HTTP [::http::ncode $token] for $url"
            }
            return [::http::data $token]
        } finally {
            ::http::cleanup $token
        }
    }

    proc latest_release {tagPage} {
        # Fossil displays tags as links or plain spans, depending on permissions.
        set tagLabel {<(a|span)(?:[[:space:]][^>]*)?>[[:space:]]*version-([0-9]+\.[0-9]+\.[0-9]+)[[:space:]]*</\1>}
        set latest ""
        foreach {label element candidate} [regexp -all -inline $tagLabel $tagPage] {
            if {$latest eq "" || [package vcompare $candidate $latest] > 0} {
                set latest $candidate
            }
        }
        return $latest
    }

    # The downloader exits before replacement, releasing its native libraries.
    proc stage_update {home stage} {
        variable release_url
        package require platform
        set platformDir [platform::generic]
        set ::auto_path [linsert $::auto_path 0 [file join $home libs $platformDir] [file join $home libs common]]
        package require http
        package require tls
        package require zipfile::decode
        source [file join $home https.tcl]
        ::tls::init -require 1

        set current [update_read [file join $home version]]
        set tagUrl "$release_url/taglist"
        set latest [latest_release [update_fetch $tagUrl]]
        if {$latest eq ""} {
            error "No version-X.Y.Z release tags found at $tagUrl."
        }
        if {[package vcompare $latest $current] <= 0} {
            puts "TPM $current is up to date. Latest release: $latest."
            return
        }
        puts "TPM $latest is available (installed: $current)."
        if {$stage eq ""} {return}

        set zip [file join $stage release.zip]
        set channel [open $zip wb]
        try {
            update_fetch "$release_url/zip/version-$latest/tpm.zip" -binary 1 -channel $channel
        } finally {
            close $channel
        }
        foreach entry [::zipfile::decode::content $zip] {
            if {[regexp {[:\\]} $entry] || ![string match {tpm/*} $entry]} {
                error "Unexpected release archive path: $entry"
            }
            foreach part [split [string trimright $entry /] /] {
                if {$part eq "" || [regexp {[. ]$} $part]} {
                    error "Unsafe release archive path: $entry"
                }
            }
        }
        ::zipfile::decode::unzipfile $zip $stage
        set release [file join $stage tpm]
        if {[update_read [file join $release version]] ne $latest} {
            error "The downloaded archive does not match version-$latest."
        }
        foreach path {tpm.tcl updater.tcl app.tcl config.tcl https.tcl installer.tcl dependency-probe.tcl pkgdb.tcl pkgParser.tcl net.tcl system.tcl helper.tcl} {
            if {![file isfile [file join $release $path]]} {error "Release archive is missing $path."}
        }
        foreach path [list common $platformDir] {
            if {![file isdirectory [file join $release libs $path]]} {error "Release archive is missing libs/$path."}
        }
        if {$::tcl_platform(platform) ne "windows"} {
            file attributes [file join $release tpm.tcl] -permissions 0755
        }
    }

    proc apply_update {home stage} {
        set release [file join $stage tpm]
        set backup [file join $stage backup]
        file mkdir $backup
        set saved {}
        set installed {}
        try {
            # Update the version marker only after all application files are in place.
            set names [glob -nocomplain -tails -directory $release -types f *.tcl README.md]
            foreach name [concat $names {libs version}] {
                set target [file join $home $name]
                if {![catch {file lstat $target existing}]} {
                    file rename -- $target [file join $backup $name]
                    lappend saved $name
                }
                file rename -- [file join $release $name] $target
                lappend installed $name
            }
        } on error {message options} {
            if {[catch {
                foreach name [lreverse $installed] {
                    file rename -- [file join $home $name] [file join $release $name]
                }
                foreach name [lreverse $saved] {
                    file rename -- [file join $backup $name] [file join $home $name]
                }
            } rollback]} {
                error "Update failed: $message. Rollback failed: $rollback. Recovery files: $stage" "" {TPM UPDATE RECOVERY}
            }
            return -options $options $message
        }
    }

    proc self_update {home argsList} {
        if {$argsList ni {{} --check}} {
            puts stderr "Usage: tpm.tcl self-update \[--check\]"
            return 2
        }

        set stage ""
        set lockChannel ""
        set lock [file join $home .self-update.lock]
        try {
            if {$argsList eq ""} {
                if {[file exists [file join $home .fslckout]] || [file exists [file join $home _FOSSIL_]]} {
                    error "This is a Fossil checkout. Use Fossil to update it, or install TPM from a release ZIP."
                }
                set lockChannel [open $lock {WRONLY CREAT EXCL}]
                set channel [file tempfile marker [file join $home .tpm-update-]]
                close $channel
                set stage "${marker}.d"
                file mkdir $stage
                file delete -- $marker
            }
            try {
                set output [exec [info nameofexecutable] [file join $home updater.tcl] $home $stage 2>@1]
            } trap CHILDSTATUS {message options} {
                set details [regsub {\nchild process exited abnormally$} $message ""]
                error $details
            }
            if {$output ne ""} {puts $output}
            if {$stage ne "" && [file isdirectory [file join $stage tpm]]} {
                apply_update $home $stage
                puts "Updated TPM to [update_read [file join $home version]]. Run TPM again to use the new version."
            }
            return 0
        } on error {message options} {
            if {[dict get $options -errorcode] eq {TPM UPDATE RECOVERY}} {set stage ""}
            puts stderr "Self-update failed: $message"
            return 1
        } finally {
            if {$stage ne ""} {file delete -force -- $stage}
            if {$lockChannel ne ""} {
                close $lockChannel
                file delete -- $lock
            }
        }
    }
}

if {[file normalize [info script]] eq [file normalize $argv0]} {
    if {[catch {::tpm::stage_update {*}$argv} message]} {
        puts stderr $message
        exit 1
    }
}
