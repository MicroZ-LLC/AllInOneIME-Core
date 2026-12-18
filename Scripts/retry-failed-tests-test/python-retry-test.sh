#!/bin/sh
# A python3 that reads the first run's report and then crashes reading the retry's (review of #23: python-test.sh's
# crash case crashes on the first report, so it never reaches the retry's reader). The first report is read by the
# real python3, so a() is run again, and passes; every python3 run after the retry started crashes (SIGSEGV, no output).
# The retry's results are then not proven: the first run's status (3 here, neither 1 nor python3's 139), nothing
# counted as passed or named as flaky, and a "retry-failed-tests:" line saying why. Checked too: the retry ran, and a
# python3 run after it crashed (so the crash was in the retry's validation, not before it).
set -eu
. "$(dirname "$0")/harness.sh"

real_python=$(command -v python3) || { echo "python-retry-test.sh: no python3 on PATH: this case needs one"; exit 1; }
mkdir "$work/latecrashpy"
cat > "$work/latecrashpy/python3" <<EOF
#!/bin/sh
# The fake swift counts its runs in \$FAKE/runs: from the second on, this python3 crashes; before it, it is python3.
if [ "\$(cat "\$FAKE/runs" 2>/dev/null || echo 0)" -ge 2 ]; then
    echo crashed >> "\$FAKE/python-crashed"
    kill -SEGV \$\$
fi
exec "$real_python" "\$@"
EOF
chmod +x "$work/latecrashpy/python3"

retry_setup python-late-crash 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
status=0
env PATH="$work/latecrashpy:$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" \
    "$here/retry-failed-tests.sh" swift test --package-path /p --filter Original > "$FAKE/out" 2>&1 || status=$?
runs=$(cat "$FAKE/runs" 2>/dev/null || echo 0)
if [ "$runs" -ne 2 ] || [ ! -s "$FAKE/python-crashed" ]; then
    echo "✘ python: the case never reached the retry's validation: swift test ran $runs times (expected 2), python3 crashed after the retry: $([ -s "$FAKE/python-crashed" ] && echo yes || echo no)"
    sed 's/^/    /' "$FAKE/out"
    failures=$((failures + 1))
elif [ "$status" -ne 3 ] || grep -q 'counted as passed' "$FAKE/out" || grep -q '::warning' "$FAKE/out" \
    || [ -s "$FAKE/flaky" ] || ! grep -q '^retry-failed-tests: ' "$FAKE/out"; then
    echo "✘ python: python3 reads the first report, then crashes reading the retry's, a perfect retry: status $status (expected the first run's 3), counted as passed, someone named as flaky, or no \"retry-failed-tests:\" line says why:"
    sed 's/^/    /' "$FAKE/out"
    failures=$((failures + 1))
else
    echo "✔ python: python3 reads the first report, then crashes reading the retry's, a perfect retry: not accepted, the first run's status"
fi

finish
