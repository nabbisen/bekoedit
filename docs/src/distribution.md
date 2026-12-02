# Installing bekoedit

bekoedit binaries are **unsigned** for early releases. This page explains
what that means on each platform and how to run the app anyway.

---

## macOS — Gatekeeper

Because the binary is not signed with an Apple Developer ID, macOS will
block it by default.

**First-run workaround:**

1. Download `bekoedit-<version>-aarch64-apple-darwin.tar.gz` (or the
   `x86_64` variant for Intel Macs).
2. Extract the archive. Move `bekoedit` to `/Applications` or `~/Applications`
   if you prefer.
3. Right-click (or Ctrl-click) the `bekoedit` icon in Finder and choose
   **Open**.
4. A dialog appears warning that the developer cannot be verified. Click
   **Open** to proceed.

Subsequent launches work normally — you only need the right-click workaround
once.

If you see *"bekoedit is damaged and can't be opened"*, run:

```sh
xattr -d com.apple.quarantine /path/to/bekoedit
```

This clears the quarantine attribute that macOS set when you downloaded
the file.

---

## Windows — SmartScreen

Because the binary lacks an Authenticode signature, Windows SmartScreen
will display a warning on first run.

**How to proceed:**

1. Download `bekoedit-<version>-x86_64-pc-windows-msvc.zip` and extract it.
2. Double-click `bekoedit.exe`.
3. SmartScreen shows *"Windows protected your PC"*. Click **More info**,
   then **Run anyway**.

SmartScreen reputation builds over time as more users run the binary —
warnings will eventually disappear for signed/popular builds.

---

## Linux

Linux distributions do not impose a blanket code-signing requirement, but the
prebuilt binary carries a runtime library requirement that is unsatisfiable
on some distributions — read this before extracting.

**Runtime requirements.** The Linux artifact is built on GitHub's
`ubuntu-latest` runner, and links against the SONAMEs that runner provides,
in particular `libwebkit2gtk-4.1` (the WebView) and `libxdo.so.3` (pulled in
transitively through `dioxus-desktop`'s native-menu and tray-icon support,
even though bekoedit uses neither). On Debian/Ubuntu, install with
`sudo apt install libwebkit2gtk-4.1-0` if it is not already present.

**`libxdo.so.3` vs `.so.4` — a hard incompatibility, not a missing package.**
Arch and Arch-family distributions ship `libxdo.so.4` only, and OpenSSL 4
(`libssl.so.4`) in place of the OpenSSL 3 (`libssl.so.3`) this binary also
needs. A `.so.3` requirement is a SONAME/ABI break, and there is no
supported way around it — installing the `xdotool` package will not help on a `.so.4`-only system, and
symlinking `.so.4` to `.so.3` is not something this project advises, since it
defeats a versioning guarantee on a guess. On such distributions, the
default Linux binary cannot run; use the Arch archive below, or build from
source, which links against whatever `libxdo` your system actually has:

```sh
cargo install bekoedit
```

**The Arch archive.** Each release also carries a Linux binary built inside an
Arch Linux container, which links `libxdo.so.4`:

```text
bekoedit-<version>-x86_64-unknown-linux-gnu-arch.tar.gz
bekoedit-<version>-x86_64-unknown-linux-gnu-arch.tar.gz.sha256
```

Use it on Arch and Arch-based distributions, where the default archive does
not start. It has the same contents (the binary, `run-linux.sh` and the
documents) and is verified the same way (see
[Checksum verification](#checksum-verification)). It does **not** start on
distributions that ship `libxdo.so.3` (Debian, Ubuntu, Fedora and most
others): use the default archive there. `run-linux.sh` tells the two cases
apart by which `libxdo` is missing.

**The failure is silent from a desktop launcher.** If a required library is
missing, the dynamic loader fails before bekoedit's own code runs — no
window, no dialog, no log message. From a terminal, running the binary
directly shows the real error, e.g.:

```
error while loading shared libraries: libxdo.so.3:
cannot open shared object file: No such file or directory
```

**Check before you launch.** The archive ships `run-linux.sh` at its root,
beside the binary. It checks every library the binary needs, reports any
that don't resolve by name, and — for `libxdo.so.3` and the OpenSSL 3
libraries specifically — explains the incompatibility above and points at the
Arch archive and `cargo install bekoedit`:

```sh
chmod +x run-linux.sh && ./run-linux.sh ./bekoedit
./bekoedit
```

If you'd rather check without running a script, the same underlying check is
one line:

```sh
ldd ./bekoedit | grep 'not found'
```

Empty output means every required library resolves.

On distributions using AppArmor or SELinux you may also need to allow the
binary or place it in a permitted path.

### Arch Linux

An AUR package (`bekoedit`) is **planned, not available yet**. It will build
from source, which sidesteps the `.so.3`/`.so.4` incompatibility above
entirely, since it links against whatever `libxdo` your own system has.
Until it is published, use `cargo install bekoedit`, same as any other
distribution hit by that incompatibility.

---

## Why unsigned?

Paid Apple Developer IDs (USD 99/year) and Windows EV certificates (several
hundred USD/year) are not included in the initial project budget. bekoedit
is fully open-source — you can audit the code, reproduce the build from
source, or verify SHA-256 checksum sidecars published alongside each release.

Once the project reaches a sustainable state, signed distribution through
official channels (Mac App Store, Microsoft Store) is on the future roadmap.

---

## Checksum verification

Each release page on GitHub includes one SHA-256 sidecar per artifact, named
`<artifact>.sha256`. Verify before running:

```sh
# macOS / Linux
shasum -a 256 -c bekoedit-<version>-<target>.tar.gz.sha256

# Windows (PowerShell)
$expected = (Get-Content bekoedit-<version>-<target>.zip.sha256).Split()[0]
$actual = (Get-FileHash bekoedit-<version>-<target>.zip -Algorithm SHA256).Hash.ToLower()
if ($actual -ne $expected) { throw "checksum mismatch" }
```

The command succeeds only when the downloaded artifact matches its published
checksum.

---

## Release evidence

Before 1.0.0 sign-off, maintainers should record the observed local gates,
latest CI run, release workflow artifacts, checksum verification, manual
walkthrough, and accepted risks in the
[Release Evidence Log](release-evidence.md). The evidence log is a template:
copy it for the release candidate and fill it with workflow links, artifact
names, command output summaries, and maintainer decisions.
