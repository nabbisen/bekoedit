#!/usr/bin/env bash
# scripts/check-linux-portability-containers.sh
#
# The only piece of this project's portability tooling allowed to install
# anything, and it only ever does so inside `docker run`, never on the
# host. Pulls a pinned image per distribution, installs the runtime
# dependencies docs/src/distribution.md documents (WebKitGTK 4.1, plus the
# transitive libxdo), then runs check-linux-portability.sh inside the
# container against the mounted binary.
#
# Usage:
#   scripts/check-linux-portability-containers.sh [--only NAME] [--no-exemptions] BINARY
#
# --only NAME        run just that distribution (arch or fedora).
# --no-exemptions    pass no --expect-missing at all: every library must
#                    resolve. RFC-045 slice 3a uses both for the Arch archive,
#                    whose binary links libxdo.so.4 and has no gap to exempt.
#                    The exemptions file keeps its one meaning, the default
#                    Linux (Ubuntu-built) binary's expected gaps.
#
# Fails loudly -- not silently, and not by falling back to a host-local
# check -- if Docker itself is unavailable. Distinguishes "the image pull
# or package install failed" from "the binary's libraries do not resolve":
# a distribution's mirror being down is not a finding about bekoedit, and
# must not be reported as one.
#
# The exemptions are per-distribution, not universal: Fedora ships
# libxdo.so.3 and OpenSSL 3 natively, Arch does not (confirmed by this
# harness's own first real run, and by task 069 for OpenSSL -- see
# DISTRO_EXPECT_MISSING below). Only Arch carries --expect-missing today
# (libxdo.so.3, libssl.so.3, libcrypto.so.3). Deleting it is RFC-045 slice 3's
# job, once bundling or another fix makes it resolve there too -- the
# run must fail the moment a distribution's entry no longer needs its
# exemption, which is exactly the coupling that keeps this honest.

set -euo pipefail

ONLY=""
NO_EXEMPTIONS=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --only)
      if [ "$#" -lt 2 ]; then
        echo "Error: --only requires a distribution name" >&2
        exit 1
      fi
      ONLY="$2"
      shift 2
      ;;
    --no-exemptions)
      NO_EXEMPTIONS=1
      shift
      ;;
    -*)
      echo "Error: unknown option: $1" >&2
      echo "Usage: $0 [--only NAME] [--no-exemptions] BINARY" >&2
      exit 1
      ;;
    *)
      break
      ;;
  esac
done

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 [--only NAME] [--no-exemptions] BINARY" >&2
  exit 1
fi
BIN="$1"

if [ ! -f "$BIN" ]; then
  echo "Error: binary not found at $BIN" >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "Error: docker is not available on this machine. This check only" >&2
  echo "runs inside containers and does not fall back to a host-local" >&2
  echo "check -- installing anything outside a container is out of scope" >&2
  echo "for this tooling (RFC-045 slice 2 SS2.1)." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_ABS="$(cd "$(dirname "$BIN")" && pwd)/$(basename "$BIN")"
INSPECT_SCRIPT="$SCRIPT_DIR/check-linux-portability.sh"

# --- Per-distribution configuration ----------------------------------------
# Images pinned by digest, the same discipline this repository already
# applies to GitHub Actions -- a tag is a moving target, a digest is not.
# Package lists install exactly what docs/src/distribution.md documents as
# the runtime requirement. If a distribution needs more than that to
# resolve everything else, that gap is itself the finding RFC-045 SS5 asks
# this slice to surface -- report it, do not quietly widen the list here.

DISTRO_IMAGES=(
  "archlinux:base@sha256:b0deabeb3d283da2c7f7dbf0eea051b7b2cd0554e0b737cc457fd21683bdcdd1"
  "fedora:44@sha256:6c75d5bf57cb0fa5aa4b92c6a83c86c791644496d9ac230de7711f5b8ec3b898"
)
DISTRO_INSTALL=(
  "pacman -Syu --noconfirm --needed webkit2gtk-4.1 xdotool"
  "dnf install -y webkit2gtk4.1 xdotool"
)
# Per RFC-045 SS3: --expect-missing NAME both permits and requires NAME to
# be unresolved. NOT universal -- confirmed by the first real run of this
# harness (CI run 32002864338): Arch's archlinux:base ships libxdo.so.4
# only (the confirmed-failing case), but Fedora ships libxdo.so.3
# natively, and exempting it there fails as a stale expectation,
# correctly. Task 069: Arch has also moved to OpenSSL 4 (libssl.so.4,
# libcrypto.so.4); libssl.so.3 and libcrypto.so.3 now come only from a
# separate openssl-3 package, which this check must NOT install (that
# would hide what an Arch user meets). So Arch's entry is a space-
# separated list of the three libraries; Fedora still ships OpenSSL 3 and
# its entry stays empty. Leave a distribution's entry empty if its
# container already resolves everything. Slice 3 deletes the Arch entry
# once bundling (or another fix) makes it resolve there too.
#
# Task 043: this same file is release-notes.py's single source of truth for
# whether the release page carries a Linux known-issue note -- not a copy of
# it, not a separate flag. Its row order must match DISTRO_IMAGES and
# DISTRO_INSTALL above, by position.
EXEMPTIONS_FILE="$SCRIPT_DIR/linux-portability-exemptions.tsv"
DISTRO_NAMES=()
DISTRO_EXPECT_MISSING=()
while IFS=$'\t' read -r name expect_missing || [ -n "$name" ]; do
  [ -z "$name" ] && continue
  DISTRO_NAMES+=("$name")
  DISTRO_EXPECT_MISSING+=("$expect_missing")
done <"$EXEMPTIONS_FILE"

overall_status=0

if [ -n "$ONLY" ]; then
  found=0
  for name in "${DISTRO_NAMES[@]}"; do
    [ "$name" = "$ONLY" ] && found=1
  done
  if [ "$found" -eq 0 ]; then
    echo "Error: --only $ONLY names no distribution (have: ${DISTRO_NAMES[*]})" >&2
    exit 1
  fi
fi

for i in "${!DISTRO_NAMES[@]}"; do
  name="${DISTRO_NAMES[$i]}"
  image="${DISTRO_IMAGES[$i]}"
  install_cmd="${DISTRO_INSTALL[$i]}"
  expect_missing="${DISTRO_EXPECT_MISSING[$i]}"
  if [ -n "$ONLY" ] && [ "$name" != "$ONLY" ]; then
    continue
  fi
  if [ "$NO_EXEMPTIONS" -eq 1 ]; then
    expect_missing=""
  fi

  echo "=== $name ($image) ==="

  pull_log="$(mktemp "${TMPDIR:-/tmp}/bekoedit-pull-$name.XXXXXX")"
  if ! docker pull --quiet "$image" >"$pull_log" 2>&1; then
    echo "INFRASTRUCTURE FAILURE: could not pull $image for $name:" >&2
    cat "$pull_log" >&2
    echo "=== $name: INFRASTRUCTURE FAILURE (image pull) -- not a portability finding ===" >&2
    overall_status=1
    rm -f "$pull_log"
    continue
  fi
  rm -f "$pull_log"

  container_script=/work/check-linux-portability.sh
  container_bin=/work/bekoedit

  # The row holds a space-separated list; the inspection script wants one
  # --expect-missing per library (task 069: Arch's row now holds three).
  check_args=""
  for lib in $expect_missing; do
    check_args="$check_args --expect-missing $lib"
  done
  check_args="$check_args $container_bin"

  # 97 is this script's own sentinel for "install failed inside the
  # container", distinct from the inspection script's 0/1, so the two
  # failure classes never get confused by exit code alone.
  container_cmd="
set -e
$install_cmd >/tmp/install.log 2>&1 || { echo INSTALL_FAILED; cat /tmp/install.log; exit 97; }
echo '--- ldd $container_bin (RFC-045 SS8 evidence) ---'
ldd $container_bin || true
echo '--- libxdo shared object dependency closure (RFC-045 SS5.2 caveat) ---'
libxdo_so=\$(ldconfig -p 2>/dev/null | grep -oE '/[^[:space:]]*libxdo\\.so[^[:space:]]*' | head -1)
if [ -z \"\$libxdo_so\" ]; then
  libxdo_so=\$(find / -xdev -name 'libxdo.so*' 2>/dev/null | head -1)
fi
if [ -n \"\$libxdo_so\" ]; then
  echo \"libxdo shared object: \$libxdo_so\"
  ldd \"\$libxdo_so\" || true
else
  echo 'no libxdo shared object found on this system'
fi
echo '--- portability check ---'
sh $container_script $check_args
"

  set +e
  output="$(docker run --rm \
    -v "$INSPECT_SCRIPT:$container_script:ro" \
    -v "$BIN_ABS:$container_bin:ro" \
    "$image" \
    sh -c "$container_cmd" 2>&1)"
  status=$?
  set -e

  echo "$output"

  if [ "$status" -eq 97 ]; then
    echo "=== $name: INFRASTRUCTURE FAILURE (package install) -- not a portability finding ==="
    overall_status=1
  elif [ "$status" -eq 125 ] || [ "$status" -eq 126 ] || [ "$status" -eq 127 ]; then
    # Docker itself reserves these: 125 a daemon/run-invocation error, 126
    # "command cannot be invoked", 127 "command not found". None of them
    # are statements about bekoedit's libraries -- a container that never
    # started is the same class of non-finding as a failed pull or a
    # failed package install.
    echo "=== $name: INFRASTRUCTURE FAILURE (container start, docker run exit $status) -- not a portability finding ==="
    overall_status=1
  elif [ "$status" -ne 0 ]; then
    echo "=== $name: PORTABILITY CHECK FAILED ==="
    overall_status=1
  else
    echo "=== $name: OK ==="
  fi
  echo
done

exit "$overall_status"
