#!/bin/sh
# A lost write is never a pass: what decides is the retry's exit status, its results file and the reader's own exit
# status, and the one file the script writes that the reader reads, the list of tests asked for (`asked.tsv` in its
# work folder), can only take a pass away when a write to it goes wrong. Provoked from outside through a `mktemp`
# earlier on PATH that spoils that file in the script's work folder before the script writes it: every write lost (a
# link to /dev/null: a full disk after the file was made) or refused (read-only). A control links it to a file of this
# test's instead, which must then name the test asked for: the file spoilt is one the script writes (review 3 of #9:
# these cases once spoilt `unproven`, a file the script no longer wrote, and proved nothing). The first run exits 3
# here, so "the first run's status" can't be mistaken for an accidental 1.
set -eu
. "$(dirname "$0")/harness.sh"

asked=asked.tsv    # the list of tests asked for, in the script's work folder
real_mktemp=$(command -v mktemp)
sabotage() {    # sabotage NAME null|readonly|copy: $work/NAME-bin/mktemp, whose work folder's $asked is spoilt so
    mkdir -p "$work/$1-bin"
    cat > "$work/$1-bin/mktemp" <<EOF
#!/bin/sh
dir=\$("$real_mktemp" "\$@") || exit 1
case \$dir in
    */allinoneime-retry.*)
        case $2 in
            null) ln -s /dev/null "\$dir/$asked" ;;
            readonly) : > "\$dir/$asked"; chmod a-w "\$dir/$asked" ;;
            copy) ln -s "$work/$1-bin/copy" "\$dir/$asked" ;;
        esac ;;
esac
printf '%s\n' "\$dir"
EOF
    chmod +x "$work/$1-bin/mktemp"
}
sabotage lost null
sabotage refused readonly
sabotage copy copy

# The control: the list kept in a file of this test's, a perfect retry passes, and the file names the test.
retry_setup write-copy 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "write: the list of tests asked for kept in a file of the test's, the retry passed: passes" passed \
    1 PATH="$work/copy-bin:$work/bin:$PATH"
grep -Fq 'a()' "$work/copy-bin/copy" 2>/dev/null || {
    echo "✘ write: the script wrote no list of tests asked for to $asked: the write: cases spoil a file it doesn't write"
    failures=$((failures + 1))
}

retry_setup write-lost-crash 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; echo 134 > "$FAKE/run2.rc"
retry_verdict "write: the list of tests asked for is lost, the retry crashed (134) with no results: fails with the first run's 3" \
    rejected 3 PATH="$work/lost-bin:$work/bin:$PATH"

retry_setup write-lost-nofile 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; echo 0 > "$FAKE/run2.rc"
retry_verdict "write: the list of tests asked for is lost, the retry wrote no results (exit 0): fails with the first run's 3" \
    rejected 3 PATH="$work/lost-bin:$work/bin:$PATH"

retry_setup write-lost-failed 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; xml 'fail:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 1 > "$FAKE/run2.rc"
retry_verdict "write: the list of tests asked for is lost, the retry failed again: fails with the first run's 3" \
    rejected 3 PATH="$work/lost-bin:$work/bin:$PATH"

# The one that only the lost write decides: the control's perfect retry, its list lost, proves nothing.
retry_setup write-lost-passed 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "write: the list of tests asked for is lost, the retry passed: fails with the first run's 3" \
    rejected 3 PATH="$work/lost-bin:$work/bin:$PATH"

# refused NAME: runs the script (after retry_setup, run1.rc 3 and the second run's files) with the list of tests asked
# for read-only, and checks that it isn't a pass: it exits with the first run's 3, counts nothing as passed, names
# nobody as flaky and says why on a "retry-failed-tests: …" line. Whether it runs the retry is its own choice.
refused() {
    status=0
    env PATH="$work/refused-bin:$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" \
        "$here/retry-failed-tests.sh" swift test --package-path /p --filter Original --skip Skipped > "$FAKE/out" 2>&1 \
        || status=$?
    if [ "$status" -eq 0 ] || grep -q 'counted as passed' "$FAKE/out" || grep -q '::warning' "$FAKE/out" \
        || [ -s "$FAKE/flaky" ]; then
        problem="a pass (status $status), or someone named as flaky"
    elif [ "$status" -ne 3 ]; then
        problem="not a pass, but status $status, not the first run's 3"
    elif ! grep -q '^retry-failed-tests: ' "$FAKE/out"; then
        problem="no \"retry-failed-tests: …\" line says why"
    else
        echo "✔ $1"
        return 0
    fi
    echo "✘ $1: $problem"
    sed 's/^/    /' "$FAKE/out"
    failures=$((failures + 1))
}

retry_setup write-refused-crash 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; echo 134 > "$FAKE/run2.rc"
refused "write: the list of tests asked for is read-only, the retry crashed (134): fails with the first run's 3"

retry_setup write-refused-passed 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
refused "write: the list of tests asked for is read-only, the retry passed: fails with the first run's 3"

setup write-tmpdir
mkdir "$FAKE/readonly"; chmod a-w "$FAKE/readonly"
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"; printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "$(ended 1)" > "$FAKE/run1.log"
echo 3 > "$FAKE/run1.rc"; xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
status=0
env PATH="$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" TMPDIR="$FAKE/readonly" \
    "$here/retry-failed-tests.sh" swift test --package-path /p --filter Original > "$FAKE/out" 2>&1 || status=$?
chmod u+w "$FAKE/readonly"
if [ "$status" -eq 0 ] || grep -q 'counted as passed' "$FAKE/out" || [ -s "$FAKE/flaky" ]; then
    echo "✘ write: a read-only TMPDIR (no work folder): counted as passed (status $status)"; sed 's/^/    /' "$FAKE/out"
    failures=$((failures + 1))
else
    echo "✔ write: a read-only TMPDIR (no work folder): not a pass"
fi

finish
