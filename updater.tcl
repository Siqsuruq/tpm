namespace eval ::tpm {
    proc self_update {checkout argsList} {
        if {$argsList ni {{} --check}} {
            puts stderr "Usage: tpm.tcl self-update \[--check\]"
            return 2
        }

        set fossil [auto_execok fossil]
        if {$fossil eq ""} {
            puts stderr "Self-update requires Fossil on PATH."
            return 1
        }
        if {![file isfile [file join $checkout .fslckout]] &&
            ![file isfile [file join $checkout _FOSSIL_]]} {
            puts stderr "Self-update requires a TPM Fossil checkout."
            return 1
        }

        set originalDirectory [pwd]
        try {
            cd $checkout
            set channel [open version r]
            try {set current [string trim [read $channel]]} finally {close $channel}
            package vcompare $current 0

            puts "Checking Fossil release tags..."
            exec {*}$fossil pull << {} >@ stdout 2>@1
            set latest ""
            foreach tag [split [exec {*}$fossil tag list] \n] {
                if {[regexp {^version-([0-9]+\.[0-9]+\.[0-9]+)$} [string trim $tag] -> candidate] &&
                    ($latest eq "" || [package vcompare $candidate $latest] > 0)} {
                    set latest $candidate
                    set releaseTag [string trim $tag]
                }
            }
            if {$latest eq ""} {error "No version-* release tags found."}
            if {[package vcompare $latest $current] <= 0} {
                puts "TPM $current is up to date. Latest release: $latest."
                return 0
            }
            if {[string trim [exec {*}$fossil cat -r $releaseTag version]] ne $latest} {
                error "Release tag $releaseTag does not match its version file."
            }
            if {$argsList eq "--check"} {
                puts "TPM $latest is available (installed: $current)."
                return 0
            }

            if {[string trim [exec {*}$fossil changes --hash]] ne ""} {
                error "The checkout has uncommitted changes. Commit or stash them before updating."
            }
            exec {*}$fossil update --nosync $releaseTag << {} >@ stdout 2>@1
            puts "Updated TPM from $current to $latest. Run TPM again to use the new version."
            return 0
        } on error {message} {
            puts stderr "Self-update failed: $message"
            return 1
        } finally {
            cd $originalDirectory
        }
    }
}
