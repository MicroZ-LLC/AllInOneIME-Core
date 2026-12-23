#!/bin/sh
# A retry clears only failures the first run accounts for (review of #23, the blocking finding at
# retry-failed-tests.sh:184, second loop: :87 reads the run's line, "✘ Test run with … failed after … with 2 issues.",
# only for "failed", never its count). Swift Testing's report holds an issue only under a test that started: one
# recorded for a suite, or before its test starts (a suite trait's provideScope throwing, `@Test(arguments: try
# args())` throwing, `@Suite(.enabled(if: try cond()))` throwing), is in the run's count and nowhere in the report, not
# even in a suite's failures total (the real runs below). With flaky() failing only in the first run, flaky() alone was
# run again, passed, and the run counted as passed: the suite that always fails was lost. Swift Testing's count
# (swift-testing 6.4.4; macOS's has this form: outcomes-test.sh's "real"): "with N issue(s)", N every issue, warnings
# and known issues too, which it names "(including W warning(s))", "(including K known issue(s))" or "(including W
# warning(s) and K known issue(s))"; neither a warning nor a known issue is a <failure> (the real runs below). So
# N - W - K must be the number of <failure> and <error> elements of the report's tests (all its suites'), or something
# went wrong that no retry runs: the first run's status stands. A run's line whose count can't be read (left out, not
# digits, a kind of issue Swift Testing doesn't name) says nothing; of a log that ends more than one failed run (one a
# test bundle: two-bundles-test.sh), every line counts, and their sum must be the report's ("issues:"). Every test run alone passes here, so only the first run's evidence can keep the
# failure. The controls, counts that do account for the report, are run again and pass.
set -eu
. "$(dirname "$0")/harness.sh"

fail_a=$(failing Mod.Suite 'a()')
fail_c=$(failing Mod 'c()')
passes='    <testcase classname="Mod.Suite" name="passes()" time="1" />'
# issues2 CLASSNAME NAME: a failing <testcase> with two issues, a <failure> each, as Swift Testing writes it.
issues2() {
    printf '    <testcase classname="%s" name="%s" time="1" >\n      <failure message="x" />\n      <failure message="y" />\n    </testcase>' \
        "$1" "$2"
}
# run_says ISSUES: the line that ends a failing run, its issues as given ("2 issues", "3 issues (including 1 warning)").
run_says() { echo "✘ Test run with 4 tests in 2 suites failed after 1 seconds with $1."; }
# ends NAME REPORT RUN-LINE LOG…: harness.sh's first_run with REPORT, its log printing each LOG line, then RUN-LINE (the
# lines that end the run, as given) in place of first_run's.
ends() {
    ends_line=$3
    first_run "issues-$1" "$2"
    shift 3
    { printf '%s\n' "$@"; printf '%s\n' "$ends_line"; } > "$FAKE/run1.log"
}

# MARK: - The run counts issues its report doesn't hold: not cleared

ends two "$passes
$fail_a" "$(run_says '2 issues')" "$(line 'a()')"
kept "issues: the run says 2 issues, the report holds one <failure> (a() failing, passes() passing), the log naming a(): an issue no entry holds, not cleared"

ends three "$passes
$fail_a" "$(run_says '3 issues')" "$(line 'a()')"
kept "issues: the run says 3 issues, the report holds one <failure> (a()): not cleared"

ends one-for-two "$fail_a
$fail_c" "$(run_says '1 issue')" "$(line 'a()')" "$(line 'c()')"
kept "issues: the run says 1 issue, the report holds two <failure> (a() and c() failing, both in the log): not cleared"

ends warning "$passes
$fail_a" "$(run_says '3 issues (including 1 warning)')" "$(line 'a()')"
kept "issues: 3 issues (including 1 warning), one <failure>: 2 failing issues, 1 held, not cleared"

ends known "$passes
$fail_a" "$(run_says '3 issues (including 1 known issue)')" "$(line 'a()')"
kept "issues: 3 issues (including 1 known issue), one <failure>: 2 failing issues, 1 held, not cleared"

ends both-kinds "$fail_a
$fail_c" "$(run_says '3 issues (including 1 warning and 1 known issue)')" "$(line 'a()')" "$(line 'c()')"
kept "issues: 3 issues (including 1 warning and 1 known issue), two <failure> (a(), c()): 1 failing issue, 2 held (taking off one kind only gives 2), not cleared"

# MARK: - A run's line whose count can't be read, or two whose sum isn't the report's: not cleared

ends no-count "$passes
$fail_a" '✘ Test run with 4 tests in 2 suites failed after 1 seconds.' "$(line 'a()')"
kept "issues: the run's line says no issue count, a() failing: not cleared"

ends not-digits "$passes
$fail_a" "$(run_says 'some issues')" "$(line 'a()')"
kept "issues: the run says \"some issues\" (not a count), a() failing: not cleared"

ends other-kind "$passes
$fail_a" "$(run_says '2 issues (including 1 deferred issue)')" "$(line 'a()')"
kept "issues: 2 issues (including 1 deferred issue, a kind Swift Testing doesn't name), one <failure>: not cleared"

ends ended-twice "$passes
$fail_a" "$(run_says '1 issue')
$(run_says '2 issues')" "$(line 'a()')"
kept "issues: two run lines, 1 issue (the report's one <failure>) then 2: 3 failing issues, 1 held, not cleared"

ends ended-twice-last "$passes
$fail_a" "$(run_says '2 issues')
$(run_says '1 issue')" "$(line 'a()')"
kept "issues: two run lines, 2 issues then 1 (the report's one <failure>): 3 failing issues, 1 held, not cleared"

# A second run line behind a carriage return (a progress line the run overwrote) is a line python3 reads (it opens the log
# with universal newlines: "\r" ends a line): its issue is added, one more than the report holds, and the first
# run's failure stands, with or without python3 (a reader that splits on "\n" only sees one run line and clears a()).
cr=$(printf '\r')
ends carriage-return "$passes
$fail_a" "$(run_says '1 issue')
progress${cr}$(run_says '1 issue')" "$(line 'a()')"
kept "issues: the log ends the run with 1 issue (the report's one <failure>) and, after a carriage return, again with 1 issue: 2 failing issues, 1 held, not cleared"

ends carriage-return-other "$passes
$fail_a" "$(run_says '1 issue')
progress${cr}✘ Test run with 9 tests in 1 suite failed after 1.0 seconds with 1 issue." "$(line 'a()')"
kept "issues: the log ends the run with 1 issue and, after a carriage return, with 9 tests and 1 issue: 2 failing issues, 1 held, not cleared"

# MARK: - Real runs: an issue no <testcase> holds

# Real runs of a probe (swift-testing 6.4.4 in the swift:6.4 image on Linux, `swift test --skip-build --filter …
# --xunit-output r.xml`; its log and r-swift-testing.xml, whole). In each, flaky() fails
# (`#expect(environment["PROBE_PASS"] != nil)`, set in no run here), and:
#   Scoped: `@Suite(ThrowingScope()) struct Scoped { @Test func inScope() }`, ThrowingScope a SuiteTrait & TestScoping
#     whose provideScope throws Boom(): inScope() never starts, and is in no entry and no total;
#   Args: `@Test(arguments: try args()) func param(_ x: Int)`, args() throwing Boom(): param(_:) is in no entry;
#   Conditional: `@Suite(.enabled(if: try cond())) struct Conditional { @Test func gated() }`, cond() throwing Boom():
#     two issues (the suite's, gated()'s), and gated() isn't in the report;
#   warns(): `Issue.record("a warning", severity: .warning)`; known(): `withKnownIssue { #expect(1 == 2) }`;
#   twoIssues(): `#expect(1 == 2); #expect(3 == 4)`.
# Each report's failures total is its <failure> elements, so the totals' checks (outcomes-test.sh) don't see it.
# flaky_entry TIME: flaky()'s entry in these reports, with its time.
flaky_entry() {
    printf '    <testcase classname="ProbeTests" name="flaky()" time="%s" >\n      <failure message="%s" />\n    </testcase>' \
        "$1" 'Expectation failed: ProcessInfo.processInfo.environment[&quot;PROBE_PASS&quot;] != nil (error)'
}

first_run issues-real-scope "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"1\" failures=\"1\" skipped=\"0\" time=\"0.000819483\">
$(flaky_entry 0.000601594)

  </testsuite>
</testsuites>"
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 6.4.4 (e8fb4ac7ece3c3e)
↳ Target Platform: x86_64-unknown-linux-gnu
◇ Test flaky() started.
✘ Suite Scoped recorded an issue at T.swift:16:2: Caught error: Boom()
✘ Test flaky() recorded an issue at T.swift:6:22: Expectation failed: ProcessInfo.processInfo.environment["PROBE_PASS"] != nil
↳ ProcessInfo.processInfo.environment["PROBE_PASS"] != nil → false
↳   ProcessInfo.processInfo.environment["PROBE_PASS"] → nil
✘ Test flaky() failed after 0.001 seconds with 1 issue.
✘ Test run with 1 test in 0 suites failed after 0.001 seconds with 2 issues.
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests|flaky()'
kept "issues: a real run, Scoped's suite trait throwing from provideScope, flaky() failing: 2 issues, one <failure>, not cleared"

first_run issues-real-arguments "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"1\" failures=\"1\" skipped=\"0\" time=\"0.000744721\">

$(flaky_entry 0.000568334)
  </testsuite>
</testsuites>"
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 6.4.4 (e8fb4ac7ece3c3e)
↳ Target Platform: x86_64-unknown-linux-gnu
◇ Test flaky() started.
◇ Suite Args started.
✘ Test param(_:) recorded an issue with 1 argument : Caught error: Boom()
✘ Suite Args failed after 0.001 seconds with 1 issue.
✘ Test flaky() recorded an issue at T.swift:6:22: Expectation failed: ProcessInfo.processInfo.environment["PROBE_PASS"] != nil
↳ ProcessInfo.processInfo.environment["PROBE_PASS"] != nil → false
↳   ProcessInfo.processInfo.environment["PROBE_PASS"] → nil
✘ Test flaky() failed after 0.001 seconds with 1 issue.
✘ Test run with 1 test in 1 suite failed after 0.001 seconds with 2 issues.
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests|flaky()'
kept "issues: a real run, param(_:)'s arguments throwing, flaky() failing: 2 issues, one <failure>, not cleared"

first_run issues-real-enabled-if "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"1\" failures=\"1\" skipped=\"0\" time=\"0.00073363\">
$(flaky_entry 0.00057261)

  </testsuite>
</testsuites>"
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 6.4.4 (e8fb4ac7ece3c3e)
↳ Target Platform: x86_64-unknown-linux-gnu
◇ Test flaky() started.
✘ Suite Conditional recorded an issue: Caught error: Boom()
✘ Test gated() recorded an issue: Caught error: Boom()
✘ Test flaky() recorded an issue at T.swift:6:22: Expectation failed: ProcessInfo.processInfo.environment["PROBE_PASS"] != nil
↳ ProcessInfo.processInfo.environment["PROBE_PASS"] != nil → false
↳   ProcessInfo.processInfo.environment["PROBE_PASS"] → nil
✘ Test flaky() failed after 0.001 seconds with 1 issue.
✘ Test run with 1 test in 0 suites failed after 0.001 seconds with 3 issues.
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests|flaky()'
kept "issues: a real run, Conditional's .enabled(if:) throwing, flaky() failing: 3 issues, one <failure>, not cleared"

first_run issues-real-scope-warning-known "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"3\" failures=\"1\" skipped=\"0\" time=\"0.000709359\">
    <testcase classname=\"ProbeTests\" name=\"known()\" time=\"0.000478381\" />
    <testcase classname=\"ProbeTests\" name=\"warns()\" time=\"0.000352558\" />

$(flaky_entry 0.000481255)
  </testsuite>
</testsuites>"
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 6.4.4 (e8fb4ac7ece3c3e)
↳ Target Platform: x86_64-unknown-linux-gnu
◇ Test known() started.
◇ Test warns() started.
◇ Test flaky() started.
⚠︎ Test warns() recorded a warning at T.swift:37:79: Issue recorded
↳ a warning
✔ Test warns() passed after 0.001 seconds with 1 warning.
✘ Suite Scoped recorded an issue at T.swift:16:2: Caught error: Boom()
━ Test known() recorded a known issue at T.swift:40:85: Expectation failed: 1 == 2
↳ 1 == 2 → false
━ Test known() passed after 0.001 seconds with 1 known issue.
✘ Test flaky() recorded an issue at T.swift:6:22: Expectation failed: ProcessInfo.processInfo.environment["PROBE_PASS"] != nil
↳ ProcessInfo.processInfo.environment["PROBE_PASS"] != nil → false
↳   ProcessInfo.processInfo.environment["PROBE_PASS"] → nil
✘ Test flaky() failed after 0.001 seconds with 1 issue.
✘ Test run with 3 tests in 0 suites failed after 0.001 seconds with 4 issues (including 1 warning and 1 known issue).
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests|flaky()' 'ProbeTests|known()' 'ProbeTests|warns()'
kept "issues: a real run, Scoped's trait throwing beside a warning and a known issue, flaky() failing: 4 issues (including 1 warning and 1 known issue), one <failure>, not cleared"

# MARK: - Controls: the run's count, less its warnings and known issues, is the report's <failure> and <error> elements

ends one "$passes
$fail_a" "$(run_says '1 issue')" "$(line 'a()')"
cleared "issues: 1 issue, a() failing (one <failure>): a() run again, passed (control)" 'Mod.Suite/a()'

ends two-in-one "$passes
$(issues2 Mod.Suite 'a()')" "$(run_says '2 issues')" '✘ Test a() failed after 1 seconds with 2 issues.'
cleared "issues: 2 issues, a() failing with two (two <failure>): a() run again, passed (control)" 'Mod.Suite/a()'

ends five "$(issues2 Mod.Suite 'a()')
$(issues2 Mod.Suite.Inner 'b(_:)')
$fail_c" "$(run_says '7 issues (including 1 warning and 1 known issue)')" \
    '✘ Test a() failed after 1 seconds with 2 issues.' \
    '✘ Test b(_:) with 2 test cases failed after 1 seconds with 2 issues.' "$(line 'c()')"
cleared "issues: 7 issues (including 1 warning and 1 known issue), five <failure> (a(), b(_:) two each, c()): the three run again, passed (control)" \
    'Mod.Suite/a()' 'Mod.Suite/Inner/b(_:)' 'Mod.c()'

ends plural-kinds "$fail_a
$fail_c" "$(run_says '6 issues (including 2 warnings and 2 known issues)')" "$(line 'a()')" "$(line 'c()')"
cleared "issues: 6 issues (including 2 warnings and 2 known issues), two <failure> (a(), c()): both run again, passed (control)" \
    'Mod.Suite/a()' 'Mod.c()'

ends warnings "$passes
$fail_a" "$(run_says '3 issues (including 2 warnings)')" "$(line 'a()')"
cleared "issues: 3 issues (including 2 warnings), one <failure> (a()): a() run again, passed (control)" 'Mod.Suite/a()'

ends known-issues "$passes
$fail_a" "$(run_says '3 issues (including 2 known issues)')" "$(line 'a()')"
cleared "issues: 3 issues (including 2 known issues), one <failure> (a()): a() run again, passed (control)" 'Mod.Suite/a()'

ends suites "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\">
$fail_a
  </testsuite>
  <testsuite name=\"TestResults\">
$passes
$fail_c
  </testsuite>
</testsuites>" "$(run_says '2 issues')" "$(line 'a()')" "$(line 'c()')"
cleared "issues: 2 issues, a() failing in one <testsuite> and c() in the next (the report's, not a suite's): both run again, passed (control)" \
    'Mod.Suite/a()' 'Mod.c()'

ends error "$passes
$fail_a
    <testcase classname=\"Mod\" name=\"c()\" time=\"1\" >
      <error message=\"x\" />
    </testcase>" "$(run_says '2 issues')" "$(line 'a()')" "$(line 'c()')"
cleared "issues: 2 issues, a() with a <failure> and c() with an <error>: both run again, passed (control)" \
    'Mod.Suite/a()' 'Mod.c()'

# Real runs of the same probe: a warning and a known issue are no <failure>, and a test with two issues has two.
first_run issues-real-warning "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"2\" failures=\"1\" skipped=\"0\" time=\"0.000827138\">
$(flaky_entry 0.000645394)
    <testcase classname=\"ProbeTests\" name=\"warns()\" time=\"0.0003304\" />
  </testsuite>
</testsuites>"
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 6.4.4 (e8fb4ac7ece3c3e)
↳ Target Platform: x86_64-unknown-linux-gnu
◇ Test flaky() started.
◇ Test warns() started.
⚠︎ Test warns() recorded a warning at T.swift:37:79: Issue recorded
↳ a warning
✔ Test warns() passed after 0.001 seconds with 1 warning.
✘ Test flaky() recorded an issue at T.swift:6:22: Expectation failed: ProcessInfo.processInfo.environment["PROBE_PASS"] != nil
↳ ProcessInfo.processInfo.environment["PROBE_PASS"] != nil → false
↳   ProcessInfo.processInfo.environment["PROBE_PASS"] → nil
✘ Test flaky() failed after 0.001 seconds with 1 issue.
✘ Test run with 2 tests in 0 suites failed after 0.001 seconds with 2 issues (including 1 warning).
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests|flaky()' 'ProbeTests|warns()'
cleared "issues: a real run, 2 issues (including 1 warning), flaky() failing (one <failure>): flaky() run again, passed (control)" \
    'ProbeTests.flaky()'

first_run issues-real-warning-known "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"3\" failures=\"1\" skipped=\"0\" time=\"0.000719884\">
    <testcase classname=\"ProbeTests\" name=\"known()\" time=\"0.000538395\" />
$(flaky_entry 0.000567824)
    <testcase classname=\"ProbeTests\" name=\"warns()\" time=\"0.000265945\" />
  </testsuite>
</testsuites>"
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 6.4.4 (e8fb4ac7ece3c3e)
↳ Target Platform: x86_64-unknown-linux-gnu
◇ Test warns() started.
◇ Test known() started.
◇ Test flaky() started.
⚠︎ Test warns() recorded a warning at T.swift:37:79: Issue recorded
↳ a warning
✔ Test warns() passed after 0.001 seconds with 1 warning.
━ Test known() recorded a known issue at T.swift:40:85: Expectation failed: 1 == 2
↳ 1 == 2 → false
✘ Test flaky() recorded an issue at T.swift:6:22: Expectation failed: ProcessInfo.processInfo.environment["PROBE_PASS"] != nil
↳ ProcessInfo.processInfo.environment["PROBE_PASS"] != nil → false
↳   ProcessInfo.processInfo.environment["PROBE_PASS"] → nil
━ Test known() passed after 0.001 seconds with 1 known issue.
✘ Test flaky() failed after 0.001 seconds with 1 issue.
✘ Test run with 3 tests in 0 suites failed after 0.001 seconds with 3 issues (including 1 warning and 1 known issue).
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests|flaky()' 'ProbeTests|known()' 'ProbeTests|warns()'
cleared "issues: a real run, 3 issues (including 1 warning and 1 known issue), flaky() failing (one <failure>): flaky() run again, passed (control)" \
    'ProbeTests.flaky()'

first_run issues-real-known-two "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"3\" failures=\"3\" skipped=\"0\" time=\"0.000741452\">
    <testcase classname=\"ProbeTests\" name=\"twoIssues()\" time=\"0.000503439\" >
      <failure message=\"Expectation failed: 1 == 2 (error)\" />
      <failure message=\"Expectation failed: 3 == 4 (error)\" />
    </testcase>
$(flaky_entry 0.000525911)
    <testcase classname=\"ProbeTests\" name=\"known()\" time=\"0.000503708\" />
  </testsuite>
</testsuites>"
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 6.4.4 (e8fb4ac7ece3c3e)
↳ Target Platform: x86_64-unknown-linux-gnu
◇ Test flaky() started.
◇ Test known() started.
◇ Test twoIssues() started.
━ Test known() recorded a known issue at T.swift:40:85: Expectation failed: 1 == 2
↳ 1 == 2 → false
✘ Test flaky() recorded an issue at T.swift:6:22: Expectation failed: ProcessInfo.processInfo.environment["PROBE_PASS"] != nil
↳ ProcessInfo.processInfo.environment["PROBE_PASS"] != nil → false
↳   ProcessInfo.processInfo.environment["PROBE_PASS"] → nil
✘ Test twoIssues() recorded an issue at T.swift:43:66: Expectation failed: 1 == 2
↳ 1 == 2 → false
✘ Test twoIssues() recorded an issue at T.swift:43:83: Expectation failed: 3 == 4
↳ 3 == 4 → false
━ Test known() passed after 0.001 seconds with 1 known issue.
✘ Test flaky() failed after 0.001 seconds with 1 issue.
✘ Test twoIssues() failed after 0.001 seconds with 2 issues.
✘ Test run with 3 tests in 0 suites failed after 0.001 seconds with 4 issues (including 1 known issue).
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests|flaky()' 'ProbeTests|known()' 'ProbeTests|twoIssues()'
cleared "issues: a real run, 4 issues (including 1 known issue), flaky() failing and twoIssues() with two (three <failure>): both run again, passed (control)" \
    'ProbeTests.flaky()' 'ProbeTests.twoIssues()'

finish
