#!/bin/sh
# Checks waiting-tests-threads.c, on Linux: in the tests' program Swift runs 40 tasks that block while the one they all
# wait for still gets its turn, and a program of any other name sees the CPUs there are. Offline.
set -eu
[ "$(uname -s)" = Linux ] || { echo "waiting-tests-threads: only on Linux"; exit 0; }
root=$(cd "$(dirname "$0")/.." && pwd)
run=$(mktemp -d)
trap 'rm -rf "$run"' EXIT
clang -Wall -Werror -shared -fPIC "$root/Scripts/waiting-tests-threads.c" -o "$run/threads.so" -ldl
cat > "$run/main.swift" <<'SWIFT'
import Dispatch
import Foundation
let done = DispatchSemaphore(value: 0)
let work = DispatchSemaphore(value: 0)
for _ in 0..<40 { Task { print(work.wait(timeout: .now() + 45) == .success ? "went on" : "stood still"); work.signal(); done.signal() } }
Task { work.signal() }
for _ in 0..<40 { done.wait() }
print("cpus \(sysconf(Int32(_SC_NPROCESSORS_ONLN)))")
SWIFT
swiftc "$run/main.swift" -o "$run/core-test-runner"
real=$(getconf _NPROCESSORS_ONLN)
tests=$(LD_PRELOAD="$run/threads.so${LD_PRELOAD:+:$LD_PRELOAD}" "$run/core-test-runner")
[ "$(echo "$tests" | grep -c 'went on')" = 40 ] || { echo "the waiting tasks held every place:"; echo "$tests" | sort | uniq -c; exit 1; }
[ "$(echo "$tests" | tail -1)" = "cpus $([ "$real" -gt 64 ] && echo "$real" || echo 64)" ] || { echo "$tests" | tail -1; exit 1; }
[ ! -e "$run/seen" ] || { echo "a mark without a name for it"; exit 1; }
WAITING_TESTS_SEEN="$run/seen" LD_PRELOAD="$run/threads.so${LD_PRELOAD:+:$LD_PRELOAD}" getconf _NPROCESSORS_ONLN > /dev/null
[ ! -e "$run/seen" ] || { echo "another program left the tests' mark"; exit 1; }
WAITING_TESTS_SEEN="$run/seen" LD_PRELOAD="$run/threads.so${LD_PRELOAD:+:$LD_PRELOAD}" "$run/core-test-runner" > /dev/null
[ -e "$run/seen" ] || { echo "the tests' program left no mark"; exit 1; }
other=$(LD_PRELOAD="$run/threads.so${LD_PRELOAD:+:$LD_PRELOAD}" getconf _NPROCESSORS_ONLN)
[ "$other" = "$real" ] || { echo "another program was told of $other CPUs, not $real"; exit 1; }
echo "waiting-tests-threads: OK"
