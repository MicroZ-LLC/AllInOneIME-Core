#!/bin/sh
# A skipped test doesn't make the first run's report contradict itself (review of #23, the blocking finding at
# retry-failed-tests.sh:175). Swift Testing's report holds a <testcase> for each test, a skipped one too (a <skipped>
# child, no time), but its suite's tests total counts only the tests that ran: a skipped one is in its skipped total
# alone. A real run here, 6318 tests with 17 of them skipped ("Test run with 6318 tests"), wrote tests="6301"
# skipped="17" and 6318 <testcase>; the probe below wrote tests="2" skipped="4" and 6. The first run's reader took the
# tests total for the number of <testcase> and refused such a report, so no run with a skipped test (every CI run of
# this repository) had its failure run again ("skipped:"). A suite's tests and skipped totals, added, are the number of
# its own <testcase> children (suite by suite, not summed); where they aren't, the report still contradicts itself and
# says nothing, as a total that isn't a count still does (agree-test.sh, "first totals:"): the first run's status
# stands. Every test run alone passes here, so only the first run's evidence can keep the failure.
set -eu
. "$(dirname "$0")/harness.sh"

fail_a=$(failing Mod.Suite 'a()')
passes='    <testcase classname="Mod.Suite" name="passes()" time="1" />'
# Two skipped tests, as Swift Testing writes them: disabled with a comment, and disabled without one.
skip_comment='    <testcase classname="Mod.Off" name="disabledWithComment()" >
      <skipped>off</skipped>
    </testcase>'
skip_bare='    <testcase classname="Mod.Off" name="notEnabled()" >
      <skipped />
    </testcase>'
skip_lines='➜ Test disabledWithComment() skipped: "off"
➜ Test notEnabled() skipped.'
# skips SUITE-ATTRIBUTES [SECOND-SUITE]: a whole first report, a suite with these attributes holding the two skipped
# tests, passes() passing and a() failing (4 <testcase>, 2 of them skipped), then SECOND-SUITE.
skips() {
    printf '%s\n  <testsuite name="TestResults" %s>\n%s\n%s\n%s\n%s\n  </testsuite>\n%s</testsuites>\n' \
        '<?xml version="1.0" encoding="UTF-8"?>
<testsuites>' "$1" "$skip_comment" "$passes" "$skip_bare" "$fail_a" "${2:-}"
}

# MARK: - Skipped tests, counted as Swift Testing counts them: the failure is run again

first_run two "$(skips 'errors="0" tests="2" failures="1" skipped="2" time="2"')" "$skip_lines" "$(line 'a()')"
cleared "skipped: the suite says tests=\"2\" skipped=\"2\" and holds 4 <testcase>, 2 skipped, a() failing: a() run again, passed" \
    'Mod.Suite/a()'

first_run other-suite "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"1\" failures=\"0\" skipped=\"2\" time=\"1\">
$skip_comment
$passes
$skip_bare
  </testsuite>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"1\" failures=\"1\" skipped=\"0\" time=\"1\">
$fail_a
  </testsuite>
</testsuites>" "$skip_lines" "$(line 'a()')"
cleared "skipped: one suite says tests=\"1\" skipped=\"2\" and holds 3, a() failing in the next (tests=\"1\"): a() run again, passed" \
    'Mod.Suite/a()'

# A real report and log of this toolchain (Apple Swift 6.4.4, `swift test --xunit-output r.xml`, its
# r-swift-testing.xml), whole: a suite disabled with a comment (its two tests skipped), a test disabled with a comment,
# one with .enabled(if: false), one passing and one failing.
first_run real '<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="2" failures="1" skipped="4" time="0.00050325">
    <testcase classname="ProbeTests.Skipped" name="two()" >
      <skipped>no file</skipped>
    </testcase>
    <testcase classname="ProbeTests.Skipped" name="one()" >
      <skipped>no file</skipped>
    </testcase>
    <testcase classname="ProbeTests.Outer" name="notEnabled()" >
      <skipped />
    </testcase>
    <testcase classname="ProbeTests.Outer" name="disabledWithComment()" >
      <skipped>off</skipped>
    </testcase>
    <testcase classname="ProbeTests.Outer" name="passes()" time="7.2459e-05" />
    <testcase classname="ProbeTests.Outer" name="fails()" time="0.000294042" >
      <failure message="Expectation failed: 1 == 2 (error)" />
    </testcase>
  </testsuite>
</testsuites>'
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 2503
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite Outer started.
➜ Suite Skipped skipped: "no file"
➜ Test notEnabled() skipped.
◇ Test fails() started.
◇ Test passes() started.
➜ Test disabledWithComment() skipped: "off"
➜ Test two() skipped: "no file"
➜ Test one() skipped: "no file"
✔ Test passes() passed after 0.001 seconds.
✘ Test fails() recorded an issue at T.swift:4:26: Expectation failed: 1 == 2
↳ 1 == 2 → false
✘ Test fails() failed after 0.001 seconds with 1 issue.
✘ Suite Outer failed after 0.001 seconds with 1 issue.
✘ Test run with 6 tests in 2 suites failed after 0.001 seconds with 1 issue.
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests.Outer|fails()' 'ProbeTests.Outer|passes()'
cleared "skipped: a real report, tests=\"2\" skipped=\"4\" and 6 <testcase>, fails() failing: fails() run again, passed" \
    'ProbeTests.Outer/fails()'

# MARK: - Totals that still contradict the report: nothing is cleared

first_run more "$(skips 'errors="0" tests="3" failures="1" skipped="2" time="2"')" "$skip_lines" "$(line 'a()')"
kept "skipped: the suite says tests=\"3\" skipped=\"2\" (5) and holds 4 <testcase>, a() failing: not cleared"

first_run fewer "$(skips 'errors="0" tests="1" failures="1" skipped="2" time="2"')" "$skip_lines" "$(line 'a()')"
kept "skipped: the suite says tests=\"1\" skipped=\"2\" (3) and holds 4 <testcase>, a() failing: not cleared"

first_run skipped-fewer "$(skips 'errors="0" tests="2" failures="1" skipped="1" time="2"')" "$skip_lines" "$(line 'a()')"
kept "skipped: the suite says tests=\"2\" skipped=\"1\" (3) and holds 4 <testcase>, 2 of them skipped: not cleared"

first_run counted-twice "$(skips 'errors="0" tests="4" failures="1" skipped="2" time="2"')" "$skip_lines" "$(line 'a()')"
kept "skipped: the suite says tests=\"4\" (every <testcase>) and skipped=\"2\" (6), and holds 4: not cleared"

first_run not-count "$(skips 'errors="0" tests="2" failures="1" skipped=" 2" time="2"')" "$skip_lines" "$(line 'a()')"
kept "skipped: the suite says skipped=\" 2\" (not a count), tests=\"2\", and holds 4: not cleared"

first_run per-suite "$(skips 'errors="0" tests="2" failures="1" skipped="1" time="2"' \
    '  <testsuite name="More" errors="0" tests="0" failures="0" skipped="1" time="0.0" />
')" "$skip_lines" "$(line 'a()')"
kept "skipped: the suite holding 4 says tests=\"2\" skipped=\"1\", an empty second one skipped=\"1\" (the sum is right): not cleared"

finish
