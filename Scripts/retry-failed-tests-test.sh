#!/bin/sh
# Offline test of retry-failed-tests.sh, with a fake `swift` that prints fixed results: a test that fails once then
# passes is run again alone and counts as passed; one that fails again, a build error, a crash, too many failures, a
# name `swift test list` doesn't know, a failure the results don't hold and an XCTest failure each keep the first run's
# failure. And the retry gate: a retried test counts as passed only when the second run's results hold its own
# <testcase> (classname and name), with no failure, error or skip, and nothing else (the "gate:" cases); the results
# are read as XML, so a comment, CDATA, a malformed file or a DOCTYPE proves nothing ("xml:"); a <testcase> element
# outside `testsuites > testsuite` refuses the report ("misplaced:"); a passing entry needs a finished time
# ("evidence:"); real reports of the toolchain are accepted or refused as they should be ("real:"); a failed write is
# never a pass ("write:"); and without a working python3 nothing is proven ("python:"). `make lint` runs it.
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
within=""   # "run_within SECONDS" for a case that must end in time (run_within is defined with those cases)
# case NAME EXPECTED_STATUS EXPECTED_RUNS [VAR=VALUE …]: runs the script in $FAKE (set up before) and checks its status
# and how many times `swift test` ran.
check() {
    name=$1 expected=$2 runs=$3
    shift 3
    status=0
    $within env PATH="$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" "$@" \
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
# retry_verdict NAME passed|rejected [STATUS [VAR=VALUE …]]: runs the script (after retry_setup and the second run's
# run2.xml/run2.rc, with these variables) and checks its status (when rejected: STATUS, the first run's, default 1),
# that it ran `swift test` twice, and what it said.
retry_verdict() {
    verdict_name=$1 verdict=$2 first=${3:-1}
    shift 2; [ $# -eq 0 ] || shift
    if [ "$verdict" = passed ]; then check "$verdict_name" 0 2 "$@"; else check "$verdict_name" "$first" 2 "$@"; fi
    set -- "$verdict_name" "$verdict"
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

# The retry's results are read as XML (review of 59891e1): what proves a test passed is a <testcase> element in a
# well-formed document, not text shaped like one. The rule pinned here, from how SwiftPM writes both Swift Testing's
# and XCTest's xUnit files (<testsuites> holding <testsuite name="TestResults"> holding one <testcase> per test, see
# xml() above): a test's evidence is a <testcase> child of a <testsuite> child of the root <testsuites> (any number of
# <testsuite>); a <testcase> anywhere else, in a comment, in CDATA or as text is no evidence; a testcase passes when it
# has no <failure>, <error> or <skipped> child (other children such as <system-out> are ignored, their text too); a
# document that isn't well-formed, or that declares a DOCTYPE or an entity, proves nothing. Each rejected case's
# twin (marked "passes") shows the reader isn't merely stricter than asked.
pass_a='    <testcase classname="Mod.Suite" name="a()" time="1" />'

retry_setup xml-comment-only 'Mod.Suite|a()'
printf '%s\n    <!-- %s -->\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test's only <testcase> is in a comment: fails" rejected

retry_setup xml-comment-twin 'Mod.Suite|a()'
printf '%s\n%s\n    <!-- <testcase classname="Mod.Suite" name="a()" time="1"><failure message="x" /></testcase> -->\n%s\n' \
    "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a passing <testcase> and a failing one commented out: passes (a comment is ignored)" passed

retry_setup xml-cdata-only 'Mod.Suite|a()'
printf '%s\n    <system-out><![CDATA[%s]]></system-out>\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test's only <testcase> is CDATA text in the suite's <system-out>: fails" rejected

retry_setup xml-system-out-other 'Mod.Suite|a()' 'Mod|c()'
printf '%s\n    <testcase classname="Mod" name="c()" time="1">\n      <system-out><![CDATA[%s]]></system-out>\n    </testcase>\n%s\n' \
    "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a() only as CDATA text in c()'s <system-out>: fails" rejected

retry_setup xml-system-out-twin 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1">\n      <system-out><![CDATA[printed: <failure message="x" /> <testcase name="z()">]]></system-out>\n    </testcase>\n%s\n' \
    "$head" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a passing <testcase> whose <system-out> prints tag-shaped text: passes (text isn't an element)" passed

retry_setup xml-no-testsuite-end 'Mod.Suite|a()'
printf '%s\n%s\n</testsuites>\n' "$head" "$pass_a" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: no </testsuite>, but </testsuites> at the end: fails (malformed)" rejected

retry_setup xml-mismatched 'Mod.Suite|a()'
printf '%s\n%s\n  </testsuit>\n</testsuites>\n' "$head" "$pass_a" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a mismatched end tag (</testsuit>): fails (malformed)" rejected

retry_setup xml-unclosed 'Mod.Suite|a()'
printf '%s\n    <properties>\n%s\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: an element never closed (<properties>): fails (malformed)" rejected

retry_setup xml-two-roots 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites></testsuites>\n<testsuites>\n  <testsuite name="TestResults">\n%s\n%s\n' \
    "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: two root elements: fails (malformed)" rejected

retry_setup xml-garbage-after 'Mod.Suite|a()'
printf '%s\n%s\n%s\ngarbage</testsuites>\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: garbage after the root, the file still ending with </testsuites>: fails (malformed)" rejected

retry_setup xml-garbage-line 'Mod.Suite|a()'
printf '%s\n%s\n%s\ngarbage\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a garbage line after the root: fails (malformed)" rejected

retry_setup xml-raw-amp 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" note="R&D" />\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: an unescaped & in an attribute: fails (malformed)" rejected

retry_setup xml-escaped-amp 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" note="R&amp;D &lt;x&gt;" />\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: an escaped &amp; and &lt; in another attribute: passes" passed

retry_setup xml-raw-lt 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" note="a<b" />\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: an unescaped < in an attribute: fails (malformed)" rejected

retry_setup xml-wrong-encoding 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-16"?>\n<testsuites>\n  <testsuite name="TestResults">\n%s\n%s\n' "$pass_a" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: declared UTF-16, written as 8-bit text: fails (malformed)" rejected

retry_setup xml-bad-utf8 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n  <testsuite name="Test\377Results">\n%s\n%s\n' "$pass_a" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a byte that isn't UTF-8 (0xFF) in a UTF-8 file: fails (malformed)" rejected
retry_setup xml-bad-utf8-c 'Mod.Suite|a()'
cp "$work/xml-bad-utf8/run2.xml" "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a byte that isn't UTF-8 (0xFF) in a UTF-8 file, in the C locale: fails (malformed)" rejected 1 LC_ALL=C

retry_setup xml-utf8-twin 'Mod.Suite|测试()'
xml 'pass:Mod.Suite|测试()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a test named in UTF-8 (测试()), passing: passes" passed

retry_setup xml-under-root 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n%s\n</testsuites>\n' "$pass_a" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the <testcase> right under <testsuites> (no <testsuite>): fails" rejected

retry_setup xml-in-properties 'Mod.Suite|a()'
printf '%s\n    <properties>\n  %s\n    </properties>\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the <testcase> inside the suite's <properties>: fails" rejected

retry_setup xml-root-testsuite 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuite name="TestResults">\n%s\n</testsuite>\n' "$pass_a" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a <testsuite> root without <testsuites>: fails" rejected

retry_setup xml-second-suite 'Mod.Suite|a()'
printf '%s\n%s\n  <testsuite name="More">\n%s\n%s\n' "$head" "  </testsuite>" "$pass_a" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the <testcase> in a second <testsuite>: passes" passed

# Two passing entries for the same asked test are refused on their own (the duplicate check, without a <failure> to
# hide behind; review 2 of #9).
retry_setup xml-twice-passing 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test twice in the retry, both passing: fails" rejected

# A real <testcase> element anywhere but `testsuites > testsuite` makes the report not accepted, even beside a valid
# passing entry for the same test (review 2 of #9: a failing duplicate there was ignored). Real reports never have one
# elsewhere: Swift Testing's JUnit recorder (swift-testing 6.4.4, Event.JUnitXMLRecorder.swift) and SwiftPM's XCTest
# xUnit writer both write one flat <testsuite name="TestResults">, no nested <testsuite>, no <properties>, one
# <testcase> per test function (a parameterised test's cases are one entry, "param(n:)"). Each twin holds the same
# shape with the misplaced <testcase> commented out: the place isn't refused, the element is.
fail_a='<testcase classname="Mod.Suite" name="a()" time="1"><failure message="x" /></testcase>'
misplaced() {    # misplaced NAME DESCRIPTION FORMAT: FORMAT's %s is the failing a(), then (twin) that in a comment
    retry_setup "misplaced-$1" 'Mod.Suite|a()'
    printf "$3" "$fail_a" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
    retry_verdict "misplaced: a failing a() $2, next to a passing one: fails" rejected
    retry_setup "misplaced-$1-twin" 'Mod.Suite|a()'
    printf "$3" "<!-- $fail_a -->" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
    retry_verdict "misplaced: the same with that a() in a comment: passes" passed
}
misplaced properties "inside the suite's <properties>" \
    "$head\n    <properties>\n      <property name=\"x\" value=\"1\" />\n      %s\n    </properties>\n$pass_a\n$tail\n"
misplaced under-root "directly under <testsuites>" "$head\n$pass_a\n  </testsuite>\n  %s\n</testsuites>\n"
misplaced in-testcase "nested in the passing <testcase>" \
    "$head\n    <testcase classname=\"Mod.Suite\" name=\"a()\" time=\"1\">\n      %s\n    </testcase>\n$tail\n"
misplaced nested-suite "in a <testsuite> nested in the <testsuite>" \
    "$head\n    <testsuite name=\"Inner\">\n      %s\n    </testsuite>\n$pass_a\n$tail\n"
misplaced in-system-out "as an element in the suite's <system-out>" "$head\n$pass_a\n    <system-out>%s</system-out>\n$tail\n"
# Nested in another asked test's passing <testcase> (b() is asked too, so only the misplaced a() decides).
retry_setup misplaced-in-asked-testcase 'Mod.Suite|a()' 'Mod.Suite|b()'
printf "$head\n$pass_a\n    <testcase classname=\"Mod.Suite\" name=\"b()\" time=\"1\">%s</testcase>\n$tail\n" "$fail_a" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "misplaced: a failing a() nested in asked b()'s passing <testcase>: fails" rejected
retry_setup misplaced-in-asked-testcase-twin 'Mod.Suite|a()' 'Mod.Suite|b()'
printf "$head\n$pass_a\n    <testcase classname=\"Mod.Suite\" name=\"b()\" time=\"1\"><!-- %s --></testcase>\n$tail\n" "$fail_a" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "misplaced: the same with that a() in a comment: passes" passed

# A passing entry needs completion evidence: a `time` attribute (review 2 of #9). Swift Testing's JUnit recorder writes
# `time="<seconds>" ` only for a test that reached its end event (`testData.endInstant`); a skipped test, or one that
# never completed, has none. A test that ended always has it, so a real passing run always shows it. Its value is
# Swift's Double description of the duration: "0.000207583", "1.273130416", and for a test under 0.1 ms an exponent,
# "9.4125e-05" (seen in real reports here); a zero duration prints "0.0". So the evidence is a `time` that is a finite
# number, zero or more, plain or with an exponent; anything else is no evidence.
retry_setup evidence-none 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" />\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "evidence: the test's <testcase> has no time (never finished): fails" rejected

retry_setup evidence-none-open 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" >\n    </testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "evidence: no time, open and closed tag: fails" rejected

retry_setup evidence-none-other 'Mod.Suite|a()' 'Mod|c()'
printf '%s\n%s\n    <testcase classname="Mod" name="c()" />\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "evidence: a() finished, c() has no time: fails" rejected

retry_setup evidence-both 'Mod.Suite|a()' 'Mod|c()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="0.000207583" />\n    <testcase classname="Mod" name="c()" time="1.273130416" />\n%s\n' \
    "$head" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "evidence: both finished, the real form (time=\"0.000207583\" />): passes" passed

for time in 0.0 9.4125e-05 1e-09 1; do
    retry_setup "evidence-ok-$time" 'Mod.Suite|a()'
    printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="%s" />\n%s\n' "$head" "$time" "$tail" > "$FAKE/run2.xml"
    echo 0 > "$FAKE/run2.rc"
    retry_verdict "evidence: time=\"$time\": passes" passed
done
n=0
for time in '' ' ' abc -1.0 -1e-05 NaN nan inf Infinity -inf 1_0 '1.0s' '0x1p-3'; do
    n=$((n + 1))
    retry_setup "evidence-bad-$n" 'Mod.Suite|a()'
    printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="%s" />\n%s\n' "$head" "$time" "$tail" > "$FAKE/run2.xml"
    echo 0 > "$FAKE/run2.rc"
    retry_verdict "evidence: time=\"$time\" (not a finite number, zero or more): fails" rejected
done

# Real reports of this toolchain (Apple Swift 6.4.4, `swift test --xunit-output r.xml`, Swift Testing's file
# r-swift-testing.xml; the only one this script reads), trimmed only of tests the case doesn't ask for.
retry_setup real-pass 'ProbeTests|freeFunction()' 'ProbeTests.Outer|passes()' 'ProbeTests.Outer.Inner|nested()'
cat > "$FAKE/run2.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="3" failures="0" skipped="0" time="0.000711666">
    <testcase classname="ProbeTests" name="freeFunction()" time="0.0002245" />
    <testcase classname="ProbeTests.Outer" name="passes()" time="9.4125e-05" />
    <testcase classname="ProbeTests.Outer.Inner" name="nested()" time="8.4959e-05" />
  </testsuite>
</testsuites>
EOF
echo 0 > "$FAKE/run2.rc"
retry_verdict "real: a Swift Testing report of three passing tests (two times with an exponent): passes" passed

retry_setup real-param 'ProbeTests.Outer|paramPass(n:)' 'ProbeTests.Outer|known()'
cat > "$FAKE/run2.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="2" failures="0" skipped="0" time="0.001273892">
    <testcase classname="ProbeTests.Outer" name="paramPass(n:)" time="0.000412834" />
    <testcase classname="ProbeTests.Outer" name="known()" time="0.0006765" />
  </testsuite>
</testsuites>
EOF
echo 0 > "$FAKE/run2.rc"
retry_verdict "real: a parameterised test (2 cases, one entry) and one with a known issue, passing: passes" passed

retry_setup real-skipped 'ProbeTests.Outer|disabledWithComment()'
cat > "$FAKE/run2.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="1" failures="0" skipped="1" time="0.000301">
    <testcase classname="ProbeTests.Outer" name="disabledWithComment()" >
      <skipped>off</skipped>
    </testcase>
  </testsuite>
</testsuites>
EOF
echo 0 > "$FAKE/run2.rc"
retry_verdict "real: a disabled test (no time, <skipped>), exit 0: fails" rejected

retry_setup real-crash 'ProbeTests|crashes()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "real: the report a fatalError leaves (only its first two lines), exit 0: fails" rejected

# A DOCTYPE (never written by SwiftPM) is rejected before anything in it is expanded: an entity must never turn into
# the test's name or its <testcase>, and entities nested to a billion characters must end fast (the macOS
# /usr/bin/python3 links expat 2.2.8, older than expat's own guard against this, 2.4.0).
retry_setup xml-entity-name 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE testsuites [ <!ENTITY fn "a()"> ]>\n<testsuites>\n  <testsuite name="TestResults">\n    <testcase classname="Mod.Suite" name="&fn;" time="1" />\n%s\n' \
    "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test's name from a DOCTYPE entity: fails" rejected

retry_setup xml-entity-element 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE testsuites [ <!ENTITY tc '"'"'%s'"'"'> ]>\n<testsuites>\n  <testsuite name="TestResults">\n    &tc;\n%s\n' \
    "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test's <testcase> from a DOCTYPE entity: fails" rejected

# run_within SECONDS COMMAND…: runs the command in its own process group, killed whole (exit 124) after SECONDS.
run_within() {
    perl -e '$s = shift; $p = fork; if (!$p) { setpgrp(0, 0); exec @ARGV; exit 127 }
        $SIG{ALRM} = sub { kill "KILL", -$p; exit 124 }; alarm $s; waitpid($p, 0);
        exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' "$@"
}
retry_setup xml-laughs 'Mod.Suite|a()'
{
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE testsuites [\n  <!ENTITY l0 "lol">\n'
    for i in 1 2 3 4 5 6 7 8 9; do
        printf '  <!ENTITY l%s "' "$i"; for j in 1 2 3 4 5 6 7 8 9 10; do printf '&l%s;' $((i - 1)); done; printf '">\n'
    done
    printf ']>\n<testsuites>\n  <testsuite name="&l9;">\n%s\n%s\n' "$pass_a" "$tail"
} > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
within="run_within 20"
retry_verdict "xml: entities nested to a billion characters (\"billion laughs\"): fails within 20 seconds" rejected
within=""

# A failed write is never a pass: the verdict comes from the retry's exit status, its results file and the reader's
# own exit status, not from whether a diagnostics file holds text. Provoked from outside through a `mktemp` earlier on
# PATH that makes the script's work folder's diagnostics file `unproven` (its name at 59891e1) lose every write (a link
# to /dev/null: a full disk after the file was made) or refuse it (read-only). The first run exits 3 here, so "the
# first run's status" can't be mistaken for an accidental 1.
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

# python3 reads the results (decided-behaviour cases: today's script needs no python3, so these fail before the
# fix). Without python3 on PATH, or when it fails, nothing is proven: the retry isn't accepted, and the message says
# python3 is needed. The PATH below has every command of the system folders but python3 (macOS has /usr/bin/python3).
mkdir "$work/nopy"
for dir in /usr/bin /bin /usr/sbin /sbin; do
    for tool in "$dir"/*; do
        name=${tool##*/}
        case $name in python*) continue ;; esac
        if [ -x "$tool" ] && [ ! -e "$work/nopy/$name" ]; then ln -s "$tool" "$work/nopy/$name"; fi
    done
done
retry_setup python-missing 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "python: no python3 on PATH, a perfect retry: not accepted" rejected 1 PATH="$work/bin:$work/nopy"
grep -q 'python3' "$FAKE/out" \
    || { echo "✘ python: no python3, and the message doesn't say python3 is needed:"; sed 's/^/    /' "$FAKE/out"; failures=$((failures + 1)); }

mkdir "$work/crashpy"
printf '#!/bin/sh\nkill -SEGV $$\n' > "$work/crashpy/python3"; chmod +x "$work/crashpy/python3"
retry_setup python-crash 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "python: python3 crashes (no output), a perfect retry: not accepted" rejected 1 PATH="$work/crashpy:$work/bin:$PATH"

[ "$failures" -eq 0 ] || { echo "retry-failed-tests-test: $failures failed"; exit 1; }
echo "retry-failed-tests-test: all passed"
