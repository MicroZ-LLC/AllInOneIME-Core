#!/bin/sh
# Tests of two bundles that fail in one `swift test` are run again as those of one are. SwiftPM runs each test target
# (test bundle) on its own: each run ends with its own line, and the results of all are put in ONE report, one
# <testsuite> a bundle. Measured with two test targets (Swift 6.4, macOS; lines and <testsuite> elements in the order in
# which the bundles ran):
#   ✘ Test run with 2 tests in 1 suite failed after 0.001 seconds with 2 issues.
#   ✘ Test run with 2 tests in 1 suite failed after 0.001 seconds with 1 issue.
#   <testsuites><testsuite name="TestResults" errors="0" tests="2" failures="2" …>…</testsuite><testsuite
#   name="TestResults" errors="0" tests="2" failures="1" …>…</testsuite></testsuites>
# The script once gave up on two such lines, so one time-out under load in each bundle made a whole CI run red. The rule
# ("two bundles:"):
#   - every "✘ Test run with" line of the first run counts its issues, or nothing is run again;
#   - the sum over these lines of the issues less warnings less known issues is the number of <failure> and <error>
#     children of the report, all its suites', or nothing is run again and the message names every line;
#   - with one such line the decisions and messages are what they were;
#   - at most 5 failed tests, for the whole run, not for each bundle;
#   - the retry, over two bundles too, is judged as ever: each asked test exactly once, passed and finished, no other
#     test, no suite that says otherwise. A bundle nobody asked for may leave an empty <testsuite tests="0">.
# issues-test.sh has the same count for one run.
set -eu
. "$(dirname "$0")/harness.sh"

# bundle TEST…: one bundle's <testsuite>, its totals as Swift Testing writes them. TEST: "pass:CLASSNAME|NAME",
# "fail:CLASSNAME|NAME" (one <failure>) or "fail2:CLASSNAME|NAME" (two). No TEST: a bundle that ran none.
bundle() {
    bundle_issues=0
    for test in "$@"; do
        case $test in fail:*) bundle_issues=$((bundle_issues + 1)) ;; fail2:*) bundle_issues=$((bundle_issues + 2)) ;; esac
    done
    printf '  <testsuite name="TestResults" errors="0" tests="%s" failures="%s" skipped="0" time="0.000719884">\n' "$#" "$bundle_issues"
    for test in "$@"; do
        bundle_kind=${test%%:*} test=${test#*:}
        printf '    <testcase classname="%s" name="%s" time="0.000538395"' "${test%%|*}" "${test#*|}"
        case $bundle_kind in
            pass) printf ' />\n' ;;
            fail) printf ' >\n      <failure message="x" />\n    </testcase>\n' ;;
            fail2) printf ' >\n      <failure message="x" />\n      <failure message="y" />\n    </testcase>\n' ;;
        esac
    done
    printf '  </testsuite>\n'
}
# report SUITE…: a whole report of these <testsuite> elements.
report() {
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n'
    printf '%s\n' "$@"
    printf '</testsuites>\n'
}
# run_says ISSUES: the line that ends one bundle's failing run, its issues as given ("1 issue", "3 issues (including 1
# warning)").
run_says() { echo "✘ Test run with 2 tests in 1 suite failed after 0.001 seconds with $1."; }
# ends NAME REPORT RUN-LINES LOG…: harness.sh's first_run with REPORT, its log printing each LOG line, then RUN-LINES
# in place of first_run's one. The tests of the second and third bundles (Other, Third) are known, and pass alone.
ends() {
    run_lines=$3
    first_run "two-bundles-$1" "$2"
    shift 3
    { printf '%s\n' "$@"; printf '%s\n' "$run_lines"; } > "$FAKE/run1.log"
    known 'Other.Suite|a()' 'Other.Suite|d()' 'Other.Suite|e()' 'Other|f()' 'Other.Suite|passes()' 'Third|g()'
    failed_before=$failures
}
# because TEXT…: the script's own lines (not the run's output, which is shown too) hold each TEXT. Says nothing more
# of a case that has already failed.
because() {
    [ "$failures" -eq "$failed_before" ] || return 0
    for text in "$@"; do
        grep '^retry-failed-tests: ' "$FAKE/out" | grep -Fq -- "$text" && continue
        echo "✘ $tag   ^ no \"retry-failed-tests:\" line of that case says: $text"
        sed 's/^/    /' "$FAKE/out"
        failures=$((failures + 1))
        return 0
    done
}
# not_run_again DESCRIPTION [TEXT…]: the first run's failure stands, `swift test` ran once, and the script says TEXT….
not_run_again() {
    not_run_name=$1
    shift
    kept "$not_run_name"
    if [ "$failures" -eq "$failed_before" ] && [ "$runs" -ne 1 ]; then
        echo "✘ $tag   ^ swift test ran $runs times (expected 1)"
        failures=$((failures + 1))
    fi
    because "$@"
}

one=$(run_says '1 issue')
two=$(run_says '2 issues')
three=$(run_says '3 issues')
# The same counts after another time, so that a message naming one line of two is told from one naming both.
one_later='✘ Test run with 2 tests in 1 suite failed after 0.002 seconds with 1 issue.'
two_later='✘ Test run with 2 tests in 1 suite failed after 0.002 seconds with 2 issues.'
no_count='✘ Test run with 2 tests in 1 suite failed after 0.002 seconds.'
mod_a=$(bundle 'fail:Mod.Suite|a()' 'pass:Mod.Suite|passes()')
mod_passes=$(bundle 'pass:Mod.Suite|passes()')
other_d=$(bundle 'pass:Other.Suite|passes()' 'fail:Other.Suite|d()')
a_and_d=$(report "$mod_a" "$other_d")
a_only=$(report "$mod_a" "$(bundle 'pass:Other.Suite|passes()')")

# MARK: - Two failed runs whose sum is the report's: run again

ends sum "$a_and_d" "$one
$one" "$(line 'a()')" "$(line 'd()')"
cleared "two bundles: 1 issue and 1 issue (the same line twice), a <failure> in each suite: a() and d() run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()'

ends measured "$(report "$(bundle 'fail:Mod.Suite|a()' 'fail:Mod|c()')" "$other_d")" "$two
$one" "$(line 'a()')" "$(line 'c()')" "$(line 'd()')"
cleared "two bundles: the measured lines, 2 issues then 1, failures=\"2\" then \"1\": the three run again, passed" \
    'Mod.Suite/a()' 'Mod.c()' 'Other.Suite/d()'

ends two-in-one "$(report "$mod_a" "$(bundle 'fail2:Other.Suite|d()')")" "$one
$two" "$(line 'a()')" '✘ Test d() failed after 1 seconds with 2 issues.'
cleared "two bundles: 1 issue then 2, d() holding two <failure>: a() and d() run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()'

# Each bundle's lines come before the next bundle's, so its run's line isn't at the log's end.
ends interleaved "$a_and_d" "$(line 'a()')
$one
◇ Test run started.
$(line 'd()')
$one
Note: Some test targets reported failures:
  - Mod (Swift Testing)
  - Other (Swift Testing)" '◇ Test run started.'
cleared "two bundles: the first one's line before the second one's tests, SwiftPM's note at the end: both run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()'

ends same-test "$(report "$mod_a" "$(bundle 'fail:Other.Suite|a()')")" "$one
$one" "$(line 'a()')" "$(line 'a()')"
cleared "two bundles: a test of the same name failing in each: both run again, passed" 'Mod.Suite/a()' 'Other.Suite/a()'

ends three-runs "$(report "$mod_a" "$other_d" "$(bundle 'fail2:Third|g()')")" "$one
$one
$two" "$(line 'a()')" "$(line 'd()')" '✘ Test g() failed after 1 seconds with 2 issues.'
cleared "two bundles: three failed runs, 1, 1 and 2 issues, four <failure>: the three tests run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()' 'Third.g()'

# A bundle that passed ends with "✔ …", or "━ …" with known issues: no line of a failed run, so nothing of it is added.
ends passed-between "$(report "$mod_a" "$mod_passes" "$other_d")" "$one
━ Test run with 1 test in 1 suite passed after 0.001 seconds with 2 known issues.
✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.
$one" "$(line 'a()')" "$(line 'd()')"
cleared "two bundles: two failed runs, and two that passed between them (one with 2 known issues): a() and d() run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()'

# "\r" ends a line for both readers (issues-test.sh's carriage-return): the second run's line behind one is added too.
cr=$(printf '\r')
ends carriage-return "$a_and_d" "$one
progress${cr}$one" "$(line 'a()')" "$(line 'd()')"
cleared "two bundles: the second run's line after a carriage return: read and added, a() and d() run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()'

# MARK: - Warnings and known issues are taken off each line

ends kinds "$(report "$mod_a" "$(bundle 'fail:Other.Suite|d()' 'fail:Other.Suite|e()')")" \
    "$(run_says '3 issues (including 1 warning and 1 known issue)')
$(run_says '6 issues (including 2 warnings and 2 known issues)')" "$(line 'a()')" "$(line 'd()')" "$(line 'e()')"
cleared "two bundles: 3 issues (1 warning, 1 known) and 6 (2 warnings, 2 known), three <failure>: the three run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()' 'Other.Suite/e()'

ends one-kind-each "$a_and_d" "$(run_says '2 issues (including 1 warning)')
$(run_says '3 issues (including 2 known issues)')" "$(line 'a()')" "$(line 'd()')"
cleared "two bundles: 2 issues (1 warning) and 3 (2 known issues), two <failure>: a() and d() run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()'

ends kinds-second-only "$a_and_d" "$one
$(run_says '2 issues (including 1 warning)')" "$(line 'a()')" "$(line 'd()')"
cleared "two bundles: 1 issue and 2 (1 warning), two <failure>: a() and d() run again, passed" \
    'Mod.Suite/a()' 'Other.Suite/d()'

warned=$(run_says '2 issues (including 1 warning)')
ends kinds-too-small "$(report "$mod_a" "$(bundle 'fail2:Other.Suite|d()')")" "$warned
$one" "$(line 'a()')" '✘ Test d() failed after 1 seconds with 2 issues.'
not_run_again "two bundles: 2 issues (1 warning) and 1, three <failure>: 2 failing issues, 3 held (3 only with the warning), not run again" \
    "$warned" "$one"

known_too=$(run_says '3 issues (including 1 known issue)')
ends kinds-too-large "$a_and_d" "$one
$known_too" "$(line 'a()')" "$(line 'd()')"
not_run_again "two bundles: 1 issue and 3 (1 known issue), two <failure>: 3 failing issues, 2 held, not run again" \
    "$one" "$known_too"

# MARK: - The sum isn't the report's: not run again, every line named

ends too-large "$a_and_d" "$one
$two" "$(line 'a()')" "$(line 'd()')"
not_run_again "two bundles: 1 issue and 2, two <failure>: an issue no test holds, not run again" "$one" "$two"

ends too-large-first "$a_and_d" "$two
$one" "$(line 'a()')" "$(line 'd()')"
not_run_again "two bundles: 2 issues and 1, two <failure> (the first line alone fits): not run again" "$two" "$one"

ends each-fits "$a_and_d" "$two
$two_later" "$(line 'a()')" "$(line 'd()')"
not_run_again "two bundles: 2 issues twice, two <failure> (each line alone fits): 4 failing issues, not run again" "$two" "$two_later"

ends too-small "$(report "$(bundle 'fail:Mod.Suite|a()' 'fail:Mod|c()')" "$other_d")" "$one
$one_later" "$(line 'a()')" "$(line 'c()')" "$(line 'd()')"
not_run_again "two bundles: 1 issue and 1, three <failure>: not run again" "$one" "$one_later"

ends no-test-in-second "$a_only" "$one
$one_later" "$(line 'a()')"
not_run_again "two bundles: 1 issue and 1, one <failure> (the second run's is a suite's, in no test): not run again" \
    "$one" "$one_later"

ends three-too-large "$(report "$mod_a" "$other_d" "$(bundle 'fail:Third|g()')")" "$one
$two
$three" "$(line 'a()')" "$(line 'd()')" "$(line 'g()')"
not_run_again "two bundles: three failed runs, 1, 2 and 3 issues, three <failure> (the last line, and the first two, fit): not run again" \
    "$one" "$two" "$three"

# MARK: - A line that doesn't count its issues: not run again, whatever the others say

ends second-no-count "$a_only" "$one
$no_count" "$(line 'a()')"
not_run_again "two bundles: 1 issue, then a line with no count, one <failure> (the first line fits): not run again" "$one" "$no_count"

ends first-no-count "$a_only" "$no_count
$one" "$(line 'a()')"
not_run_again "two bundles: a line with no count, then 1 issue, one <failure> (the last line fits): not run again" "$no_count" "$one"

ends no-count-two-failures "$a_and_d" "$one
$no_count" "$(line 'a()')" "$(line 'd()')"
not_run_again "two bundles: 1 issue, then a line with no count, a <failure> in each suite: not run again" "$one" "$no_count"

deferred=$(run_says '2 issues (including 1 deferred issue)')
ends other-kind "$a_and_d" "$deferred
$one" "$(line 'a()')" "$(line 'd()')"
not_run_again "two bundles: 2 issues (including 1 deferred issue, a kind Swift Testing doesn't name), then 1: not run again" "$deferred" "$one"

not_digits=$(run_says 'some issues')
ends not-digits "$a_and_d" "$two
$not_digits" "$(line 'a()')" "$(line 'd()')"
not_run_again "two bundles: 2 issues (the report's two <failure>), then \"some issues\": not run again" "$two" "$not_digits"

ends three-one-no-count "$(report "$mod_a" "$other_d" "$(bundle 'pass:Third|g()')")" "$one
$no_count
$one" "$(line 'a()')" "$(line 'd()')"
not_run_again "two bundles: three failed runs, the middle one with no count, the others' sum the report's: not run again" "$one" "$no_count"

# MARK: - One line, or none: the decisions and messages as they were

ends one-line "$a_only" "$one
✔ Test run with 1 test in 1 suite passed after 0.001 seconds." "$(line 'a()')"
cleared "two bundles: one failed run, 1 issue, the other bundle passed: a() run again, passed (control)" 'Mod.Suite/a()'

ends one-line-too-large "$a_only" "$two" "$(line 'a()')"
not_run_again "two bundles: one failed run, 2 issues, one <failure>: not run again, in the words it had" \
    "retry-failed-tests:   the run had 2 issues that fail ($two), its results hold 1 <failure> and <error>: one no test holds (a suite's, or before its test started) is run again by no retry"

ends one-line-no-count "$a_only" "$no_count" "$(line 'a()')"
not_run_again "two bundles: one failed run, its line with no count: not run again, in the words it had" \
    "retry-failed-tests:   the log has 1 \"✘ Test run with\" lines, not one that counts its issues: $no_count"

ends no-line "$a_only" "Test run with 2 tests in 1 suite failed after 0.001 seconds with 1 issue." "$(line 'a()')"
not_run_again "two bundles: no line starts with \"✘ Test run with\": not run again, in the words it had" \
    'retry-failed-tests:   the log has 0 "✘ Test run with" lines, not one that counts its issues: '

# MARK: - The limit is the whole run's

ends five "$(report "$(bundle 'fail:Mod.Suite|a()' 'fail:Mod.Suite.Inner|b(_:)' 'fail:Mod|c()')" \
    "$(bundle 'fail:Other.Suite|d()' 'fail:Other.Suite|e()')")" "$three
$two" "$(line 'a()')" "$(line 'b(_:)')" "$(line 'c()')" "$(line 'd()')" "$(line 'e()')"
cleared "two bundles: 5 failed tests, 3 and 2: the five run again, passed" \
    'Mod.Suite/a()' 'Mod.Suite/Inner/b(_:)' 'Mod.c()' 'Other.Suite/d()' 'Other.Suite/e()'

ends six "$(report "$(bundle 'fail:Mod.Suite|a()' 'fail:Mod.Suite.Inner|b(_:)' 'fail:Mod|c()')" \
    "$(bundle 'fail:Other.Suite|d()' 'fail:Other.Suite|e()' 'fail:Other|f()')")" "$three
$three" "$(line 'a()')" "$(line 'b(_:)')" "$(line 'c()')" "$(line 'd()')" "$(line 'e()')" "$(line 'f()')"
not_run_again "two bundles: 6 failed tests, 3 in each: over the run's limit of 5, not run again" "6 tests failed (more than 5)"

# MARK: - The retry over two bundles

# retry NAME STATUS LOG SUITE…: a() of Mod and d() of Other failed in the first run (a line each); the second run exits
# with STATUS, prints LOG and reports these suites.
retry() {
    retry_name=$1 retry_status=$2 retry_log=$3
    shift 3
    ends "retry-$retry_name" "$a_and_d" "$one
$one" "$(line 'a()')" "$(line 'd()')"
    report "$@" > "$FAKE/run2.xml"
    printf '%s\n' "$retry_log" > "$FAKE/run2.log"
    echo "$retry_status" > "$FAKE/run2.rc"
}
passed_one='✔ Test run with 1 test in 1 suite passed after 0.001 seconds.'
passed_none='✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.'
both_passed="$passed_one
$passed_one"
a_passes=$(bundle 'pass:Mod.Suite|a()')
d_passes=$(bundle 'pass:Other.Suite|d()')
empty=$(bundle)

retry passes 0 "$both_passed" "$a_passes" "$d_passes"
retry_verdict "two bundles: the retry's report has a suite for each bundle, a() and d() passing: passes" passed

retry other-order 0 "$both_passed" "$d_passes" "$a_passes"
retry_verdict "two bundles: the retry's suites in the other order, both passing: passes" passed

retry empty-last 0 "$both_passed
$passed_none" "$a_passes" "$d_passes" "$empty"
retry_verdict "two bundles: the retry also has an empty suite (tests=\"0\") for a third bundle nobody asked for: passes" passed

retry empty-first 0 "$passed_none
$both_passed" '  <testsuite name="TestResults" errors="0" tests="0" failures="0" skipped="0" time="0.0" />' "$a_passes" "$d_passes"
retry_verdict "two bundles: the empty suite first, as an empty-element tag: passes" passed

retry second-fails 1 "$passed_one
$one" "$a_passes" "$(bundle 'fail:Other.Suite|d()')"
retry_verdict "two bundles: d() fails again, in the second suite: fails" rejected
because 'Other.Suite/d(): failed'

retry first-fails 1 "$one
$passed_one" "$(bundle 'fail:Mod.Suite|a()')" "$d_passes"
retry_verdict "two bundles: a() fails again, in the first suite: fails" rejected
because 'Mod.Suite/a(): failed'

retry fails-status-0 0 "$both_passed" "$(bundle 'fail:Mod.Suite|a()')" "$d_passes"
retry_verdict "two bundles: a() fails again in the first suite, and the retry exits 0: fails" rejected
because 'Mod.Suite/a(): failed'

retry missing 0 "$passed_one
$passed_none" "$a_passes" "$empty"
retry_verdict "two bundles: d() is missing, its bundle's suite empty: fails" rejected
because 'Other.Suite/d(): not in the results'

retry suite-missing 0 "$passed_one" "$a_passes"
retry_verdict "two bundles: the second bundle's suite is missing: fails" rejected
because 'Other.Suite/d(): not in the results'

retry first-suite-missing 0 "$passed_one" "$d_passes"
retry_verdict "two bundles: the first bundle's suite is missing: fails" rejected
because 'Mod.Suite/a(): not in the results'

retry twice 0 "$both_passed" "$a_passes" "$(bundle 'pass:Other.Suite|d()' 'pass:Mod.Suite|a()')"
retry_verdict "two bundles: a() passes in both suites: fails" rejected
because 'Mod.Suite/a(): in the results 2 times'

retry more 0 "$both_passed
$passed_one" "$a_passes" "$d_passes" "$(bundle 'pass:Third|g()')"
retry_verdict "two bundles: a third bundle ran a test nobody asked for: fails" rejected
because 'not asked for, but in the results: Third g()'

retry unfinished 0 "$both_passed" "$a_passes" "$(printf '%s\n' "$d_passes" | sed '/<testcase/s/ time="[^"]*"//')"
retry_verdict "two bundles: d() has no finished time: fails" rejected
because 'Other.Suite/d(): no finished time in the results'

retry suite-says-failed 0 "$both_passed" "$a_passes" "$(printf '%s\n' "$d_passes" | sed 's/failures="0"/failures="1"/')"
retry_verdict "two bundles: the second suite says failures=\"1\", its test passing: fails" rejected
because 'says failures="1"'

retry empty-says-one 0 "$both_passed" "$a_passes" "$d_passes" "$(printf '%s\n' "$empty" | sed 's/tests="0"/tests="1"/')"
retry_verdict "two bundles: a third, empty suite says tests=\"1\": fails" rejected
because 'says tests="1" and holds 0 <testcase>'

retry exit-status 1 "$both_passed" "$a_passes" "$d_passes"
retry_verdict "two bundles: both suites pass, and the retry exits 1: fails" rejected
because 'the retry exited with 1'

# One bundle's failure, retried in a build of two: the other bundle's suite is there, empty.
ends retry-one-asked "$a_only" "$one
✔ Test run with 1 test in 1 suite passed after 0.001 seconds." "$(line 'a()')"
report "$a_passes" "$empty" > "$FAKE/run2.xml"
printf '%s\n' "$passed_one" "$passed_none" > "$FAKE/run2.log"
echo 0 > "$FAKE/run2.rc"
retry_verdict "two bundles: only a() failed, the retry's other suite is empty (tests=\"0\"): passes (control)" passed

finish
