#!/bin/sh
# A retry clears only failures the first run's report accounts for (review of #23, the blocking finding at
# retry-failed-tests.sh:184). A <testsuite>'s failures and errors totals are the report's own word on what went wrong
# in it, as its tests and skipped totals are on what ran (agree-test.sh, skipped-test.sh). The first run's reader read
# only those two, so a suite saying tests="2" failures="1" errors="1", holding a() failing and passes() passing, gave
# a() alone: the log naming a() and a() passing alone, the run counted as passed, though the suite says an error
# happened that no <testcase> of it holds. A total its entries don't account for is something that went wrong and that
# no retry ran: the first run's status stands ("outcomes:").
# Swift Testing's counting rules, from real reports of this toolchain (Apple Swift 6.4.4 on macOS, and the swift:6.4
# image on Linux, `swift test --xunit-output r.xml`: the same totals and entries; the "real" case below is macOS's):
# its failures total is the number of issues recorded, each a <failure> child of its test's <testcase> (a test with
# two issues has two, "with 2 issues" in the log; a parameterised test's cases' issues are all its own; a thrown error
# is one, "Caught error: …"; a known issue is neither); its errors total is always "0" (it writes no <error>); its
# tests total counts the tests that ran and its skipped total the skipped ones, a <testcase> each. So a suite's
# failures total is the number of <failure> children of its own <testcase> elements and its errors total that of
# their <error> children: each total on its own (an error counted as a failure is a contradiction too), suite by
# suite, not summed, and a count (digits only). A total that isn't leaves the report contradicting itself, and it says
# nothing, as a tests total that isn't the number of its tests does; a total left out says nothing. Every test run
# alone passes here, so only the first run's evidence can keep the failure. The controls, totals that do account for
# their suite's entries, are run again and pass.
set -eu
. "$(dirname "$0")/harness.sh"

fail_a=$(failing Mod.Suite 'a()')
fail_c=$(failing Mod 'c()')
passes='    <testcase classname="Mod.Suite" name="passes()" time="1" />'
# a() failing with two issues, as Swift Testing writes it: a <failure> for each.
two_issues='    <testcase classname="Mod.Suite" name="a()" time="1" >
      <failure message="Expectation failed: 1 == 2 (error)" />
      <failure message="Caught error: Boom() (error)" />
    </testcase>'
two_issues_line='✘ Test a() failed after 1 seconds with 2 issues.'
skip_comment='    <testcase classname="Mod.Off" name="disabledWithComment()" >
      <skipped>off</skipped>
    </testcase>'
skip_bare='    <testcase classname="Mod.Off" name="notEnabled()" >
      <skipped />
    </testcase>'
skip_lines='➜ Test disabledWithComment() skipped: "off"
➜ Test notEnabled() skipped.'
# suite ATTRIBUTES LINE…: a <testsuite> with these attributes, holding these lines.
suite() {
    suite_attributes=$1
    shift
    printf '  <testsuite name="TestResults" %s>\n' "$suite_attributes"
    printf '%s\n' "$@"
    printf '  </testsuite>'
}
# report SUITE…: a whole first report of these suites.
report() { printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<testsuites>' "$@" '</testsuites>'; }

# MARK: - An error or a failure the suite's entries don't hold: not cleared

first_run errors "$(report "$(suite 'errors="1" tests="2" failures="1" skipped="0" time="2"' "$passes" "$fail_a")")" \
    "$(line 'a()')"
kept "outcomes: the suite says tests=\"2\" failures=\"1\" errors=\"1\", holding passes() passing and a() failing (one <failure>), the log naming a(): an error no entry holds, not cleared"

first_run errors-skipped "$(report "$(suite 'errors="1" tests="2" failures="1" skipped="2" time="2"' \
    "$skip_comment" "$passes" "$skip_bare" "$fail_a")")" "$skip_lines" "$(line 'a()')"
kept "outcomes: the same with two skipped tests (tests=\"2\" skipped=\"2\", 4 <testcase>) and errors=\"1\": not cleared"

first_run errors-other-suite "$(report \
    "$(suite 'errors="0" tests="1" failures="1" skipped="0" time="1"' "$fail_a")" \
    "$(suite 'errors="1" tests="1" failures="0" skipped="0" time="1"' "$passes")")" "$(line 'a()')"
kept "outcomes: a() failing in a suite whose totals hold it, errors=\"1\" in the next, which holds passes() passing: not cleared"

first_run errors-for-failures "$(report "$(suite 'errors="1" tests="2" failures="0" skipped="0" time="2"' \
    "$passes" "$fail_a")")" "$(line 'a()')"
kept "outcomes: the suite says failures=\"0\" errors=\"1\" and holds a() with a <failure>, no <error> (the sum is right): not cleared"

first_run errors-not-count "$(report "$(suite 'errors="+0" tests="2" failures="1" skipped="0" time="2"' \
    "$passes" "$fail_a")")" "$(line 'a()')"
kept "outcomes: the suite says errors=\"+0\" (not a count), a() failing: not cleared"

first_run failures-more "$(report "$(suite 'errors="0" tests="2" failures="2" skipped="0" time="2"' \
    "$passes" "$fail_a")")" "$(line 'a()')"
kept "outcomes: the suite says failures=\"2\" and holds one <failure> (a() failing, passes() passing): a failure no entry holds, not cleared"

first_run failures-per-suite "$(report \
    "$(suite 'errors="0" tests="2" failures="2" skipped="0" time="1"' "$passes" "$fail_a")" \
    "$(suite 'errors="0" tests="1" failures="0" skipped="0" time="1"' "$fail_c")")" "$(line 'a()')" "$(line 'c()')"
kept "outcomes: failures=\"2\" over a() failing and passes(), failures=\"0\" over c() failing in the next (the sum is right): not cleared"

first_run failures-fewer "$(report "$(suite 'errors="0" tests="2" failures="0" skipped="0" time="2"' \
    "$passes" "$fail_a")")" "$(line 'a()')"
kept "outcomes: the suite says failures=\"0\" and holds a() with a <failure>: it contradicts itself, not cleared"

first_run failed-tests-counted "$(report "$(suite 'errors="0" tests="2" failures="1" skipped="0" time="2"' \
    "$passes" "$two_issues")")" "$two_issues_line"
kept "outcomes: the suite says failures=\"1\" and a() holds two <failure> (Swift Testing counts issues, not failed tests): not cleared"

first_run failures-not-count "$(report "$(suite 'errors="0" tests="2" failures=" 1" skipped="0" time="2"' \
    "$passes" "$fail_a")")" "$(line 'a()')"
kept "outcomes: the suite says failures=\" 1\" (not a count), a() failing: not cleared"

# MARK: - Controls: every total accounts for its suite's entries

first_run consistent "$(report "$(suite 'errors="0" tests="2" failures="1" skipped="0" time="2"' \
    "$passes" "$fail_a")")" "$(line 'a()')"
cleared "outcomes: tests=\"2\" failures=\"1\" errors=\"0\", passes() passing and a() failing: a() run again, passed (control)" \
    'Mod.Suite/a()'

first_run two-issues "$(report "$(suite 'errors="0" tests="2" failures="2" skipped="0" time="2"' \
    "$passes" "$two_issues")")" "$two_issues_line"
cleared "outcomes: failures=\"2\", a() failing with two issues (two <failure>), passes() passing: a() run again, passed (control)" \
    'Mod.Suite/a()'

first_run skipped "$(report "$(suite 'errors="0" tests="2" failures="1" skipped="2" time="2"' \
    "$skip_comment" "$passes" "$skip_bare" "$fail_a")")" "$skip_lines" "$(line 'a()')"
cleared "outcomes: tests=\"2\" skipped=\"2\" failures=\"1\" errors=\"0\" over 4 <testcase>, 2 skipped, a() failing: a() run again, passed (control)" \
    'Mod.Suite/a()'

first_run per-suite "$(report \
    "$(suite 'errors="0" tests="1" failures="1" skipped="0" time="1"' "$fail_a")" \
    "$(suite 'errors="0" tests="1" failures="0" skipped="0" time="1"' "$passes")")" "$(line 'a()')"
cleared "outcomes: a() failing in a suite with failures=\"1\", passes() in the next with failures=\"0\" errors=\"0\": a() run again, passed (control)" \
    'Mod.Suite/a()'

first_run left-out "$(report "$(suite 'tests="2" time="2"' "$passes" "$fail_a")")" "$(line 'a()')"
cleared "outcomes: no failures, errors or skipped total (left out: they say nothing), a() failing: a() run again, passed (control)" \
    'Mod.Suite/a()'

# A real report and log of this toolchain (Apple Swift 6.4.4, `swift test --xunit-output r.xml`, its
# r-swift-testing.xml), whole: failures="7" over four failed tests, two of them with two issues (twoIssues(), and
# issueAndThrow(): an expectation and a thrown error), one parameterised with two failing cases (param(_:)) and one
# that throws (throwsError()); known() passes with a known issue (no <failure>, not counted), off() is disabled. The
# swift:6.4 image on Linux writes the same totals and entries.
first_run real '<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="6" failures="7" skipped="1" time="0.00114325">
    <testcase classname="ProbeTests.Outer" name="off()" >
      <skipped>off</skipped>
    </testcase>
    <testcase classname="ProbeTests.Outer" name="known()" time="0.000454042" />
    <testcase classname="ProbeTests.Outer" name="passes()" time="0.000475042" />
    <testcase classname="ProbeTests.Outer" name="param(_:)" time="0.000450042" >
      <failure message="Expectation failed: x == 3 (error)" />
      <failure message="Expectation failed: x == 3 (error)" />
    </testcase>
    <testcase classname="ProbeTests.Outer" name="issueAndThrow()" time="0.000869458" >
      <failure message="Expectation failed: 1 == 2 (error)" />
      <failure message="Caught error: Boom() (error)" />
    </testcase>
    <testcase classname="ProbeTests.Outer" name="twoIssues()" time="0.000547167" >
      <failure message="Expectation failed: 1 == 2 (error)" />
      <failure message="Expectation failed: 3 == 4 (error)" />
    </testcase>
    <testcase classname="ProbeTests.Outer" name="throwsError()" time="0.000858708" >
      <failure message="Caught error: Boom() (error)" />
    </testcase>
  </testsuite>
</testsuites>'
cat > "$FAKE/run1.log" <<'EOF'
Test Suite 'All tests' started at 2026-12-18 11:54:16.672.
Test Suite 'All tests' passed at 2026-12-18 11:54:16.673.
	 Executed 0 tests, with 0 failures (0 unexpected) in 0.000 (0.002) seconds
◇ Test run started.
↳ Testing Library Version: 2503
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite Outer started.
◇ Test issueAndThrow() started.
◇ Test passes() started.
◇ Test throwsError() started.
➜ Test off() skipped: "off"
◇ Test known() started.
◇ Test param(_:) started.
◇ Test twoIssues() started.
✘ Test issueAndThrow() recorded an issue at T.swift:12:41: Expectation failed: 1 == 2
↳ 1 == 2 → false
◇ Test case passing 1 argument x → 2 to param(_:) started.
✘ Test param(_:) recorded an issue with 1 argument x → 2 at T.swift:8:56: Expectation failed: x == 3
↳ x == 3 → false
↳   x → 2
◇ Test case passing 1 argument x → 1 to param(_:) started.
◇ Test case passing 1 argument x → 3 to param(_:) started.
✘ Test param(_:) recorded an issue with 1 argument x → 1 at T.swift:8:56: Expectation failed: x == 3
↳ x == 3 → false
↳   x → 1
━ Test known() recorded a known issue at T.swift:9:43: Expectation failed: 1 == 2
↳ 1 == 2 → false
✘ Test twoIssues() recorded an issue at T.swift:7:30: Expectation failed: 1 == 2
↳ 1 == 2 → false
━ Test known() passed after 0.001 seconds with 1 known issue.
✔ Test passes() passed after 0.001 seconds.
✘ Test twoIssues() recorded an issue at T.swift:7:47: Expectation failed: 3 == 4
↳ 3 == 4 → false
✘ Test twoIssues() failed after 0.001 seconds with 2 issues.
✘ Test param(_:) with 3 test cases failed after 0.001 seconds with 2 issues.
✘ Test issueAndThrow() recorded an issue at T.swift:12:6: Caught error: Boom()
✘ Test issueAndThrow() failed after 0.001 seconds with 2 issues.
✘ Test throwsError() recorded an issue at T.swift:10:6: Caught error: Boom()
✘ Test throwsError() failed after 0.001 seconds with 1 issue.
✘ Suite Outer failed after 0.001 seconds with 8 issues (including 1 known issue).
✘ Test run with 7 tests in 1 suite failed after 0.001 seconds with 8 issues (including 1 known issue).
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests.Outer|param(_:)' 'ProbeTests.Outer|issueAndThrow()' 'ProbeTests.Outer|twoIssues()' \
    'ProbeTests.Outer|throwsError()'
cleared "outcomes: a real report, failures=\"7\" over four failed tests (two issues in three of them), errors=\"0\": the four run again, passed (control)" \
    'ProbeTests.Outer/param(_:)' 'ProbeTests.Outer/issueAndThrow()' 'ProbeTests.Outer/twoIssues()' \
    'ProbeTests.Outer/throwsError()'

finish
