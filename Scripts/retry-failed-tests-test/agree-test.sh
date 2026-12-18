#!/bin/sh
# The first run's evidence agrees with itself before a retry may clear its failure (review of #23, the blocking finding
# at retry-failed-tests.sh:191). Two records say which tests failed: the run's log ("✘ Test a() failed after …": the
# test's function name, "b(_:) with 2 test cases" for a parameterised one) and its XML report. Only their counts were
# compared, so a log saying a() failed and a report saying c() failed ran c() again alone, and c() passing turned a()'s
# real failure into a pass ("agree:"). And the first report's suite totals weren't read: a <testsuite> whose tests total
# isn't the number of its own <testcase> children contradicts itself (a test it counts is not in it), as it does in
# the retry's report (evidence-test.sh, "totals:"), so it says nothing ("first totals:"). Either way the run's failure
# stands: the first run's status, nothing counted as passed or named as flaky, and a "retry-failed-tests:" line saying
# why; whether the tests are run again before that is the script's choice. Every test run alone passes here
# (harness.sh's $FAKE/alone), so only the first run's evidence can keep the failure. The controls, the same evidence
# agreeing, are run again and pass.
set -eu
. "$(dirname "$0")/harness.sh"

# first_run NAME REPORT LOG…: a first run that fails (status 1) with REPORT (the lines between $head and $tail; a whole
# file when it starts with "<?xml"), its log printing each LOG line, then the end of the run. `swift test list` knows
# every test named here, and each passes alone.
first_run() {
    setup "agree-$1"
    case $2 in
        '<?xml'*) printf '%s\n' "$2" ;;
        *) printf '%s\n%s\n%s\n' "$head" "$2" "$tail" ;;
    esac > "$FAKE/run1.xml"
    shift 2
    { printf '%s\n' "$@"; echo "$ended"; } > "$FAKE/run1.log"
    echo 1 > "$FAKE/run1.rc"
    echo 'Mod.Suite/Inner/a()' >> "$FAKE/list"
    printf '%s\n' 'Mod.Suite|a()|pass' 'Mod.Suite.Inner|a()|pass' 'Mod.Suite.Inner|b(_:)|pass' 'Mod|c()|pass' \
        'Mod.Suite|passes()|pass' > "$FAKE/alone"
}
run_script() {
    status=0
    env PATH="$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" \
        "$here/retry-failed-tests.sh" swift test --package-path /p --filter Original > "$FAKE/out" 2>&1 || status=$?
    runs=$(cat "$FAKE/runs" 2>/dev/null || echo 0)
}
# kept DESCRIPTION: the script keeps the first run's failure.
kept() {
    run_script
    if [ "$status" -eq 1 ] && ! grep -q 'counted as passed' "$FAKE/out" && ! grep -q '::warning' "$FAKE/out" \
        && [ ! -s "$FAKE/flaky" ] && grep -q '^retry-failed-tests: ' "$FAKE/out"; then
        echo "✔ $1"
    else
        echo "✘ $1: status $status (expected the first run's 1), swift test ran $runs times; counted as passed, someone named as flaky, or no \"retry-failed-tests:\" line says why:"
        sed 's/^/    /' "$FAKE/out"
        failures=$((failures + 1))
    fi
}
# cleared DESCRIPTION ID…: the script runs exactly the tests ID… again (as `swift test list` names them, in any order)
# and counts them as passed (status 0, each named as flaky).
cleared() {
    description=$1
    shift
    run_script
    ran=$(LC_ALL=C sort "$FAKE/run2.ran" 2>/dev/null | paste -sd ' ' -)
    flaky=$(LC_ALL=C sort "$FAKE/flaky" 2>/dev/null | paste -sd ' ' -)
    want=$(printf '%s\n' "$@" | LC_ALL=C sort | paste -sd ' ' -)
    if [ "$status" -eq 0 ] && [ "$runs" -eq 2 ] && [ "$ran" = "$want" ] && [ "$flaky" = "$want" ]; then
        echo "✔ $description"
    else
        echo "✘ $description: status $status (expected 0), swift test ran $runs times (expected 2), the second run ran ${ran:-nothing} and named ${flaky:-nobody} as flaky (expected $want)"
        sed 's/^/    /' "$FAKE/out"
        failures=$((failures + 1))
    fi
}
failing() {    # failing CLASSNAME NAME: a failing <testcase>, as the toolchain writes it
    printf '    <testcase classname="%s" name="%s" time="1" >\n      <failure message="x" />\n    </testcase>' "$1" "$2"
}
line() { echo "✘ Test $1 failed after 1 seconds with 1 issue."; }
fail_a=$(failing Mod.Suite 'a()')
fail_c=$(failing Mod 'c()')
fail_b=$(failing Mod.Suite.Inner 'b(_:)')
passes='    <testcase classname="Mod.Suite" name="passes()" time="1" />'

# MARK: - The log and the report name different tests

first_run other "$pass_a
$fail_c" "$(line 'a()')"
kept "agree: the log says a() failed, the report says c() did (a() passing in it): c() passing alone doesn't clear it"

first_run one-of-two "$fail_a
$fail_b" "$(line 'a()')" "$(line 'c()')"
kept "agree: the log says a() and c() failed, the report a() and b(_:): not cleared"

first_run named-twice "$fail_a
$fail_c" "$(line 'a()')" "$(line 'a()')"
kept "agree: the log says a() failed twice, the report a() and c() (one a() in it): not cleared"

# Controls: the same tests, said otherwise.
first_run order "$fail_a
$fail_c" "$(line 'c()')" "$(line 'a()')"
cleared "agree: the log says c() then a() failed, the report a() then c(): both run again, passed (control)" \
    'Mod.Suite/a()' 'Mod.c()'
first_run same-name "$fail_a
$(failing Mod.Suite.Inner 'a()')" "$(line 'a()')" "$(line 'a()')"
cleared "agree: two tests named a() in two suites, the log saying a() failed twice: both run again, passed (control)" \
    'Mod.Suite/a()' 'Mod.Suite/Inner/a()'
first_run parameterised "$fail_b" "✘ Test b(_:) with 2 test cases failed after 1 seconds with 1 issue."
cleared "agree: a parameterised b(_:) (\"b(_:) with 2 test cases\" in the log): run again, passed (control)" \
    'Mod.Suite/Inner/b(_:)'

# MARK: - The first report's tests total isn't the number of its tests

# report SUITE-ATTRIBUTES [SECOND-SUITE]: a whole first report, passes() passing and a() failing in a suite with these
# attributes, then SECOND-SUITE.
report() {
    printf '%s\n  <testsuite name="TestResults" %s>\n%s\n%s\n  </testsuite>\n%s</testsuites>\n' \
        '<?xml version="1.0" encoding="UTF-8"?>
<testsuites>' "$1" "$passes" "$fail_a" "${2:-}"
}
first_run totals-more "$(report 'errors="0" tests="3" failures="1" skipped="0" time="2"')" "$(line 'a()')"
kept "first totals: the suite says tests=\"3\" and holds 2 <testcase> (a() failing): not cleared"

first_run totals-fewer "$(report 'errors="0" tests="1" failures="1" skipped="0" time="2"')" "$(line 'a()')"
kept "first totals: the suite says tests=\"1\" and holds 2 <testcase> (a() failing): not cleared"

first_run totals-per-suite "$(report 'errors="0" tests="1" failures="1" skipped="0" time="2"' \
    '  <testsuite name="More" errors="0" tests="1" failures="0" skipped="0" time="0.0" />
')" "$(line 'a()')"
kept "first totals: the suite holding 2 says tests=\"1\", an empty second one tests=\"1\" (the sum is right): not cleared"

first_run totals-not-count "$(report 'errors="0" tests=" 2" failures="1" skipped="0" time="2"')" "$(line 'a()')"
kept "first totals: the suite says tests=\" 2\" (not a count): not cleared"

# Controls.
first_run totals-right "$(report 'errors="0" tests="2" failures="1" skipped="0" time="2"')" "$(line 'a()')"
cleared "first totals: the suite says tests=\"2\" and holds 2, a() failing: a() run again, passed (control)" 'Mod.Suite/a()'
first_run totals-left-out "$(report 'errors="0" failures="1" skipped="0" time="2"')" "$(line 'a()')"
cleared "first totals: no tests total, a() failing: a() run again, passed (control)" 'Mod.Suite/a()'

finish
