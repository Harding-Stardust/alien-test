#!/usr/bin/env bash
# Build Alien from source on an x86-64 Linux machine (e.g. a GitHub Codespace),
# cross-compile the test programs to Windows .exe files and compare one small benchmark with C.
# Usage: bash run.sh        (safe to run again, finished steps are skipped)
set -euo pipefail

G_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
G_WORK="$HOME/alien-work"
G_SRC="$G_WORK/alien"
G_OUT="$G_HERE/out"
G_TARGET="x86-64-pc-windows-msvc"
G_COMMIT="ac941e0beb3a5c05811882bd43f104930b72bff6"     # Alien changes hourly, this commit passed their own cold bootstrap job

log() { echo "[$(date +%T)] $*"; }

install_packages() {
    if command -v x86_64-w64-mingw32-gcc >/dev/null && command -v gcc >/dev/null && command -v make >/dev/null; then return; fi
    log "Installing gcc, make and MinGW"
    sudo apt-get update -qq
    sudo apt-get install -y -qq --no-install-recommends git make gcc libc6-dev gcc-mingw-w64-x86-64-win32
}

fetch_source() {
    if [ "$(git -C "$G_SRC" rev-parse HEAD 2>/dev/null)" = "$G_COMMIT" ]; then return; fi
    log "Fetching Alien $G_COMMIT"
    git init --quiet "$G_SRC"
    git -C "$G_SRC" fetch --quiet --depth 1 https://github.com/alienlang/alien "$G_COMMIT"
    git -C "$G_SRC" checkout --quiet --detach FETCH_HEAD
}

# Run a command and print a status line every minute, so a silent build does not look dead or idle
run_with_heartbeat() {
    local l_pid l_rc=0 l_start=$SECONDS
    "$@" &
    l_pid=$!
    while kill -0 "$l_pid" 2>/dev/null; do
        sleep 5
        if (( (SECONDS - l_start) % 60 < 5 )); then
            log "still running, $(( (SECONDS - l_start) / 60 )) min, memory used: $(free -m | awk '/Mem/{print $3 " of " $2 " MB"}')"
        fi
    done
    wait "$l_pid" || l_rc=$?
    return "$l_rc"
}

# Same steps as "make bootstrap" on Linux, but only builds the alien CLI instead of all tools
build_alien() {
    cd "$G_SRC"
    mkdir -p build
    if [ ! -x build/alien-compiler ]; then
        log "Bootstrapping the compiler (the slow step, only needed once)"
        make build/xa_compiler_all.aln     # Joins all compiler modules into one file
        gcc -O3 -std=c11 -o "$G_WORK/stage0_vm" tools/bootstrap/stage0_vm.c -lm
        run_with_heartbeat "$G_WORK/stage0_vm" --bootstrap build/xa_compiler_all.aln build/alien-compiler
    fi
    if [ ! -x build/alien ]; then
        log "Building the alien command line tool"
        run_with_heartbeat make NO_CACHE=1 COMPILER=build/alien-compiler build/alien
    fi
}

# Link one COFF object twice: plain, and with a manifest that makes the Windows "A" functions use UTF-8
build_windows_exe() {
    local l_name="$1"
    log "Compiling $l_name.aln for Windows"
    time build/alien --target "$G_TARGET" --file "$G_HERE/$l_name.aln" --out-obj "$G_WORK/$l_name.obj" || return 1
    x86_64-w64-mingw32-gcc "$G_WORK/$l_name.obj" -o "$G_OUT/$l_name.exe" -lws2_32 -lbcrypt || return 1
    x86_64-w64-mingw32-gcc "$G_WORK/$l_name.obj" "$G_WORK/app_res.o" -o "$G_OUT/${l_name}_utf8.exe" -lws2_32 -lbcrypt
}

run_benchmark() {
    log "Benchmark: recursive fib(42), Alien -O2 versus gcc -O2"
    build/alien -O2 --file "$G_HERE/fib.aln" --out-elf "$G_WORK/fib_alien" || return 1
    gcc -O2 "$G_HERE/fib.c" -o "$G_WORK/fib_c" || return 1
    local l_i
    for l_i in 1 2 3; do
        echo "--- Alien, run $l_i"; time "$G_WORK/fib_alien" || return 1
        echo "--- C, run $l_i"; time "$G_WORK/fib_c"
    done
}

main() {
    if [ "$(uname -sm)" != "Linux x86_64" ]; then log "This script needs Linux on x86-64"; exit 1; fi
    mkdir -p "$G_WORK" "$G_OUT"
    install_packages
    fetch_source
    build_alien
    cp build/alien-compiler build/alien "$G_OUT/"     # Keep a copy so the bootstrap never has to be repeated
    git rev-parse HEAD > "$G_OUT/alien_commit.txt"     # Needed for the bug report
    (cd "$G_HERE" && x86_64-w64-mingw32-windres app.rc -o "$G_WORK/app_res.o")
    local l_name
    for l_name in hello aao; do
        build_windows_exe "$l_name" || log "FAILED: $l_name (continuing)"
    done
    run_benchmark || log "FAILED: benchmark"
    log "Done. Download the .exe files from: $G_OUT"
    ls -l "$G_OUT"
}

main "$@"
