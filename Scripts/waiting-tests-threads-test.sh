#!/bin/sh
# Checks waiting-tests-threads.c, on Linux: in the tests' program 40 tasks that block all start, and the one they
# wait for still gets its turn; a program of any other name sees the CPUs there are. Offline.
set -eu
[ "$(uname -s)" = Linux ] || { echo "waiting-tests-threads: only on Linux"; exit 0; }
root=$(cd "$(dirname "$0")/.." && pwd)
run=$(mktemp -d)
trap 'rm -rf "$run"' EXIT
clang -Wall -Werror -shared -fPIC "$root/Scripts/waiting-tests-threads.c" -o "$run/threads.so" -ldl
cat > "$run/main.swift" <<'SWIFT'
import Dispatch
import Foundation
let started = DispatchSemaphore(value: 0), work = DispatchSemaphore(value: 0), done = DispatchSemaphore(value: 0)
for _ in 0..<40 { Task { started.signal(); work.wait(); work.signal(); done.signal() } }
for count in 0..<40 where started.wait(timeout: .now() + 45) == .timedOut {
    print("only \(count) of 40 waiting tasks started")
    exit(1)
}
Task { work.signal() }
for count in 0..<40 where done.wait(timeout: .now() + 45) == .timedOut {
    print("only \(count) of 40 waiting tasks went on")
    exit(1)
}
print("cpus \(sysconf(Int32(_SC_NPROCESSORS_ONLN)))")
SWIFT
swiftc "$run/main.swift" -o "$run/core-test-runner"
real=$(getconf _NPROCESSORS_ONLN)
tests=$(LD_PRELOAD="$run/threads.so${LD_PRELOAD:+:$LD_PRELOAD}" "$run/core-test-runner") || { echo "$tests"; exit 1; }
[ "$tests" = "cpus $([ "$real" -gt 64 ] && echo "$real" || echo 64)" ] || { echo "$tests"; exit 1; }
[ ! -e "$run/mark" ] || { echo "a mark without a name for it"; exit 1; }
WAITING_TESTS_MARK="$run/mark" LD_PRELOAD="$run/threads.so${LD_PRELOAD:+:$LD_PRELOAD}" getconf _NPROCESSORS_ONLN > /dev/null
[ ! -e "$run/mark" ] || { echo "another program left the tests' mark"; exit 1; }
WAITING_TESTS_MARK="$run/mark" LD_PRELOAD="$run/threads.so${LD_PRELOAD:+:$LD_PRELOAD}" "$run/core-test-runner" > /dev/null
[ -e "$run/mark" ] || { echo "the tests' program left no mark"; exit 1; }
other=$(LD_PRELOAD="$run/threads.so${LD_PRELOAD:+:$LD_PRELOAD}" getconf _NPROCESSORS_ONLN)
[ "$other" = "$real" ] || { echo "another program was told of $other CPUs, not $real"; exit 1; }
echo "waiting-tests-threads: OK"
