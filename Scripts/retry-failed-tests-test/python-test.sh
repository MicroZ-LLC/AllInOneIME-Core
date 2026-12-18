#!/bin/sh
# python3 reads the results (decided-behaviour cases: today's script needs no python3, so these fail before the
# fix). Without python3 on PATH, or when it fails, nothing is proven: the retry isn't accepted, and the message says
# python3 is needed. The PATH below has every command of the system folders but python3 (macOS has /usr/bin/python3).
set -eu
. "$(dirname "$0")/harness.sh"

hide_python
retry_setup python-missing 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "python: no python3 on PATH, a perfect retry: not accepted" rejected 1 PATH="$work/bin:$work/nopy"
grep -q 'python3' "$FAKE/out" \
    || { echo "✘ python: no python3, and the message doesn't say python3 is needed:"; sed 's/^/    /' "$FAKE/out"; failures=$((failures + 1)); }

# A python3 that crashes (no output) proves nothing: not a pass, the first run's status, and a line saying why. Whether
# the retry runs is the script's own choice (python3 also reads the first run's report: first-run-test.sh).
mkdir "$work/crashpy"
printf '#!/bin/sh\nkill -SEGV $$\n' > "$work/crashpy/python3"; chmod +x "$work/crashpy/python3"
retry_setup python-crash 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
status=0
env PATH="$work/crashpy:$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" \
    "$here/retry-failed-tests.sh" swift test --package-path /p --filter Original > "$FAKE/out" 2>&1 || status=$?
if [ "$status" -ne 1 ] || grep -q 'counted as passed' "$FAKE/out" || grep -q '::warning' "$FAKE/out" \
    || [ -s "$FAKE/flaky" ] || ! grep -q '^retry-failed-tests: ' "$FAKE/out"; then
    echo "✘ python: python3 crashes (no output), a perfect retry: status $status (expected the first run's 1), counted as passed, someone named as flaky, or no \"retry-failed-tests:\" line says why:"
    sed 's/^/    /' "$FAKE/out"
    failures=$((failures + 1))
else
    echo "✔ python: python3 crashes (no output), a perfect retry: not accepted"
fi

finish
