#!/bin/sh
# A failed test's name in the log names one test only (review of #23, the second finding at
# retry-failed-tests.sh:218). The log names a failed test by its function's name, without its suite ("✘ Test
# aColumnKeepsItsKeys() failed after …"), but the results (xUnit) name each test's suite (`classname`). So a failed
# test is taken from the results: only that one (its suite's id) is run again, and it is counted as passed when it
# passes alone, also where a test of the same name in another suite passed (in its <testsuite> or another): "cleared".
# The failure is kept ("same name:", the first run's status stands) only where the script truly can't tell which test
# failed: the results hold one classname and name both failing and not failing (two <testcase> of one id with different
# outcomes, in one <testsuite> or two); the failed test's classname is missing or empty while its name is also that of
# another test; or the log and the results disagree on how many tests of that name failed. When every test of that
# name failed, the log names it as many times and they are all run again (the controls, as agree-test.sh's "two tests
# named a() in two suites"). Every test run alone passes here, so only the first run's evidence can keep the failure.
set -eu
. "$(dirname "$0")/harness.sh"

name='aColumnKeepsItsKeys()'
pass_x="    <testcase classname=\"Mod.SuiteX\" name=\"$name\" time=\"1\" />"
fail_x=$(failing Mod.SuiteX "$name")
fail_y=$(failing Mod.SuiteY "$name")
passes='    <testcase classname="Mod.Suite" name="passes()" time="1" />'

# MARK: - The name also passed in another suite: the failing suite's test is run again, and cleared

first_run passed-before "$pass_x
$fail_y" "$(line "$name")"
known "Mod.SuiteX|$name" "Mod.SuiteY|$name"
cleared "same name: SuiteX's $name passing, then SuiteY's failing, the log naming $name once: only the failing one run again, passed" \
    "Mod.SuiteY/$name"

first_run passed-after "$fail_y
$passes
$pass_x" "$(line "$name")"
known "Mod.SuiteX|$name" "Mod.SuiteY|$name"
cleared "same name: SuiteY's $name failing, then SuiteX's passing, the log naming $name once: only the failing one run again, passed" \
    "Mod.SuiteY/$name"

first_run other-testsuite "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"1\" failures=\"0\" skipped=\"0\" time=\"1\">
    <testcase classname=\"Wire.SuiteX\" name=\"$name\" time=\"1\" />
  </testsuite>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"2\" failures=\"1\" skipped=\"0\" time=\"1\">
$passes
$fail_y
  </testsuite>
</testsuites>" "$(line "$name")"
known "Wire.SuiteX|$name" "Mod.SuiteY|$name"
cleared "same name: Wire.SuiteX's $name passing in one <testsuite>, Mod.SuiteY's failing in the next: only the failing one run again, passed" \
    "Mod.SuiteY/$name"

# A real report and log of this toolchain (Apple Swift 6.4.4, `swift test --xunit-output r.xml`, its
# r-swift-testing.xml), whole: Outer's keeps() failed and Other's keeps() passed, and the log says only "keeps()".
first_run real '<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="2" failures="1" skipped="0" time="0.000570584">
    <testcase classname="ProbeTests.Outer" name="keeps()" time="0.000349625" >
      <failure message="Expectation failed: Bool(false) (error)" />
    </testcase>
    <testcase classname="ProbeTests.Other" name="keeps()" time="5.5375e-05" />
  </testsuite>
</testsuites>'
cat > "$FAKE/run1.log" <<'EOF'
◇ Test run started.
↳ Testing Library Version: 2503
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite Other started.
◇ Suite Outer started.
◇ Test keeps() started.
◇ Test keeps() started.
✔ Test keeps() passed after 0.001 seconds.
✔ Suite Other passed after 0.001 seconds.
✘ Test keeps() recorded an issue at T.swift:5:26: Expectation failed: Bool(false)
↳ Bool(false) → false
↳   false → ()
✘ Test keeps() failed after 0.001 seconds with 1 issue.
✘ Suite Outer failed after 0.001 seconds with 1 issue.
✘ Test run with 2 tests in 2 suites failed after 0.001 seconds with 1 issue.
Note: Some test targets reported failures:
  - ProbeTests (Swift Testing)
EOF
known 'ProbeTests.Outer|keeps()' 'ProbeTests.Other|keeps()'
cleared "same name: a real report, Outer's keeps() failing and Other's passing, the log naming keeps() once: only Outer's run again, passed" \
    "ProbeTests.Outer/keeps()"

# MARK: - The script can't tell which test failed: not cleared

first_run one-id-one-suite "$fail_x
$pass_x" "$(line "$name")"
known "Mod.SuiteX|$name"
kept "same name: one <testsuite> holding Mod.SuiteX's $name failing and Mod.SuiteX's $name passing, the log naming $name once: not cleared"

first_run one-id-two-suites "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuites>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"1\" failures=\"1\" skipped=\"0\" time=\"1\">
$fail_x
  </testsuite>
  <testsuite name=\"TestResults\" errors=\"0\" tests=\"1\" failures=\"0\" skipped=\"0\" time=\"1\">
$pass_x
  </testsuite>
</testsuites>" "$(line "$name")"
known "Mod.SuiteX|$name"
kept "same name: Mod.SuiteX's $name failing in one <testsuite> and passing in the next, the log naming $name once: not cleared"

first_run empty-classname "    <testcase classname=\"\" name=\"$name\" time=\"1\" >
      <failure message=\"x\" />
    </testcase>
$pass_x" "$(line "$name")"
known "Mod.SuiteX|$name"
kept "same name: a failing $name with an empty classname, Mod.SuiteX's $name passing: not cleared"

first_run no-classname "    <testcase name=\"$name\" time=\"1\" >
      <failure message=\"x\" />
    </testcase>
$pass_x" "$(line "$name")"
known "Mod.SuiteX|$name"
kept "same name: a failing $name with no classname, Mod.SuiteX's $name passing: not cleared"

first_run log-twice-results-once "$pass_x
$fail_y" "$(line "$name")" "$(line "$name")"
known "Mod.SuiteX|$name" "Mod.SuiteY|$name"
kept "same name: the log naming $name twice, the results holding one failing (SuiteY's) and one passing (SuiteX's): not cleared"

# MARK: - Controls: every test of the name failed, or the passing one has another name

first_run both-failed "$passes
$fail_x
$fail_y" "$(line "$name")" "$(line "$name")"
known "Mod.SuiteX|$name" "Mod.SuiteY|$name"
cleared "same name: SuiteX's and SuiteY's $name both failing, passes() passing, the log naming $name twice: both run again, passed (control)" \
    "Mod.SuiteX/$name" "Mod.SuiteY/$name"

first_run other-name "    <testcase classname=\"Mod.SuiteX\" name=\"aColumnKeepsItsKeys(_:)\" time=\"1\" />
$fail_y" "$(line "$name")"
known "Mod.SuiteX|aColumnKeepsItsKeys(_:)" "Mod.SuiteY|$name"
cleared "same name: SuiteX's aColumnKeepsItsKeys(_:) passing is another name, SuiteY's $name failing: run again, passed (control)" \
    "Mod.SuiteY/$name"

finish
