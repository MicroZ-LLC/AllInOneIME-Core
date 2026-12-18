#!/bin/sh
# Which runs of retry-failed-tests.sh are run again, and how: a test that fails once then passes is run again alone
# (the first run's arguments, its scratch folder) and counts as passed; one that fails again, a build error, a crash,
# too many failures, a name `swift test list` doesn't know, a failure the results don't hold and an XCTest failure
# each keep the first run's failure.
set -eu
. "$(dirname "$0")/harness.sh"

setup flaky
xml 'fail:Mod.Suite|a()' 'fail:Mod.Suite.Inner|b(_:)' 'fail:Mod|c()' 'pass:Mod.Suite|passes()' > "$FAKE/run1.xml"
printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "✘ Test b(_:) with 2 test cases failed after 1 seconds with 1 issue." "✘ Test c() failed after 1 seconds with 1 issue." "$(ended 3)" > "$FAKE/run1.log"
echo 1 > "$FAKE/run1.rc"
xml 'pass:Mod.Suite|a()' 'pass:Mod.Suite.Inner|b(_:)' 'pass:Mod|c()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
check "failed once, passed alone: passes, named as flaky" 0 2
grep -qx -- '--no-parallel' "$FAKE/run2.args" && grep -qx -- '--skip-build' "$FAKE/run2.args" \
    && grep -Fqx -- '^Mod\.Suite/a\(\)|^Mod\.Suite/Inner/b\(_:\)|^Mod\.c\(\)' "$FAKE/run2.args" \
    && ! grep -Fqx Original "$FAKE/run2.args" && grep -Fqx Skipped "$FAKE/run2.args" && grep -Fqx /p "$FAKE/run2.args" \
    || { echo "✘ the second run's arguments:"; sed 's/^/    /' "$FAKE/run2.args"; failures=$((failures + 1)); }
[ "$(cat "$FAKE/flaky")" = "$(printf 'Mod.Suite/a()\nMod.Suite/Inner/b(_:)\nMod.c()')" ] && grep -q '::warning' "$FAKE/out" \
    || { echo "✘ the flaky tests weren't named"; failures=$((failures + 1)); }

# A run that built in its own scratch folder: the list is asked there (the fake finds the tests nowhere else), without
# building, and the second run builds nowhere else. (list-test.sh: the other options that choose the build.)
for extra in "--scratch-path /s" "--scratch-path=/s"; do
    case $extra in *=*) setup scratch-equals ;; *) setup scratch-apart ;; esac
    xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"; printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "$(ended 1)" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
    xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
    check "the first run's scratch folder ($extra): the list and the second run use it" 0 2
    grep -qx -- '--skip-build' "$FAKE/list.args" \
        && { grep -Fqx -- '--scratch-path=/s' "$FAKE/run2.args" || grep -Fqx /s "$FAKE/run2.args"; } \
        || { echo "✘ the scratch folder wasn't passed on:"; sed 's/^/    /' "$FAKE/list.args" "$FAKE/run2.args"; failures=$((failures + 1)); }
done
extra=""

setup real
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"; printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "$(ended 1)" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
xml 'fail:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 1 > "$FAKE/run2.rc"
check "failed again alone: fails" 1 2

setup build
echo "error: compile failed" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
check "build error: not run again" 1 1

setup crash
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"; echo "◇ Test a() started." > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
check "crash (no end of run): not run again" 1 1

setup many
xml 'fail:Mod.Suite|a()' 'fail:Mod|c()' > "$FAKE/run1.xml"
printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "✘ Test c() failed after 1 seconds with 1 issue." "$(ended 2)" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
check "more failures than the limit: not run again" 1 1 RETRY_LIMIT=1

setup unknown
xml 'fail:Mod.Other|z()' > "$FAKE/run1.xml"; printf '%s\n' "✘ Test z() failed after 1 seconds with 1 issue." "$(ended 1)" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
check "a name swift test list doesn't know: not run again" 1 1

setup xctest
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"
printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "$(ended 1)" "Executed 3 tests, with 1 failure" > "$FAKE/run1.log"
echo 1 > "$FAKE/run1.rc"
check "an XCTest failure: not run again" 1 1

setup unaccounted    # the run's line counts the one issue the report holds: only the printed c() is unaccounted
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"
printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "✘ Test c() failed after 1 seconds with 1 issue." "$(ended 1)" > "$FAKE/run1.log"
echo 1 > "$FAKE/run1.rc"
check "a failure the results don't hold: not run again" 1 1

setup passes
echo 0 > "$FAKE/run1.rc"
check "passing: run once" 0 1

setup gate-limit
for fn in a b c d e f; do xml "fail:Mod.Suite|$fn()"; done | grep '<testcase\|<failure\|</testcase' > "$FAKE/cases"
{ echo "$head"; cat "$FAKE/cases"; echo "$tail"; } > "$FAKE/run1.xml"
for fn in a b c d e f; do echo "✘ Test $fn() failed after 1 seconds with 1 issue."; done > "$FAKE/run1.log"
ended 6 >> "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
check "gate: 6 failed, more than the default limit of 5: not run again" 1 1
grep -q '^retry-failed-tests: not run again: 6 tests failed (more than 5)' "$FAKE/out" \
    || { echo "✘ gate: more than the limit, without its message"; failures=$((failures + 1)); }

finish
