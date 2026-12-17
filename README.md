# TPM - Tcl Package Manager (Client)

TPM is a cross-platform command-line utility to download and install packages from the Tcl Public Repository.

TPM reads its displayed version from the plain text `version` file beside
`tpm.tcl`. Update that file manually with a version number, such as `2.0.0`,
and restart TPM. The version is no longer stored in `var/config.ini`.

> **TPM is written entirely in Tcl using the NX object system and requires no external binaries.**

---

## 📦 Features

- List locally installed packages
- Fetch package index from a remote repository
- Check installed packages for available updates (`updates`)
- Install packages from remote
- Automatically installs to a writable path in `$auto_path`
- Works on Windows, Linux, macOS
- No `curl`, no `unzip` — pure Tcl (uses `http`, `zipfile::decode`)

---

## 🛠 Requirements

- Tcl 8.6+
- [NX](https://github.com/nm-wu/nsf), aka [The NextScripting Framework](https://next-scripting.org/xowiki/getstart)
- [tls 2.0b1](https://github.com/bohagan1/TclTLS/releases/tag/tls-2.0b1)
- [Tcllib](https://core.tcl-lang.org/tcllib) (for `zipfile::decode`, `http`, `json`, )

> You can check your version by running:  
> `tclsh` → `puts $tcl_version`

---

## 🚀 How to Use

Starting with TPM 2.0.0, the entry point is `tpm.tcl`. Update scripts and
aliases that invoke `main.tcl` to use `tpm.tcl`.

1. **Clone this repo** or download it

```bash
fossil clone https://code.cloudz.cv/tpm tpm.fossil
mkdir tpm
cd tpm
fossil open ../tpm.fossil
```

2. Run the TPM shell:

```bash
tclsh tpm.tcl
```

3. Use interactive commands:

```bash
> help
> installed
> installed nats jsonlib
> available
> updates
> install nats
> update nats
> delete nats
> exit
```

To install packages directly from your terminal, pass their names after
`install`:

```bash
./tpm.tcl install tablelist wcb docker
```

TPM attempts each package in order and exits with status 1 if any install
fails. Add `--force` (or `-f`) to apply it to every package in the command.
Use `tclsh9.0 tpm.tcl install ...` to select a specific Tcl interpreter.

### Updating TPM

From a TPM installation extracted from a release ZIP, run:

```bash
./tpm.tcl self-update --check
./tpm.tcl self-update
```

`--check` looks up the highest `version-X.Y.Z` tag on the Fossil server over
HTTPS. Without it, TPM downloads and applies the ZIP for a newer release
using its bundled Tcl libraries.
Your configuration and package records in `var/` stay in place. For a source
checkout, use `fossil update version-X.Y.Z`.

To publish an update, add and sync a single `version-X.Y.Z` tag. For example,
when publishing 2.1.0 from the current check-in:

```bash
fossil tag add version-2.1.0 current
fossil sync
```

The Fossil server generates the ZIP from that tag. Users only need Tcl and
the TPM installation.

---

![TPM Interactive Commands: help](https://code.cloudz.cv/tpm/raw/67358872f7cfaf46a6024972597439c3e6e38abe3c8d50cfa9740df6cee2c344?m=image/png)

`installed` shows an **Origin** column: `tpm` for packages recorded in TPM's
installation manifests, and `system` for packages discovered without a manifest.
Manifests are saved in `var/installed/*.tpm` and survive restarts. Packages
installed before manifest tracking are treated as system packages too.

![TPM Interactive Commands: installed](https://code.cloudz.cv/tpm/raw/b7908fc96690de21ef9832bbd965287245f9b7f26e07ba34b6fa44ab835548ac?m=image/png)

System packages require `--force` (or `-f`) for deletion or installation of a
repository version:

```text
delete json --force
delete itcl --version 4.3.8
delete itcl --all --force
update json -f
install json --force
```

Example delete `nats` package:

![TPM Interactive Commands: installed](https://code.cloudz.cv/tpm/raw/c90398b277cd327cbf72bbcfd27defe662eea3b6b038ab5985854aa6f0da731e?m=image/png)

When multiple installations exist, `delete <package>` lists their versions,
origins, and paths, then asks for an installation number or `all`. Press Enter
to cancel. Use `--version <version>` to delete that version directly, or `--all`
to delete every version. System installations still require `-f` / `--force`;
force alone does not select all versions. If the same version is installed in
multiple locations, `--version` selects all matching locations; the numbered
prompt lets you choose one location.

Deletion also checks recorded dependency requirements. If removing the selected
installations would leave another package without a compatible dependency, TPM
lists the affected packages and asks `y/N` before deleting. A remaining compatible
version avoids the warning; an incompatible version does not. `--force` does not
skip this confirmation. Requirements are recorded during new installs and
reinstalls; older manifests can only be checked when they contain dependency
metadata. Packages without manifests have no recorded reverse dependencies.

`update <package>` installs only when the repository has a newer version;
`install <package>` skips packages already installed; use `--force` to reinstall
or `update` to check for a newer version. New installations select the latest
repository version. An update installs
into TPM's configured installation directory and can coexist with an older
system version. Tcl's runtime files, TPM's private dependencies, and package
search roots remain protected even with force.

Repository listings use `/api/v2/packages/list_platform_packages?platform=...`,
with the platform value returned by Tcl's `platform::generic` (for example,
`linux-x86_64`). Available packages, installs, updates, and dependency resolution
all use this platform-specific index.

Before installing, TPM stages the requested package and checks `package require`
in a fresh process using the current Tcl executable. Missing dependencies are
downloaded recursively, selecting versions compatible with the requested Tcl
version requirement (including `-exact`). Existing loadable dependencies are
reused. TPM validates the staged packages before copying them into the install
directory and records every downloaded dependency in its own manifest.
The copy and manifest-write phase backs up overwritten files and tracks new files
and directories across all staged packages. If a write fails, TPM restores the
old files and manifests and removes new ones. Manifests are replaced with an
atomic rename. This handles runtime installation errors, not process termination
or power loss. If restoration itself fails, TPM retains the backups and recovery
map and reports their paths.
The probe loads the version registered by the target archive. If that differs
from the repository's version, TPM reports the mismatch and retains the
original metadata as `repository_version` in the manifest.

Probes have a 30-second timeout. Missing repository dependencies, cycles,
conflicting versions, and other package loading errors stop installation.
When a loader catches missing-package errors and names those packages in its
final error (for example, `twapi` or `cffi` on Windows), TPM tries an available
candidate and probes again. This is inferred from the diagnostic and the
recorded require calls; unrelated optional missing packages are ignored.
An exact repository package name is preferred for dependencies. If no compatible
entry exists for a namespaced name such as `struct::list`, TPM tries its parent
distribution (`struct`), starting with the closest namespace prefix. It checks
the requested component's version in the staged archive, independently of the
distribution version. Arbitrary aliases without a shared namespace prefix are
not inferred. The latest parent distribution is tried; TPM does not search older
distribution releases if that archive lacks a compatible component.

Repository package records may optionally include a `dependencies` list of
dictionaries with `name`, optional `version`, and optional boolean `exact`:

```tcl
dependencies {{name json version 1.3} {name example version 2.0 exact 1}}
```

The subprocess check executes package code; it is not a security sandbox.
Dependencies loaded only when particular functions are called require explicit
metadata, since `package require` cannot discover them.

## 💡 Example Output

```bash
> available
```

![TPM Interactive Commands: installed](https://code.cloudz.cv/tpm/raw/7ee487e2fc43293aa8c97a1aff54c255da7ec08aceb88b7c3220f0a23e230670?m=image/png)

Example of permissions issue:

![TPM Interactive Commands: installed](https://code.cloudz.cv/tpm/raw/d0fe1d4e7ba30b41590b91cd396ed1e1a2492869b993e11150d7690bbba8b328?m=image/png)

```bash
> install nats
```

![TPM Interactive Commands: installed](https://code.cloudz.cv/tpm/raw/35018eaf957a3819f0e3e9e993a4156461e410f0e936d35eaafd64e9157c4b38?m=image/png)


## 📂 Folder Structure
```bash
tpm.tcl             # Entry point
app.tcl             # CLI application logic
pkgdb.tcl           # Local/remote package metadata manager
installer.tcl       # Download + install logic
net.tcl             # HTTP client to fetch remote data
system.tcl          # System/environment info singleton
var/config          # Local configuration file
```

## 🐛 Found a Bug?

Open an issue or a pull request — contributions are welcome!

## 📜 License

MIT License. Free for personal or commercial use.
