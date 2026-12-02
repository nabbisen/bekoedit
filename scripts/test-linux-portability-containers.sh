#!/usr/bin/env bash
# Self-test for scripts/check-linux-portability-containers.sh and
# scripts/run-linux.sh (task 069), with a stub `docker` and a stub `ldd`.
# Nothing is pulled, installed or started: `docker pull` succeeds, and
# `docker run IMAGE sh -c SCRIPT` runs SCRIPT here, with the container's
# paths rewritten to the real ones, and with `pacman`, `dnf`, `ldconfig` and
# `find` stubbed so the SCRIPT's install step and its libxdo search do
# nothing. `ldd` prints a fixture: the library list the binary would show on
# that distribution. The real exemptions file is the one under test.
# Run from the repo root: bash scripts/test-linux-portability-containers.sh

set -u
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HARNESS="$SCRIPT_DIR/check-linux-portability-containers.sh"
INSPECT="$SCRIPT_DIR/check-linux-portability.sh"
RUNLINUX="$SCRIPT_DIR/run-linux.sh"
FAILURES=0
CASES=0
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/stubs"
mkdir -p "$STUBS"
BIN="$WORK/bekoedit"
echo "not a real binary" >"$BIN"

for tool in pacman dnf ldconfig find; do
  printf '#!/bin/sh\nexit 0\n' >"$STUBS/$tool"
  chmod +x "$STUBS/$tool"
done

# ldd: prints the fixture $STUB_LDD_FILE names.
cat >"$STUBS/ldd" <<'LDD'
#!/bin/sh
cat "$STUB_LDD_FILE"
LDD

# docker: pull succeeds; run picks the fixture by image name, rewrites the
# container's paths, and runs the script here.
cat >"$STUBS/docker" <<'DOCKER'
#!/bin/bash
case "$1" in
  pull) exit 0 ;;
  run)
    image=""; script=""
    for arg in "$@"; do
      case "$arg" in
        archlinux:*) image=arch ;;
        fedora:*) image=fedora ;;
      esac
      script="$arg"
    done
    export STUB_LDD_FILE="$STUB_FIXTURE_DIR/$image.ldd"
    [ -f "$STUB_LDD_FILE" ] || { echo "stub docker: no fixture for $image" >&2; exit 125; }
    # Placeholders first: a substituted path may itself contain /work/bekoedit
    # (GitHub's runner checks out to /home/runner/work/bekoedit/bekoedit), and
    # a second rewrite must never reach into it.
    script="${script//\/work\/check-linux-portability.sh/@INSPECT@}"
    script="${script//\/work\/bekoedit/@BIN@}"
    script="${script//@INSPECT@/$STUB_INSPECT}"
    script="${script//@BIN@/$STUB_BIN}"
    exec sh -c "$script"
    ;;
esac
exit 1
DOCKER
chmod +x "$STUBS/ldd" "$STUBS/docker"
chmod +x "$STUBS/docker"

ldd_lines() { # <missing lib>... : a fixture where those are "not found"
  local resolved=(libwebkit2gtk-4.1.so.0 libgtk-3.so.0 libxdo.so.3 libssl.so.3 libcrypto.so.3 libc.so.6)
  local lib missing
  for lib in "${resolved[@]}"; do
    missing=0
    for m in "$@"; do [ "$m" = "$lib" ] && missing=1; done
    if [ "$missing" -eq 1 ]; then
      printf '\t%s => not found\n' "$lib"
    else
      printf '\t%s => /usr/lib/%s (0x00007f0000000000)\n' "$lib" "$lib"
    fi
  done
}

# case <name> <expected exit: 0|1> <pattern or ''> <not-pattern or ''> <arch missing...> -- <fedora missing...> -- <harness args...>
run_case() {
  local name="$1" want="$2" pattern="$3" anti="$4"
  shift 4
  local arch=() fedora=() args=() part=0
  for a in "$@"; do
    if [ "$a" = "--" ]; then part=$((part + 1)); continue; fi
    case "$part" in 0) arch+=("$a") ;; 1) fedora+=("$a") ;; *) args+=("$a") ;; esac
  done
  local fx="$WORK/fx-$CASES"
  mkdir -p "$fx"
  ldd_lines "${arch[@]}" >"$fx/arch.ldd"
  ldd_lines "${fedora[@]}" >"$fx/fedora.ldd"
  CASES=$((CASES + 1))
  local out status
  out=$(PATH="$STUBS:$PATH" STUB_FIXTURE_DIR="$fx" STUB_INSPECT="$INSPECT" STUB_BIN="$BIN" \
    bash "$HARNESS" "${args[@]}" "$BIN" 2>&1)
  status=$?
  local ok=1
  [ "$status" -eq "$want" ] || ok=0
  [ -z "$pattern" ] || printf '%s' "$out" | grep -qF -- "$pattern" || ok=0
  [ -z "$anti" ] || ! printf '%s' "$out" | grep -qF -- "$anti" || ok=0
  if [ "$ok" -eq 1 ]; then
    echo "ok:   $name"
  else
    echo "FAIL: $name -- exit $status (wanted $want), pattern '$pattern', must not contain '$anti':"
    printf '%s' "$out" | sed 's/^/        /'
    FAILURES=$((FAILURES + 1))
  fi
}

# --- the harness ------------------------------------------------------------
# The harness cases, run once from where this script lives and once from a copy
# under a path shaped like GitHub's runner checkout (.../work/bekoedit/...), as
# a path-rewriting test must be (task 069 follow-up).
harness_cases() { # <label prefix>
  local LABEL="$1"
  run_case "${LABEL}Arch, all three libraries missing: the default run passes" 0 \
    "=== arch: OK ===" "PORTABILITY CHECK FAILED" \
    libxdo.so.3 libssl.so.3 libcrypto.so.3 -- -- --only arch
  run_case "${LABEL}Arch, all three missing: each is reported as permitted" 0 \
    "expected missing (permitted): libcrypto.so.3" "UNRESOLVED" \
    libxdo.so.3 libssl.so.3 libcrypto.so.3 -- -- --only arch
  run_case "${LABEL}Arch, only libxdo.so.3 missing: a stale expectation, naming both OpenSSL libraries" 1 \
    "STALE EXPECTATION (library resolves): libssl.so.3" "=== arch: OK ===" \
    libxdo.so.3 -- -- --only arch
  run_case "${LABEL}Arch, only libxdo.so.3 missing: libcrypto.so.3 is named too" 1 \
    "STALE EXPECTATION (library resolves): libcrypto.so.3" "" \
    libxdo.so.3 -- -- --only arch
  run_case "${LABEL}Arch, a fourth library missing: not permitted" 1 \
    "UNRESOLVED (not permitted): libgtk-3.so.0" "" \
    libxdo.so.3 libssl.so.3 libcrypto.so.3 libgtk-3.so.0 -- -- --only arch
  run_case "${LABEL}Fedora, nothing missing: passes with its empty row" 0 \
    "=== fedora: OK ===" "" \
    -- -- --only fedora
  run_case "${LABEL}Fedora, libssl.so.3 missing: not permitted, it still ships OpenSSL 3" 1 \
    "UNRESOLVED (not permitted): libssl.so.3" "" \
    -- libssl.so.3 -- --only fedora
  run_case "${LABEL}the Arch archive's check (--no-exemptions): passes with nothing missing" 0 \
    "=== arch: OK ===" "" \
    -- -- --only arch --no-exemptions
  run_case "${LABEL}the Arch archive's check: a missing libssl.so.3 is not exempted" 1 \
    "UNRESOLVED (not permitted): libssl.so.3" "" \
    libssl.so.3 -- -- --only arch --no-exemptions
}

harness_cases ""

RUNNER_SHAPED="$WORK/work/bekoedit/scripts"
mkdir -p "$RUNNER_SHAPED"
cp "$HARNESS" "$INSPECT" "$SCRIPT_DIR/linux-portability-exemptions.tsv" "$RUNNER_SHAPED/"
HARNESS="$RUNNER_SHAPED/check-linux-portability-containers.sh"
INSPECT="$RUNNER_SHAPED/check-linux-portability.sh"
harness_cases "[from a runner-shaped path] "

# --- run-linux.sh -------------------------------------------------------------
run_script() { # <name> <exit> <pattern> <anti> <missing...>
  local name="$1" want="$2" pattern="$3" anti="$4"
  shift 4
  CASES=$((CASES + 1))
  local fx="$WORK/rl-$CASES"
  mkdir -p "$fx"
  ldd_lines "$@" >"$fx/arch.ldd"
  local out status
  out=$(PATH="$STUBS:$PATH" STUB_LDD_FILE="$fx/arch.ldd" sh "$RUNLINUX" "$BIN" 2>&1)
  status=$?
  local ok=1
  [ "$status" -eq "$want" ] || ok=0
  [ -z "$pattern" ] || printf '%s' "$out" | grep -qF -- "$pattern" || ok=0
  [ -z "$anti" ] || ! printf '%s' "$out" | grep -qF -- "$anti" || ok=0
  if [ "$ok" -eq 1 ]; then
    echo "ok:   $name"
  else
    echo "FAIL: $name -- exit $status (wanted $want), pattern '$pattern', must not contain '$anti':"
    printf '%s' "$out" | sed 's/^/        /'
    FAILURES=$((FAILURES + 1))
  fi
}

run_script "run-linux.sh: nothing missing launches" 0 "resolve on this system" ""
run_script "run-linux.sh: a missing libssl.so.3 points at the Arch archive" 1 \
  "OpenSSL 4" "libxdo.so.4 is what the Arch archive needs" libssl.so.3
run_script "run-linux.sh: a missing libcrypto.so.3 gets the same advice" 1 \
  "-arch.tar.gz" "" libcrypto.so.3
run_script "run-linux.sh: a missing libssl.so.3 alone gets no libxdo advice" 1 \
  "cargo install bekoedit" "comes from the 'xdotool' package" libssl.so.3
run_script "run-linux.sh: a missing libxdo.so.3 still gets its own advice, and no OpenSSL advice" 1 \
  "comes from the 'xdotool' package" "OpenSSL 4" libxdo.so.3
run_script "run-linux.sh: a missing libgtk-3.so.0 gets neither" 1 \
  "will fail to launch" "OpenSSL 4" libgtk-3.so.0

echo ""
echo "test-linux-portability-containers: $CASES case(s), $FAILURES failure(s)"
[ "$FAILURES" -eq 0 ]
