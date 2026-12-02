# RFC-045: Release Artifact Portability and Completeness

**Project:** bekoedit
**Status:** Accepted — approved for implementation by the project owner
2026-08-17. Slice 1 (ship the platform scripts) merged as `a9eb427`; slice 2
(the cross-distribution check) merged as `f977fc7`. Moves to `done/` when slice
3 lands. §10 Q1 and Q2 are now answered — on slice 2's evidence plus a verified
local trial (§5.1) — and Q3 was answered by the owner on 2026-10-01.
**Amended 2026-10-21** by the owner's decisions: an interim Arch-built archive
(§5.5, slice 3a) and publishing both AUR packages from CI (§5.6, slice 3b).
Slice 3 itself, the Dioxus 0.8 fix, stays deferred and retires both.
**Handoffs:** [`handoffs/045-release-artifact-portability-and-completeness/`](../handoffs/045-release-artifact-portability-and-completeness/)
**Track:** Distribution
**Priority:** High — the Linux artifact cannot start on a whole family of distributions
**Date:** 2026-08-17
**Related RFCs:** [RFC-024](../done/RFC-024-packaging-and-unsigned-distribution-ux.md), [RFC-025](../done/RFC-025-release-ci-smoke-tests-and-build-verification.md)
**Finding:** `.git-exclude/governance/2026-08-17-linux-artifact-libxdo-finding.md`

---

## 1. Summary

Make the release artifacts work for the people who download them. Two defects,
both long-standing, both found within minutes of the first manual walkthrough
ever run on a non-Ubuntu distribution:

1. The Linux binary **cannot launch** on distributions that ship
   `libxdo.so.4` rather than `.so.3`, and fails silently from a desktop
   launcher.
2. The platform helper scripts are **not in any archive**, so the documented
   first-run instructions for all three platforms reference files the user
   does not have.

## 2. Motivation

bekoedit has published prebuilt binaries since v0.9.0. Nobody had run one on a
distribution other than the Ubuntu family until 2026-08-17, when the owner
extracted the 0.15.0 tarball on CachyOS and it refused to start.

That is the whole motivation: **the artifacts have never been verified to work
on a machine other than the one that built them.** Both defects below follow
from the same gap, and neither is exotic.

### 2.1 The Linux binary is not portable

```
error while loading shared libraries: libxdo.so.3:
cannot open shared object file: No such file or directory
```

`readelf -d` confirms `libxdo.so.3` among the `NEEDED` entries. The chain is
`dioxus-desktop → muda + tray-icon → libxdo → libxdo-sys`. `muda` is Dioxus's
native-menu library and `tray-icon` its system tray — **bekoedit uses neither.**
Its menus are in-app Dioxus components. The dependency is entirely incidental.

The SONAME is fixed at build time by GitHub's `ubuntu-latest` runner. Arch-family
systems provide `libxdo.so.4` only. On the owner's machine, `ldd` resolves 144 of
145 libraries — `libwebkit2gtk-4.1`, `libsoup-3.0` and the rest are all present.
**`libxdo` is the single point of failure.**

The 0.13.1 artifact was downloaded and inspected: identical requirement. Every
Linux artifact this project has shipped carries it.

*Refined by slice 2 (§10 Q1):* the `libxdo.so.3` requirement is as old as the
first prebuilt binary, but the **breakage** is younger — Arch moved to
`libxdo.so.4` on 2026-03-18, so v0.9.0 (2026-06-07) onward was already
unlaunchable there. Distributions still on `xdotool` 3.x are unaffected so far.

Launched from a desktop environment the failure is silent — the loader gives up
before `main()`, so no bekoedit code runs and nothing can report it. That cannot
be fixed inside the binary.

`cargo install bekoedit` is unaffected; it compiles locally against whatever
`libxdo` is present.

### 2.2 The platform scripts are not shipped

`release.yml:131` packages exactly `bekoedit`, `README.md`, `LICENSE`, `NOTICE`,
`CHANGELOG.md`. There is no `scripts/` directory in any archive.

Yet `README.md` has instructed macOS users to run `scripts/run-macos.sh` since
the platform scripts landed in v0.8.0, and Windows users to run
`scripts/run-windows.ps1`. Neither file reaches them.

The macOS case is the worst of the three: `run-macos.sh` strips the quarantine
attribute, which is the *entire* first-run workflow for an unsigned binary
(RFC-024). A macOS user following the README hits "no such file or directory"
before they can clear Gatekeeper.

Task 011 corrected the Linux instructions to use an inline `ldd` command
instead. That was the right fix for one platform under a doc-only task; it is
not the right long-term answer for three.

## 3. Goals

- The Linux artifact starts on mainstream distributions, not only Ubuntu-family.
- Documented first-run instructions reference files the user actually has.
- The gap that hid both — no artifact ever executed off its build machine —
  gets a check, not just a fix.

## 4. Non-goals

- Code signing, on any platform. RFC-024's unsigned posture stands (DEC-009).
- Distribution packaging — no `.deb`, `.rpm`, AUR, Homebrew, or Flatpak. This
  is about the artifacts already published.
  *Amended 2026-10-21:* the AUR is now in scope, through §5.6 only. It is the
  delivery route for §5.5's interim archive, and the owner chose to publish
  both AUR packages from CI. `.deb`, `.rpm`, Homebrew and Flatpak stay out.
- Changing the supported target triples.
- Fixing `muda`/`tray-icon` upstream as a *prerequisite*. Worth pursuing (§5.1),
  but this RFC must not block on someone else's release cycle.

## 5. Part 1 — Linux portability

Four approaches, in the order I would try them.

### 5.1 Remove the dependency (upstream) · the verified fix

bekoedit uses neither native menus nor a tray icon, and the switch to drop the
dependency **already exists upstream**:

- `muda` gates it: `libxdo = ["dep:libxdo"]`, on by default.
- `tray-icon` exposes the same gate (`default = ["libxdo"]`,
  `libxdo = ["muda/libxdo"]`) and already takes `muda` itself with
  `default-features = false`.

Only `dioxus-desktop` takes both dependencies with their defaults, and its own
feature set offers no way to opt out. Cargo features are additive, so **bekoedit
cannot turn this off from its own manifest** — adding a direct `muda` dependency
with `default-features = false` subtracts nothing from what another crate
enables.

**Measured, not assumed (2026-08-24).** A local trial patched `dioxus-desktop`
0.7.9 through `[patch.crates-io]` with three manifest lines —
`default-features = false` on `tray-icon`, and `default-features = false` plus
`features = ["gtk"]` on `muda` — and rebuilt bekoedit 0.15.0 unchanged:

| | shipped 0.15.0 artifact | patched build |
|---|---|---|
| `libxdo-sys` in the graph | present | **absent** — `cargo tree -i` matches no package |
| `DT_NEEDED` entries | 19 | 18 |
| set difference | — | `libxdo.so.3` removed, **nothing added** |
| `check-linux-portability.sh`, Arch-family host | exit 1, `UNRESOLVED: libxdo.so.3` | **exit 0** |
| `--headless-smoke`, same host | exit 127, loader failure before `main()` | **PASSED**, exit 0 |

No bekoedit source changed. The two `dioxus-desktop` warnings the patched build
emits are `#[cfg(all(feature = "devtools", debug_assertions))]`-gated dead code
in any release build — pre-existing upstream, surfaced only because `[patch]`
turns a registry crate into a path crate.

**It is already merged upstream.** [DioxusLabs/dioxus#5749](https://github.com/DioxusLabs/dioxus/pull/5749),
`feat(desktop): make libxdo opt-in on Linux via linux-libxdo`, merged 2026-08-10
(`b6c258b`). It declares `muda` and `tray-icon` with `default-features = false`,
keeps `gtk` on both, and adds an opt-in `linux-libxdo` feature restoring the old
behaviour — mirroring Tauri, which has done this since v2.0.0-alpha.11.

Upstream chose **opt-in** where this RFC had assumed a default-on pass-through
would be needed to avoid changing behaviour for other users. Their choice is
better for us: the fix arrives by simply not enabling the feature, so the
facade-plumbing concern above does not arise at all.

**What still blocks it is a release — and #5749 is not on the 0.7 line.** No
published version carries it: 0.7.9 (ours, 2026-05-08), 0.7.10 and
0.8.0-alpha.1 (both 2026-07-30) all predate the merge, verified against each
version's feature table in the crates.io sparse index. Dioxus keeps per-minor
release branches, and #5749 went to `main`, which is `0.8.0-alpha.1`. The `v0.7`
branch is at 0.7.10 and has no `linux-libxdo` at all.

Two routes were available: backport #5749 to `v0.7` for a 0.7.x patch, or wait
for 0.8.

**Decided 2026-08-24 — wait for Dioxus 0.8 stable.** The owner's call, on the
grounds that the defect is not critical: `cargo install bekoedit` works on
affected distributions today, and both `README.md` and
`docs/src/distribution.md` say so accurately. Nothing is owed upstream — #5749
is merged and closed — so the backport would have been a new optional PR, not
an obligation, and it is not worth opening for a non-critical fix.

**Trigger:** `dioxus-desktop` 0.8.x publishes as stable (not alpha) on
crates.io. Re-open slice 3 then.

**Consequence to plan for:** slice 3 is no longer a standalone dependency bump.
0.8 is a framework-line upgrade for the whole application, so the `libxdo` fix
will arrive as one line item inside that larger piece of work, and should be
scoped with it rather than ahead of it.

### 5.2 Bundle `libxdo` beside the binary · the fallback, and worse than it looked

Ship `libxdo.so.3` in the archive and set an `$ORIGIN`-relative `RPATH` so the
loader finds it.

Still cheap in bytes: ~68 KB against a 4 MB artifact. And slice 2 confirmed it
would be *sufficient* — with the documented dependencies installed,
`libxdo.so.3` is the only unresolved library on Arch, and nothing is unresolved
on Fedora.

**The cost side is what moved.** Slice 2 also established what the split
actually is (§10 Q1): `xdotool` has a 4.x series, Arch adopted it on
2026-03-18, and Fedora and Ubuntu have not. Bundling therefore means shipping —
and owning the security updates for — a **superseded** build of a library
bekoedit never calls, indefinitely, so that a dead code path can satisfy the
loader.

Two of the three caveats are now checked rather than assumed:

- `libxdo`'s own closure (`libX11`, `libXtst`, `libXinerama`, `libxkbcommon`,
  `libxcb`, `libXext`, `libXau`) resolves on **both** distributions slice 2
  tests. Retired.
- Bundling means owning security updates — still true, and heavier now that the
  bundled SONAME is the superseded one.
- Wayland-only systems without XWayland remain **untested**. Neither container
  image has a display server, so slice 2 cannot speak to them.

Keep this as the fallback if §5.1 stalls upstream. Do not start here.

### 5.3 AppImage

The conventional answer to "a Linux binary that runs anywhere": bundle the whole
dependency closure into one self-contained file.

It would also cover any *future* portability break, not just this one. The cost
is that the WebView stack comes with it — `libwebkit2gtk-4.1` and its closure
are large, and the artifact would grow by a large multiple. **I have not
measured it and will not guess**; if this option is pursued, the first task is
to build one and report the size.

It also adds a second Linux artifact type, which touches the release matrix, the
layout checkers, and the evidence process.

**Now disproportionate.** §5.1 removes the single offending library with three
lines of someone else's manifest. Reaching for a whole-closure bundle to solve
the same problem would be a large permanent cost against a small temporary one.
This stays on the list only for a future portability break that §5.1 cannot
address.

### 5.4 Rejected

**Build on a `libxdo.so.4` distribution** — moves the breakage to Ubuntu users,
who are the majority. *(As a replacement for the Ubuntu build. §5.5 adds one
beside it, which moves nothing.)*

**Advise a `.so.3 → .so.4` symlink** — a SONAME bump signals an ABI break. It
may work in practice for `xdo`'s small API; "may work in practice" is not
something this project should tell users to rely on, and if it half-works the
failure mode is a crash rather than a clean load error.

### 5.5 Interim: an Arch-built archive beside the Ubuntu one · **decided 2026-10-21**

**Why now.** The owner registered two AUR packages on 2026-10-19,
[`bekoedit`](https://aur.archlinux.org/packages/bekoedit) (source) and
[`bekoedit-bin`](https://aur.archlinux.org/packages/bekoedit-bin) (binary).
The source package works today: it builds on the user's machine and links
`libxdo.so.4`. A `-bin` package cannot repackage the Ubuntu archive, which
links `libxdo.so.3`. §5.1's fix needs Dioxus 0.8 stable, which does not exist
yet: on the crates.io index, `dioxus-desktop` 0.8.0-alpha.3 is the newest, and
0.7.10 has no `linux-libxdo` feature. Vendoring or `[patch]`ing Dioxus is
ruled out by the owner: upstream is respected as published.

**The route.** Each release also builds the Linux binary **in an Arch Linux
container**, with the same toolchain, lockfile and tests as the Ubuntu build.
That binary links `libxdo.so.4`, so it starts on Arch-family systems, and it
is published as one more archive:
`bekoedit-<version>-x86_64-unknown-linux-gnu-arch.tar.gz`, with its `.sha256`.
The release has eight files instead of six. `bekoedit-bin` repackages it.

**What does not change.** The Ubuntu archive is still the default Linux
download, and its Arch exemption in slice 2's check stays, required as before:
nothing about it is fixed. The release page's "Known issue (Linux)" note
(Q3) stays while that exemption exists, and now points Arch users to the Arch
archive and the AUR.

**Why this is not §5.4's rejected option.** §5.4 rejected building *only* on a
`.so.4` distribution, which would move the breakage to Ubuntu users. This adds
a second binary for the distributions the first cannot serve.

**Checked like the other.** The Arch archive passes the same exact-member
check as the Ubuntu one, and slice 2's harness runs it in the Arch container
**with no exemption**: every library must resolve. It is not run on Fedora,
which has `libxdo.so.3` only; the archive says which distributions it is for.

**Retired by slice 3.** When Dioxus 0.8 stable removes `libxdo`, one binary
starts everywhere again. Slice 3 then removes the Arch build, the eighth and
seventh files, and points `bekoedit-bin` back at the single Linux archive, in
the same change that empties the Arch exemption.

**Cost, recorded.** About 10–15 CI minutes and two files per release, and a
second Linux build job to maintain until slice 3.

### 5.6 Publishing both AUR packages from CI · **decided 2026-10-21**

The owner chose full automation (level 2) over CI preparing files for a manual
push (level 1). This reverses, for the AUR only, the owner's 2026-10-02 rule
that releases to the Microsoft Store and the AUR are manual. **The Microsoft
Store stays manual.**

**What CI does at each tag,** after the GitHub release is published:

1. Renders both PKGBUILDs from templates in the repository, with `pkgver`,
   `pkgrel=1` and real `sha256sums` filled in, and their `.SRCINFO` files.
2. **Proves them before anything is pushed:** in a clean Arch container,
   `makepkg` builds each package from what users will download (the tag's
   source tarball, and the published Arch archive), `namcap` checks it, each
   installs, and the installed binary passes slice 2's check with no exemption
   and `--headless-smoke`.
3. Pushes the two proven files to each AUR repository over SSH.

**The risks of level 2, and what removes each:**

| Risk | Design answer |
|---|---|
| The SSH key leaks from CI and is used against the owner's AUR account | A **separate AUR account**, co-maintainer of these two packages only. Its key is stored only in a GitHub environment, `aur`, that only tag pushes may use. The job that holds it runs no project build, no third-party action, and pins the AUR host key. |
| A broken package goes to users without a human seeing it | Step 2 above: nothing is pushed that has not been built, checked, installed and started from the real downloads. |
| A re-run of an old tag's workflow pushes an older version | The push refuses unless the new `pkgver-pkgrel` is newer than the AUR's, by `vercmp`. Equal and identical is a no-op success. |
| A push failure leaves the release half done | The GitHub release and crates.io do not depend on it. The job is re-runnable, and the manual procedure stays as the fallback. |

**What stays with the owner:** creating the CI account and its key, adding it
as co-maintainer, and storing the key in the `aur` environment, once. After
that, nothing per release.

## 6. Part 2 — ship the platform scripts

Include `scripts/run-linux.sh`, `run-macos.sh`, and `run-windows.ps1` in their
respective archives, so the documented instructions work.

**The layout is asserted in four places and they must move together:**

| Location | What it asserts |
|---|---|
| `.github/workflows/release.yml:131–132` | tar members (Linux, macOS) |
| `.github/workflows/release.yml:146–147` | zip members (Windows) |
| `scripts/check-release-artifacts.sh:21` | `DOCUMENTS` tuple, plus an **exact** member-set comparison that rejects unexpected entries |
| `scripts/test-release-artifacts.sh:32–39` | fixtures for the checker's own tests |

Plus the documented root layout in `docs/src/release-evidence.md`, and the
instructions in `README.md` and `docs/src/distribution.md`.

The exact-set check in `check-release-artifacts.sh` is a feature here: adding a
member without updating it fails the publish job loudly rather than shipping a
surprise. Whatever lands must keep that property — **do not relax it to a subset
match.**

**Per-platform contents**, since shipping a `.ps1` to Linux users is noise:
Linux and macOS tarballs get their own `.sh`; the Windows zip gets the `.ps1`.

## 7. Part 3 — close the gap that hid this

Both defects survived because **no release artifact has ever been executed
anywhere but its build machine.**

The minimum worth adding: after the release workflow builds the Linux archive,
extract it in a container based on a **different** distribution and check that
its libraries resolve — `ldd`, not a full launch, since no display is available.
An Arch-based image would have caught this exact defect at build time.

This does not need a real GUI run, and should not attempt one. It needs to
answer "would this binary start on a machine that is not the builder?" — which
is precisely the question nobody was asking.

macOS and Windows have no equivalent cheap check and are out of scope here.

## 8. Testing

- Part 1: the chosen approach verified on a `libxdo.so.4` system — the owner's
  machine is the reference, and the check is that the extracted artifact
  launches.
- Part 2: `test-release-artifacts.sh` extended so its fixtures cover the new
  members, including negative cases for a *missing* script and an *unexpected*
  extra member. The exact-set property must be demonstrated still to hold.
- Part 3: the container check demonstrated failing against the current 0.15.0
  artifact and passing against whatever Part 1 produces. A gate that cannot be
  shown to fail is not a gate — standing practice in this project, and it
  applies with force to one whose whole purpose is catching what CI missed.

## 9. Slices

| # | Part | Status |
|---|---|---|
| 1 | Part 2 — ship the platform scripts | **Implemented** — merged `a9eb427` |
| 2 | Part 3 — the cross-distribution check | **Implemented** — merged `f977fc7` |
| 3a | Interim Arch-built archive (§5.5) | **Implemented** — merged `d97b1a3`, fixed by task 068 (`c21b743`); manual proof run `39556325411` green: `libxdo.so.4` only, `--headless-smoke` passed. First used by `release.yml` at the next tag |
| 3b | Both AUR packages published from CI (§5.6) | **Implemented** — merged `bd24f66` and `6338b16`; dry run `39608588090` green: both packages rendered, built, `namcap`'d, installed and started in a clean Arch container. The first real push is at the next tag, after the owner's one-time AUR and GitHub setup |
| 3 | Part 1 — Linux portability | **Deferred 2026-08-24** — fixed upstream, unreleased on the 0.7 line. Trigger: Dioxus 0.8 stable (§5.1). Retires 3a |

Deliberately in that order, and it worked as intended: the two cheap slices made
the expensive one measurable.

**Slice 2's gate is slice 3's acceptance test.** The Arch container carries
`--expect-missing libxdo.so.3`, which both permits and *requires* that library
to be absent. Whatever fix lands must make it resolve there and delete the
exemption in the same change, or the check fails. That coupling is deliberate:
the fix cannot land without retiring its own exemption.

## 10. Open questions

### Q1 — how do we fix Linux portability? · **answered: §5.1, with §5.2 as fallback**

The question as originally posed was "§5.2 or §5.3 — bundle `libxdo`, or ship an
AppImage?", with the honest caveat that the evidence was one machine. Slice 2
widened it, and the answer changed because *what the problem is* changed.

**This is not a distribution quirk. It is a migration in progress.**

| Distribution | `xdotool` | Provides | Observed |
|---|---|---|---|
| Arch (`extra/x86_64`) | 4.20260303.1, updated 2026-03-18 | `libxdo.so.4` | `/usr/lib/libxdo.so.4`; `libxdo.so.3` not found |
| Fedora 44 (current stable) | 3.20211022.1 | `libxdo.so.3` | `/lib64/libxdo.so.3`; zero unresolved |
| Fedora rawhide (`.fc45`) | 3.20211022.1-11 | `libxdo.so.3` | not yet migrated |
| Ubuntu (`ubuntu-latest`, the builder) | — | `libxdo.so.3` | the artifact's own `NEEDED` entry is the evidence |

Arch is not peculiar. Arch is **first**. The affected set is "distributions that
have adopted xdotool 4.x" — currently Arch-family, and it only grows.

Three consequences:

1. **§5.1 is the fix**, and it is verified rather than hoped for. It removes the
   dependency instead of picking a side of the split.
2. **§5.2 is the fallback**, not "the pragmatic answer". Bundling pins the side
   upstream has already left.
3. **Both distributions stay in slice 2's matrix**, even though Fedora passes
   today. When Ubuntu adopts xdotool 4.x the builder begins emitting binaries
   that need `libxdo.so.4` and the breakage inverts — Arch goes green, Fedora
   goes red. A single-distribution matrix would sail straight through that. Two
   distributions on opposite sides of a live SONAME migration is the
   instrument, not redundancy.

**Slice 3 is reshaped accordingly:** pursue §5.1 upstream (Q2) and hold §5.2 in
reserve. Either way, slice 2's Arch container is the acceptance test.

**Update 2026-12-02: OpenSSL is the second migration.** Arch's `openssl`
package moved to OpenSSL 4 (`libssl.so.4`), with `.so.3` left to a separate
`openssl-3` package. The Ubuntu binary needs `libssl.so.3` and
`libcrypto.so.3`, so the cross-distribution check went red on Arch, and Fedora
44 passed. The link comes from upstream again: `dioxus-desktop` 0.7.9 takes
`tungstenite` with `native-tls` unconditionally on non-Android targets, for its
local edits WebSocket. Cargo features only add, so we cannot remove it. Task
069 adds both libraries to Arch's expected gaps for the Ubuntu binary. The Arch
archive builds against OpenSSL 4 (`openssl-sys` 0.9.116 builds against 4.1.1
headers, checked) and keeps its no-exemption check. This is the same
instrument doing its job: two distributions on opposite sides of a migration.

### Q2 — should §5.1 be raised with Dioxus? · **moot: it was already merged, 2026-08-10**

The question is answered by the fact that the work was already done. The owner
authored [DioxusLabs/dioxus#5749](https://github.com/DioxusLabs/dioxus/pull/5749)
and it merged on 2026-08-10, a week before the CachyOS walkthrough that opened
this RFC.

This RFC proposed filing something that already existed. A search of the
official repository before drafting would have found it; that step is now part
of the record rather than glossed over.

**Status record:** `.git-exclude/governance/2026-08-24-dioxus-libxdo-upstream-status.md`

Nothing to file. What remains is a published release containing the merge —
see §5.1.

### Q3 — does the release page need a Linux caveat? · **answered 2026-10-01: yes, while slice 3 is open**

**Answer (owner, 2026-10-01).** The release page carries a short "Known issue (Linux)"
note below the CHANGELOG copy, pointing to `cargo install bekoedit`. It is printed only
while the portability check's Arch exemption (`libxdo.so.3`) exists, so slice 3's
removal of that exemption also removes the note. The 0.17.0 page was edited by hand
the same day. The automatic version is task 043. *From slice 3a, the note points
Arch users to the Arch archive and the AUR as well (§5.5).* The original question
follows.

No longer time-boxed. Slice 3's deferral to Dioxus 0.8 stable (§5.1) means the
wait is open-ended, and any release cut in the meantime — including one carrying
slices 1 and 2 — ships a binary that still cannot start on Arch-family systems.
A caveat costs one paragraph on the release page; the alternative is a silent
failure for those users on every release until 0.8 lands. Users on Arch-family distributions still
download a binary that cannot start, and will until slice 3 lands.
`docs/src/distribution.md` and `README.md` say so; the release page does not.
`cargo install bekoedit` is the working route there and is unaffected by any of
this.
