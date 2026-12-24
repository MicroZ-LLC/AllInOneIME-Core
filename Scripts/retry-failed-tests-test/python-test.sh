#!/bin/sh
# python3 reads the results. Without python3 on PATH (the Linux CI container's) a POSIX shell/awk reader reads the retry's
# report instead and accepts it only when it can fully check it: the plain passing retry is accepted, anything a
# python3 reader refuses stays refused (retry-failed-tests-test.sh runs gate, xml, evidence, write, list and runs again
# without python3). A python3 that is on PATH but fails or crashes proves nothing. The PATH below has every command of
# the system folders but python3 (macOS has /usr/bin/python3).
set -eu
. "$(dirname "$0")/harness.sh"

hide_python
retry_setup python-missing 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "python: no python3 on PATH, a perfect retry: accepted by the shell reader" passed 0 PATH="$work/bin:$work/nopy"

retry_setup python-missing-failed 'Mod.Suite|a()'
xml 'fail:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 1 > "$FAKE/run2.rc"
retry_verdict "python: no python3 on PATH, a retry that failed: not accepted" rejected 1 PATH="$work/bin:$work/nopy"

retry_setup python-missing-skipped 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="0">\n      <skipped />\n    </testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "python: no python3 on PATH, a retry that skipped the test: not accepted" rejected 1 PATH="$work/bin:$work/nopy"

retry_setup python-missing-unfinished 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" />\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "python: no python3 on PATH, a retry whose test has no finished time: not accepted" rejected 1 PATH="$work/bin:$work/nopy"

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
