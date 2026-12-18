#!/bin/sh
# The first run's evidence agrees with itself before a retry may clear its failure (review of #23, the blocking finding
# at retry-failed-tests.sh:191). Two records say which tests failed: the run's log ("✘ Test a() failed after …": the
# test's function name, "b(_:) with 2 test cases" for a parameterised one) and its XML report. Only their counts were
# compared, so a log saying a() failed and a report saying c() failed ran c() again alone, and c() passing turned a()'s
# real failure into a pass ("agree:"). And the first report's suite totals weren't read: a <testsuite> whose tests total
# isn't the number of its own <testcase> children contradicts itself (a test it counts is not in it), as it does in
# the retry's report (evidence-test.sh, "totals:"), so it says nothing ("first totals:"; with no test skipped: a
# skipped one is counted in the skipped total instead, skipped-test.sh). Either way the run's failure
# stands: the first run's status, nothing counted as passed or named as flaky, and a "retry-failed-tests:" line saying
# why; whether the tests are run again before that is the script's choice. Every test run alone passes here
# (harness.sh's $FAKE/alone), so only the first run's evidence can keep the failure. The controls, the same evidence
# agreeing, are run again and pass. The cases' helpers (first_run, kept, cleared) are harness.sh's.
set -eu
. "$(dirname "$0")/harness.sh"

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
