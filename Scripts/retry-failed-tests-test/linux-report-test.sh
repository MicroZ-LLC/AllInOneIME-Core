#!/bin/sh
set -eu
. "$(dirname "$0")/harness.sh"

hide_python
PATH="$work/bin:$work/nopy"

linux_report() {
    cat <<REPORT
<?xml version="1.0" encoding="utf-8" standalone="no"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="0" failures="0" skipped="0" time="0.0">
  </testsuite>
  <testsuite name="TestResults" errors="0" tests="2" failures="$1" skipped="0" time="0.002">
    <testcase classname="Mod.Suite" name="a()" time="0.001">
$2
    </testcase>
    <testcase classname="Mod.Suite" name="passes()" time="0.001" />
  </testsuite>
  <testsuite name="TestResults" errors="0" tests="0" failures="0" skipped="0" time="0.0">
  </testsuite>
</testsuites>
REPORT
}

linux_retry_report() {
    cat <<REPORT
<?xml version="1.0" encoding="utf-8" standalone="no"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="0" failures="0" skipped="0" time="0.0">
  </testsuite>
  <testsuite name="TestResults" errors="0" tests="1" failures="$1" skipped="0" time="0.001">
    <testcase classname="Mod.Suite" name="a()" time="0.001">
$2
    </testcase>
  </testsuite>
  <testsuite name="TestResults" errors="0" tests="0" failures="0" skipped="0" time="0.0">
  </testsuite>
</testsuites>
REPORT
}

retry_setup linux-flaky 'Mod.Suite|a()'
linux_report 1 '      <failure message="x" />' > "$FAKE/run1.xml"
linux_retry_report 0 '' > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "linux: a first report as Swift Testing writes it on Linux, a() failed and passes alone: run again, counted as passed" passed

retry_setup linux-real-failure 'Mod.Suite|a()'
linux_report 1 '      <failure message="x" />' > "$FAKE/run1.xml"
linux_retry_report 1 '      <failure message="x" />' > "$FAKE/run2.xml"
echo 1 > "$FAKE/run2.rc"
retry_verdict "linux: the same report form, a() fails again alone: the first run's failure is kept" rejected

finish
