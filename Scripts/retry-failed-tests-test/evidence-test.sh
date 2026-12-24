#!/bin/sh
# What proves that a retried test finished, passing: its entry's `time` ("evidence:"), real reports of the toolchain
# accepted or refused as they should be ("real:"), and suite totals that say no test failed ("totals:").
set -eu
. "$(dirname "$0")/harness.sh"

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

linux_retry_report() {
    printf '%b\n' "$1"
    printf '%s\n' '<testsuites>' \
        '  <testsuite name="TestResults" errors="0" tests="1" failures="0" skipped="0" time="0.000377">' \
        '    <testcase classname="Mod.Suite" name="a()" time="0.00033"/>' \
        '  </testsuite>' \
        '  <testsuite name="TestResults" errors="0" tests="0" failures="0" skipped="0" time="9.4125e-05">' '' '  </testsuite>' \
        '</testsuites>'
}
linux_declaration='<?xml version="1.0" encoding="utf-8" standalone="no"?>'
linux_retry_setup() {
    retry_setup "$1" 'Mod.Suite|a()'
    cp "$here/retry-failed-tests-test/linux-first-run.xml" "$FAKE/run1.xml"
}
linux_retry_setup real-linux
linux_retry_report "$linux_declaration" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "real: Linux's report for the first run and for the retry (utf-8 declaration, standalone no): passes" passed

retry_setup real-linux-retry-only 'Mod.Suite|a()'
linux_retry_report "$linux_declaration" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "real: Linux's report for the retry only (utf-8 declaration, standalone no): passes" passed

linux_retry_setup real-linux-failed
{ printf '%s\n' "$linux_declaration" '<testsuites>' '  <testsuite name="TestResults" errors="0" tests="1" failures="1" skipped="0" time="0.000377">' \
    '    <testcase classname="Mod.Suite" name="a()" time="0.00033">' '      <failure message="Issue recorded (error): the probe failed"/>' '    </testcase>' '  </testsuite>' '</testsuites>'; } > "$FAKE/run2.xml"
echo 1 > "$FAKE/run2.rc"
retry_verdict "real: Linux's report for the first run and for the retry, the retry failing: not accepted" rejected

linux_retry_variant() {
    retry_setup "real-linux-$1" 'Mod.Suite|a()'
    linux_retry_report "$3" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
    retry_verdict "real: Linux's retry report with $2: not accepted" rejected
}
linux_retry_variant leading-newline "its declaration after a newline" '\n<?xml version="1.0" encoding="utf-8" standalone="no"?>'
linux_retry_variant twice "its declaration twice" '<?xml version="1.0" encoding="utf-8" standalone="no"?>\n<?xml version="1.0" encoding="utf-8" standalone="no"?>'
linux_retry_variant encoding-unknown "encoding utf-9" '<?xml version="1.0" encoding="utf-9" standalone="no"?>'
linux_retry_variant encoding-utf16 "encoding utf-16 on UTF-8 bytes" '<?xml version="1.0" encoding="utf-16" standalone="no"?>'
linux_retry_variant standalone-first "standalone before encoding" '<?xml version="1.0" standalone="no" encoding="utf-8"?>'
linux_retry_variant standalone-maybe "standalone maybe" '<?xml version="1.0" encoding="utf-8" standalone="maybe"?>'
linux_retry_variant extra-attribute "an extra attribute in the declaration" '<?xml version="1.0" encoding="utf-8" standalone="no" extra="1"?>'
linux_retry_variant no-version "no version" '<?xml encoding="utf-8" standalone="no"?>'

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

# A <testsuite>'s totals are the report's own word on its tests (review 3 of #9): Swift Testing writes errors, tests,
# failures and skipped on each (see "real:" above), all 0 when its tests passed. A suite whose failures, errors or
# skipped is more than 0 says a test didn't pass, so the report proves no pass, even when no <testcase> in it has a
# <failure>, <error> or <skipped> child (the report contradicts itself). The twins, the same totals at 0, pass.
# totals NAME passed|rejected DESCRIPTION ATTRIBUTES [SUITE]: a() passing in a suite with ATTRIBUTES, then SUITE.
totals() {
    retry_setup "totals-$1" 'Mod.Suite|a()'
    printf '%s\n  <testsuite name="TestResults" %s>\n%s\n  </testsuite>\n%s</testsuites>\n' \
        '<?xml version="1.0" encoding="UTF-8"?>
<testsuites>' "$4" "$pass_a" "${5:-}" > "$FAKE/run2.xml"
    echo 0 > "$FAKE/run2.rc"
    retry_verdict "totals: $3" "$2"
}
totals zero passed 'every total 0 (the real form), a() passing: passes' \
    'errors="0" tests="1" failures="0" skipped="0" time="0.000301"'
totals failures rejected 'the suite says failures="1", a() passing with no <failure>: fails' \
    'errors="0" tests="1" failures="1" skipped="0" time="0.000301"'
totals errors rejected 'the suite says errors="1", a() passing with no <error>: fails' \
    'errors="1" tests="1" failures="0" skipped="0" time="0.000301"'
totals skipped rejected 'the suite says skipped="1", a() passing with no <skipped>: fails' \
    'errors="0" tests="1" failures="0" skipped="1" time="0.000301"'
totals second-suite-zero passed 'a second, empty <testsuite>, every total 0: passes' \
    'errors="0" tests="1" failures="0" skipped="0" time="0.000301"' \
    '  <testsuite name="More" errors="0" tests="0" failures="0" skipped="0" time="0.0" />
'
totals second-suite rejected 'a second, empty <testsuite> says failures="2": fails' \
    'errors="0" tests="1" failures="0" skipped="0" time="0.000301"' \
    '  <testsuite name="More" errors="0" tests="0" failures="2" skipped="0" time="0.0" />
'

# A suite's `tests` total is its word on how many tests it holds (review of #23, F3): where it is there, it is the number
# of its <testcase> children, counted suite by suite, or the report contradicts itself and proves no pass (a test it
# counts is not in it). A total left out says nothing; one that isn't a count, digits only, proves nothing, as for the
# other totals. The twins: tests="1" with a() (the real form, "totals: every total 0" above), tests="0" on an empty
# second suite, none at all (gate-test.sh's reports), tests="2" holding two (evidence "real:").
totals tests-more rejected 'the suite says tests="2", holding only a(), passing: fails' \
    'errors="0" tests="2" failures="0" skipped="0" time="0.000301"'
totals tests-zero rejected 'the suite says tests="0", holding a(), passing: fails' \
    'errors="0" tests="0" failures="0" skipped="0" time="0.000301"'
totals tests-not-count rejected 'the suite says tests=" 1" (not a count), holding a(), passing: fails' \
    'errors="0" tests=" 1" failures="0" skipped="0" time="0.000301"'
totals tests-second-suite rejected 'a second, empty <testsuite> says tests="1": fails' \
    'errors="0" tests="1" failures="0" skipped="0" time="0.000301"' \
    '  <testsuite name="More" errors="0" tests="1" failures="0" skipped="0" time="0.0" />
'
totals tests-per-suite rejected 'the suite holding a() says tests="0", an empty second one tests="1" (the sum is right): fails' \
    'errors="0" tests="0" failures="0" skipped="0" time="0.000301"' \
    '  <testsuite name="More" errors="0" tests="1" failures="0" skipped="0" time="0.0" />
'
totals tests-left-out passed 'no tests total, every other total 0, a() passing: passes (control)' \
    'errors="0" failures="0" skipped="0" time="0.000301"'

finish
