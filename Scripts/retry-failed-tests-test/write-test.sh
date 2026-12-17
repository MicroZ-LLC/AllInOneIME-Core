#!/bin/sh
# A failed write is never a pass: the verdict comes from the retry's exit status, its results file and the reader's
# own exit status, not from whether a diagnostics file holds text. Provoked from outside through a `mktemp` earlier on
# PATH that makes the script's work folder's diagnostics file `unproven` (its name at 59891e1) lose every write (a link
# to /dev/null: a full disk after the file was made) or refuse it (read-only). The first run exits 3 here, so "the
# first run's status" can't be mistaken for an accidental 1.
set -eu
. "$(dirname "$0")/harness.sh"

real_mktemp=$(command -v mktemp)
sabotage() {    # sabotage NAME null|readonly: $work/NAME-bin/mktemp, whose work folder's `unproven` is spoilt so
    mkdir -p "$work/$1-bin"
    cat > "$work/$1-bin/mktemp" <<EOF
#!/bin/sh
dir=\$("$real_mktemp" "\$@") || exit 1
case \$dir in
    */allinoneime-retry.*)
        if [ "$2" = null ]; then ln -s /dev/null "\$dir/unproven"; else : > "\$dir/unproven"; chmod a-w "\$dir/unproven"; fi ;;
esac
printf '%s\n' "\$dir"
EOF
    chmod +x "$work/$1-bin/mktemp"
}
sabotage lost null
sabotage refused readonly

retry_setup write-lost-crash 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; echo 134 > "$FAKE/run2.rc"
retry_verdict "write: the diagnostics are lost, the retry crashed (134) with no results: fails with the first run's 3" \
    rejected 3 PATH="$work/lost-bin:$work/bin:$PATH"

retry_setup write-lost-nofile 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; echo 0 > "$FAKE/run2.rc"
retry_verdict "write: the diagnostics are lost, the retry wrote no results (exit 0): fails with the first run's 3" \
    rejected 3 PATH="$work/lost-bin:$work/bin:$PATH"

retry_setup write-lost-failed 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; xml 'fail:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 1 > "$FAKE/run2.rc"
retry_verdict "write: the diagnostics are lost, the retry failed again: fails with the first run's 3" \
    rejected 3 PATH="$work/lost-bin:$work/bin:$PATH"

retry_setup write-lost-twin 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "write: the diagnostics are lost, the retry passed: passes (nothing to write down)" passed \
    1 PATH="$work/lost-bin:$work/bin:$PATH"

retry_setup write-refused-crash 'Mod.Suite|a()'
echo 3 > "$FAKE/run1.rc"; echo 134 > "$FAKE/run2.rc"
retry_verdict "write: the diagnostics file is read-only, the retry crashed (134): fails with the first run's 3" \
    rejected 3 PATH="$work/refused-bin:$work/bin:$PATH"

setup write-tmpdir
mkdir "$FAKE/readonly"; chmod a-w "$FAKE/readonly"
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"; printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "$ended" > "$FAKE/run1.log"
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
