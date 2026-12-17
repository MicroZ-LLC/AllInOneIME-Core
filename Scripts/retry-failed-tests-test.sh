#!/bin/sh
# Offline test of retry-failed-tests.sh, with a fake `swift` that prints fixed results: a test that fails once then
# passes is run again alone and counts as passed; one that fails again, a build error, a crash, too many failures, a
# name `swift test list` doesn't know, a failure the results don't hold and an XCTest failure each keep the first run's
# failure. And the retry gate: a retried test counts as passed only when the second run's results hold its own
# <testcase> (classname and name), with no failure, error or skip, and nothing else (the "gate:" cases). `make lint` runs it.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/allinoneime-retry-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
cd "$work"    # where a command hidden in a test's id would leave its file

# The fake: `swift test list` prints $FAKE/list (and keeps its arguments in $FAKE/list.args); `swift test … --xunit-output P` is run N (counted in $FAKE/runs), which
# writes $FAKE/runN.xml to P-swift-testing.xml when there is one, prints $FAKE/runN.log, keeps its arguments in
# $FAKE/runN.args and exits with $FAKE/runN.rc.
cat > "$work/bin/swift" <<'FAKE'
#!/bin/sh
if [ "$1 $2" = "test list" ]; then printf '%s\n' "$@" > "$FAKE/list.args"; cat "$FAKE/list"; exit 0; fi
n=$(( $(cat "$FAKE/runs" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE/runs"
printf '%s\n' "$@" > "$FAKE/run$n.args"
xunit=""
prev=""
for arg in "$@"; do [ "$prev" = --xunit-output ] && xunit=$arg; prev=$arg; done
[ -f "$FAKE/run$n.xml" ] && [ -n "$xunit" ] && cp "$FAKE/run$n.xml" "${xunit%.xml}-swift-testing.xml"
[ -f "$FAKE/run$n.log" ] && cat "$FAKE/run$n.log"
exit "$(cat "$FAKE/run$n.rc" 2>/dev/null || echo 0)"
FAKE
chmod +x "$work/bin/swift"

failures=0
extra=""    # more arguments of the first run, for the cases that need them
# case NAME EXPECTED_STATUS EXPECTED_RUNS [VAR=VALUE …]: runs the script in $FAKE (set up before) and checks its status
# and how many times `swift test` ran.
check() {
    name=$1 expected=$2 runs=$3
    shift 3
    status=0
    env PATH="$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" "$@" \
        "$here/retry-failed-tests.sh" swift test --package-path /p $extra --filter Original --skip Skipped > "$FAKE/out" 2>&1 \
        || status=$?
    ran=$(cat "$FAKE/runs" 2>/dev/null || echo 0)
    if [ "$status" -ne "$expected" ] || [ "$ran" -ne "$runs" ]; then
        echo "✘ $name: status $status (expected $expected), swift test ran $ran times (expected $runs)"
        sed 's/^/    /' "$FAKE/out"
        failures=$((failures + 1))
    else
        echo "✔ $name"
    fi
}
setup() {
    FAKE="$work/$1"
    mkdir "$FAKE"
    printf '%s\n' 'Mod.Suite/a()' 'Mod.Suite/Inner/b(_:)' 'Mod.c()' 'Mod.Suite/passes()' > "$FAKE/list"
}
xml() {
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n  <testsuite name="TestResults">\n'
    for test in "$@"; do
        case $test in
            fail:*) set -- "${test#fail:}"; printf '    <testcase classname="%s" name="%s" time="1" >\n      <failure message="x" />\n    </testcase>\n' "${1%%|*}" "${1#*|}" ;;
            pass:*) set -- "${test#pass:}"; printf '    <testcase classname="%s" name="%s" time="1" />\n' "${1%%|*}" "${1#*|}" ;;
        esac
    done
    printf '  </testsuite>\n</testsuites>\n'
}
ended="✘ Test run with 4 tests in 2 suites failed after 1 seconds with 3 issues."

setup flaky
xml 'fail:Mod.Suite|a()' 'fail:Mod.Suite.Inner|b(_:)' 'fail:Mod|c()' 'pass:Mod.Suite|passes()' > "$FAKE/run1.xml"
printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "✘ Test b(_:) with 2 test cases failed after 1 seconds with 1 issue." "✘ Test c() failed after 1 seconds with 1 issue." "$ended" > "$FAKE/run1.log"
echo 1 > "$FAKE/run1.rc"
xml 'pass:Mod.Suite|a()' 'pass:Mod.Suite.Inner|b(_:)' 'pass:Mod|c()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
check "failed once, passed alone: passes, named as flaky" 0 2
grep -qx -- '--no-parallel' "$FAKE/run2.args" && grep -qx -- '--skip-build' "$FAKE/run2.args" \
    && grep -Fqx -- '^Mod\.Suite/a\(\)|^Mod\.Suite/Inner/b\(_:\)|^Mod\.c\(\)' "$FAKE/run2.args" \
    && ! grep -Fqx Original "$FAKE/run2.args" && grep -Fqx Skipped "$FAKE/run2.args" && grep -Fqx /p "$FAKE/run2.args" \
    || { echo "✘ the second run's arguments:"; sed 's/^/    /' "$FAKE/run2.args"; failures=$((failures + 1)); }
[ "$(cat "$FAKE/flaky")" = "$(printf 'Mod.Suite/a()\nMod.Suite/Inner/b(_:)\nMod.c()')" ] && grep -q '::warning' "$FAKE/out" \
    || { echo "✘ the flaky tests weren't named"; failures=$((failures + 1)); }

# A run that built in its own scratch folder: the list is asked there, and the second run builds nowhere else.
for extra in "--scratch-path /s" "--scratch-path=/s"; do
    case $extra in *=*) setup scratch-equals ;; *) setup scratch-apart ;; esac
    xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"; printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "$ended" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
    xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
    check "the first run's scratch folder ($extra): the list and the second run use it" 0 2
    [ "$(tr '\n' ' ' < "$FAKE/list.args")" = "test list --skip-build --package-path /p --scratch-path /s " ] \
        && { grep -Fqx -- '--scratch-path=/s' "$FAKE/run2.args" || grep -Fqx /s "$FAKE/run2.args"; } \
        || { echo "✘ the scratch folder wasn't passed on:"; sed 's/^/    /' "$FAKE/list.args" "$FAKE/run2.args"; failures=$((failures + 1)); }
done
extra=""

setup real
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"; printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "$ended" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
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
printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "✘ Test c() failed after 1 seconds with 1 issue." "$ended" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
check "more failures than the limit: not run again" 1 1 RETRY_LIMIT=1

setup unknown
xml 'fail:Mod.Other|z()' > "$FAKE/run1.xml"; printf '%s\n' "✘ Test z() failed after 1 seconds with 1 issue." "$ended" > "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
check "a name swift test list doesn't know: not run again" 1 1

setup xctest
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"
printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "$ended" "Executed 3 tests, with 1 failure" > "$FAKE/run1.log"
echo 1 > "$FAKE/run1.rc"
check "an XCTest failure: not run again" 1 1

setup unaccounted
xml 'fail:Mod.Suite|a()' > "$FAKE/run1.xml"
printf '%s\n' "✘ Test a() failed after 1 seconds with 1 issue." "✘ Test c() failed after 1 seconds with 1 issue." "$ended" > "$FAKE/run1.log"
echo 1 > "$FAKE/run1.rc"
check "a failure the results don't hold: not run again" 1 1

setup passes
echo 0 > "$FAKE/run1.rc"
check "passing: run once" 0 1

# The retry gate (plan row 12; a failed retest once counted as a pass, bc7b2ef7). A retried test passes only when the
# second run's results hold a <testcase> with its own classname and name and no <failure>, <error> or <skipped>; the
# second run's exit status and how many <testcase> lines it wrote are not enough. Anything else is a real failure: the
# first run's status, no "counted as passed", nobody named as flaky, and a "retry-failed-tests: … a real failure" line.
#
# retry_setup NAME ID…: the first run fails these tests ("classname|name") and only these; `swift test list` knows them.
retry_setup() {
    setup "$1"
    shift
    for test in "$@"; do
        suite=${test%%|*} fn=${test#*|} module=${suite%%.*}
        if [ "$module" = "$suite" ]; then printf '%s.%s\n' "$module" "$fn"; else printf '%s.%s/%s\n' "$module" "$(printf '%s' "${suite#*.}" | tr . /)" "$fn"; fi >> "$FAKE/list"
    done
    : > "$FAKE/run1.log"
    for test in "$@"; do printf '✘ Test %s failed after 1 seconds with 1 issue.\n' "${test#*|}" >> "$FAKE/run1.log"; done
    for test in "$@"; do shift; set -- "$@" "fail:$test"; done
    xml "$@" > "$FAKE/run1.xml"
    echo "$ended" >> "$FAKE/run1.log"
    echo 1 > "$FAKE/run1.rc"
}
# retry_verdict NAME passed|rejected: runs the script (after retry_setup and the second run's run2.xml/run2.rc) and
# checks its status, that it ran `swift test` twice, and what it said.
retry_verdict() {
    if [ "$2" = passed ]; then check "$1" 0 2; else check "$1" 1 2; fi
    if [ "$2" = passed ]; then
        grep -q '^retry-failed-tests: all .* passed alone; counted as passed' "$FAKE/out" && [ -s "$FAKE/flaky" ] \
            || { echo "✘ $1: not counted as passed, or nobody named as flaky"; failures=$((failures + 1)); }
    else
        if grep -q 'counted as passed' "$FAKE/out" || grep -q '::warning' "$FAKE/out" || [ -s "$FAKE/flaky" ]; then
            echo "✘ $1: counted as passed (or named as flaky) though the retry didn't show the test passing"
            failures=$((failures + 1))
        elif ! grep -q '^retry-failed-tests: .*a real failure' "$FAKE/out"; then
            echo "✘ $1: rejected without a \"retry-failed-tests: … a real failure\" line:"
            sed 's/^/    /' "$FAKE/out"
            failures=$((failures + 1))
        fi
    fi
}
# The failing first run's lines, in xml()'s format, written raw for the cases xml() can't express.
head='<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults">'
tail='  </testsuite>
</testsuites>'

retry_setup gate-pass 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the retry holds the test, passing: passes" passed

retry_setup gate-order 'Mod.Suite|a()'
printf '%s\n    <testcase name="a()" time="1" classname="Mod.Suite"></testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: name before classname, open and closed tag, passing: passes" passed

retry_setup gate-nothing 'Mod.Suite|a()'
xml > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the filter matched nothing (no <testcase>), exit 0: fails" rejected

retry_setup gate-skipped 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="0">\n      <skipped />\n    </testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the test was skipped in the retry: fails" rejected

retry_setup gate-skipped-message 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="0">\n      <skipped message="disabled" />\n    </testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the test was skipped with a message in the retry: fails" rejected

retry_setup gate-failure 'Mod.Suite|a()'
xml 'fail:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the retry's <testcase> has a <failure> (exit 0): fails" rejected

retry_setup gate-error 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1">\n      <error message="x" />\n    </testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the retry's <testcase> has an <error> (exit 0): fails" rejected

retry_setup gate-twice 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' 'fail:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the test twice in the retry, once failed: fails" rejected

retry_setup gate-other-suite 'Mod.Suite|a()'
xml 'pass:Mod.Suite.Inner|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the same function in another suite passed instead: fails" rejected

retry_setup gate-prefix-suite 'Mod.Suite|a()'
xml 'pass:Mod.SuiteTwo|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a suite whose name starts with the suite's passed instead: fails" rejected

retry_setup gate-arguments 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a(_:)' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a parameterised a(_:) passed instead of a(): fails" rejected

retry_setup gate-contained 'Mod.Suite|ab()'
xml 'pass:Mod.Suite|b()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a test whose name is contained in the id passed instead: fails" rejected

retry_setup gate-regex-near 'Mod.Suite|a.b()'
xml 'pass:Mod.Suite|aXb()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a name the id matches as a regex (a.b vs aXb) passed instead: fails" rejected

retry_setup gate-one-of-two 'Mod.Suite|a()' 'Mod|c()'
xml 'pass:Mod.Suite|a()' 'pass:Mod.Other|z()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: two retried, one passed and another test in place of the second: fails" rejected

retry_setup gate-more 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' 'pass:Mod.Suite|passes()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the filter matched more than asked: fails" rejected

retry_setup gate-empty 'Mod.Suite|a()'
: > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: an empty result file, exit 0: fails" rejected

retry_setup gate-truncated 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" >\n' "$head" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a result file cut off inside the test's <testcase>, exit 0: fails" rejected

retry_setup gate-truncated-after 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" />\n' "$head" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a result file cut off after the test (no </testsuites>), exit 0: fails" rejected

retry_setup gate-no-file 'Mod.Suite|a()'
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: no result file at all, exit 0: fails" rejected

retry_setup gate-crash-before 'Mod.Suite|a()'
echo 134 > "$FAKE/run2.rc"
retry_verdict "gate: the retry crashed before the test ran (no result file): fails" rejected

retry_setup gate-crash-after 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 134 > "$FAKE/run2.rc"
retry_verdict "gate: a passing result left behind, but the retry crashed (exit 134): fails" rejected

setup gate-limit
for fn in a b c d e f; do xml "fail:Mod.Suite|$fn()"; done | grep '<testcase\|<failure\|</testcase' > "$FAKE/cases"
{ echo "$head"; cat "$FAKE/cases"; echo "$tail"; } > "$FAKE/run1.xml"
for fn in a b c d e f; do echo "✘ Test $fn() failed after 1 seconds with 1 issue."; done > "$FAKE/run1.log"
echo "$ended" >> "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
check "gate: 6 failed, more than the default limit of 5: not run again" 1 1
grep -q '^retry-failed-tests: not run again: 6 tests failed (more than 5)' "$FAKE/out" \
    || { echo "✘ gate: more than the limit, without its message"; failures=$((failures + 1)); }

# An id with characters that mean something to a regex, to the shell and to XML (a raw identifier): the filter is
# escaped, nothing in it is run, and the result's &amp; is read back as "&".
special='`a.b*+?[x] $(touch PWNED) & ^|{y}`()'
retry_setup gate-special "Mod.Suite|$special"
sed 's/&/\&amp;/g' "$FAKE/run1.xml" > "$FAKE/run1.tmp" && mv "$FAKE/run1.tmp" "$FAKE/run1.xml"
xml "pass:Mod.Suite|$special" | sed 's/&/\&amp;/g' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: an id with regex, shell and XML characters, passing: passes" passed
[ ! -e "$work/PWNED" ] || { echo "✘ gate: the id was run as a command"; failures=$((failures + 1)); }
grep -Fqx -- '^Mod\.Suite/`a\.b\*\+\?\[x\] \$\(touch PWNED\) & \^\|\{y\}`\(\)' "$FAKE/run2.args" \
    || { echo "✘ gate: the special id's filter isn't escaped:"; sed 's/^/    /' "$FAKE/run2.args"; failures=$((failures + 1)); }

retry_setup gate-special-near "Mod.Suite|$special"
sed 's/&/\&amp;/g' "$FAKE/run1.xml" > "$FAKE/run1.tmp" && mv "$FAKE/run1.tmp" "$FAKE/run1.xml"
xml 'pass:Mod.Suite|`aXbb x] & y`()' | sed 's/&/\&amp;/g' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: an id with special characters, a near name passed instead: fails" rejected

[ "$failures" -eq 0 ] || { echo "retry-failed-tests-test: $failures failed"; exit 1; }
echo "retry-failed-tests-test: all passed"
