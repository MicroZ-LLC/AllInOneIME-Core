#!/bin/sh
# Which tests are run again is what an XML parse of the first run's report says failed (retry gate follow-up), not
# what a line scanner makes of its text ("first:"). The rule, the gate's reader's for the second run: a test failed
# when its <testcase> element has a <failure> or <error> child element; its classname and name are those attributes'
# values as the parser reads them (in any order, quoted either way, on any line, with any whitespace between them,
# entities and character references decoded); each such test once. Text, CDATA, comments and other attributes' values
# are no evidence of a test or of a failure, and a <failure> further down (in a child of the test's child) or an
# element whose name only starts with "failure" isn't the test's failure. A report that isn't well-formed, or that
# declares a DOCTYPE or an entity (SwiftPM never writes one; the gate's reader refuses it too), says nothing: nothing
# is run again. That is with python3 on PATH; without it, the line scanner reads the report as before (and the retry
# is then never accepted: python-test.sh).
# Each case: the first run fails with a report, its log printing as many failed tests as the XML holds; each test then
# run alone (harness.sh's $FAKE/alone, the second run's report following its --filter) passes, unless the case says
# a() fails again. Checked: the script's status, how many times `swift test` ran, and which tests the second run ran.
set -eu
. "$(dirname "$0")/harness.sh"

fails_alone=""    # "classname|name" of a test that fails again alone (none: every test passes alone)
printed=""        # how many failed tests the first run's log prints (none: one for each ID)
first_path=""     # the PATH the script runs with (none: the fake `swift`, then this one's)
# first NAME STATUS RUNS DESCRIPTION REPORT [ID…]: the script, on a first run that fails with REPORT (the lines between
# $head and $tail; a whole file when it starts with "<?xml"). Checks its STATUS, that `swift test` ran RUNS times and
# that the second run ran exactly the tests IDs (as `swift test list` names them, in any order; none: no second run).
first() {
    first_name=$1 want_status=$2 want_runs=$3 description=$4 report=$5
    shift 5
    setup "first-$first_name"
    case $report in
        '<?xml'*) printf '%s\n' "$report" ;;
        *) printf '%s\n%s\n%s\n' "$head" "$report" "$tail" ;;
    esac > "$FAKE/run1.xml"
    i=0
    while [ "$i" -lt "${printed:-$#}" ]; do i=$((i + 1)); echo "✘ Test t$i() failed after 1 seconds with 1 issue."; done > "$FAKE/run1.log"
    echo "$ended" >> "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
    for test in 'Mod.Suite|a()' 'Mod.Suite.Inner|b(_:)' 'Mod|c()' 'Mod.Suite|passes()'; do
        if [ "$test" = "$fails_alone" ]; then echo "$test|fail"; else echo "$test|pass"; fi
    done > "$FAKE/alone"
    status=0
    env PATH="${first_path:-$work/bin:$PATH}" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" \
        "$here/retry-failed-tests.sh" swift test --package-path /p --filter Original > "$FAKE/out" 2>&1 || status=$?
    runs=$(cat "$FAKE/runs" 2>/dev/null || echo 0)
    ran=$(LC_ALL=C sort "$FAKE/run2.ran" 2>/dev/null | paste -sd ' ' -)
    want=""
    [ $# -eq 0 ] || want=$(printf '%s\n' "$@" | LC_ALL=C sort | paste -sd ' ' -)
    if [ "$status" -eq "$want_status" ] && [ "$runs" -eq "$want_runs" ] && [ "$ran" = "$want" ]; then
        echo "✔ first: $description"
    else
        echo "✘ first: $description: status $status (expected $want_status), swift test ran $runs times (expected $want_runs), the second run ran ${ran:-nothing} (expected ${want:-nothing})"
        sed 's/^/    /' "$FAKE/out"
        failures=$((failures + 1))
    fi
}
fail_a='    <testcase classname="Mod.Suite" name="a()" time="1" >
      <failure message="x" />
    </testcase>'
tab=$(printf '\t')

# Controls: reports the line scanner reads right, and an XML parse too.
first real 0 2 "the toolchain's layout, a() failing (its <failure> on the next line) between self-closed passing tests: a() run again (control)" \
"    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\" />
$fail_a
    <testcase classname=\"Mod\" name=\"c()\" time=\"1\" />" 'Mod.Suite/a()'
first order 0 2 "a()'s attributes in another order, name before classname: a() run again (control)" \
'    <testcase time="1" name="a()" classname="Mod.Suite" >
      <failure message="x" />
    </testcase>' 'Mod.Suite/a()'
first error 0 2 "c() with an <error> child, not a <failure>: c() run again (control)" \
'    <testcase classname="Mod" name="c()" time="1" >
      <error message="x" />
    </testcase>' 'Mod.c()'
first skipped 0 2 "a skipped passes() beside the failing a(): a() only (control)" \
"    <testcase classname=\"Mod.Suite\" name=\"passes()\" >
      <skipped />
    </testcase>
$fail_a" 'Mod.Suite/a()'
first twice 0 2 "a() failing in two entries: run again once (control)" "$fail_a
$fail_a" 'Mod.Suite/a()'
first escaped-amp 0 2 "an escaped &amp; in another attribute of a()'s: a() run again (control; the twin of \"not well-formed\")" \
'    <testcase classname="Mod.Suite" name="a()" time="1" note="R&amp;D" >
      <failure message="x" />
    </testcase>' 'Mod.Suite/a()'

# Where the line scanner goes wrong: it misses a(), or takes another test for it.
first one-line 0 2 "a() and its <failure> on one line: a() run again" \
'    <testcase classname="Mod.Suite" name="a()" time="1" ><failure message="x" /></testcase>' 'Mod.Suite/a()'
first two-on-a-line 0 2 "a passing passes() and a() on one line, a()'s <failure> on the next: a() run again, not passes()" \
'    <testcase classname="Mod.Suite" name="passes()" time="1" /><testcase classname="Mod.Suite" name="a()" time="1" >
      <failure message="x" />
    </testcase>' 'Mod.Suite/a()'
first cdata-testcase 0 2 "a()'s <system-out> prints a <testcase> tag of passes() (CDATA) before its <failure>: a() run again, not passes()" \
'    <testcase classname="Mod.Suite" name="a()" time="1" >
      <system-out><![CDATA[
<testcase classname="Mod.Suite" name="passes()" time="1" >
]]></system-out>
      <failure message="x" />
    </testcase>' 'Mod.Suite/a()'
# The one that turns a real failure into a pass: a() fails again alone, and passes() (not a()) would be run again.
fails_alone='Mod.Suite|a()'
first comment-testcase 1 2 "a() fails again alone, a comment in it holds a <testcase> tag of passes(): a() run again, a real failure (not passes(), passing)" \
'    <testcase classname="Mod.Suite" name="a()" time="1" >
      <!-- was <testcase classname="Mod.Suite" name="passes()" time="1" > -->
      <failure message="x" />
    </testcase>' 'Mod.Suite/a()'
fails_alone=""
first cdata-failure 0 2 "a passing passes() prints a <failure> tag in its <system-out> (CDATA): a() only" \
"    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\" >
      <system-out><![CDATA[printed: <failure message=\"x\" />]]></system-out>
    </testcase>
$fail_a" 'Mod.Suite/a()'
first comment-failure 0 2 "a passing passes() holds a <failure> in a comment: a() only" \
"    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\" >
      <!-- <failure message=\"x\" /> -->
    </testcase>
$fail_a" 'Mod.Suite/a()'
first nested-failure 0 2 "a <failure> element in a passing passes()'s <system-out>, not its child: a() only" \
"    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\" >
      <system-out><failure message=\"x\" /></system-out>
    </testcase>
$fail_a" 'Mod.Suite/a()'
first failure-prefix 0 2 "a passing passes() with a <failure-screenshot> child, not a <failure>: a() only" \
"    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\" >
      <failure-screenshot path=\"x.png\" />
    </testcase>
$fail_a" 'Mod.Suite/a()'
first next-line 0 2 "a()'s name on the line after its classname: a() run again" \
'    <testcase classname="Mod.Suite"
              name="a()" time="1" >
      <failure message="x" />
    </testcase>' 'Mod.Suite/a()'
first tabs 0 2 "tabs between a()'s tag name and attributes: a() run again" \
"    <testcase${tab}classname=\"Mod.Suite\"${tab}name=\"a()\"${tab}time=\"1\" >
      <failure message=\"x\" />
    </testcase>" 'Mod.Suite/a()'
first spaced-equals 0 2 "spaces around the = of a()'s attributes: a() run again" \
'    <testcase classname = "Mod.Suite" name = "a()" time = "1" >
      <failure message="x" />
    </testcase>' 'Mod.Suite/a()'
first single-quotes 0 2 "a()'s attributes in single quotes: a() run again" \
"    <testcase classname='Mod.Suite' name='a()' time='1' >
      <failure message='x' />
    </testcase>" 'Mod.Suite/a()'
first name-in-value 0 2 "another attribute of a()'s holds ' classname=\"Mod\" name=\"c()\"': a() run again, not c()" \
"    <testcase note=' classname=\"Mod\" name=\"c()\" ' classname=\"Mod.Suite\" name=\"a()\" time=\"1\" >
      <failure message=\"x\" />
    </testcase>" 'Mod.Suite/a()'
first character-references 0 2 "a()'s classname and name in character references (Mod&#46;Suite, &#97;&#x28;)): a() run again" \
'    <testcase classname="Mod&#46;Suite" name="&#97;&#x28;)" time="1" >
      <failure message="x" />
    </testcase>' 'Mod.Suite/a()'

# A report an XML parse refuses says nothing, though the run printed a failed test.
printed=1
first not-well-formed 1 1 "the first report isn't well-formed (a raw & in another attribute of a()'s): nothing is run again" \
'    <testcase classname="Mod.Suite" name="a()" time="1" note="R&D" >
      <failure message="x" />
    </testcase>'
first doctype 1 1 "the first report declares a DOCTYPE, a()'s name an entity of it: nothing is run again (control)" \
'<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE testsuites [ <!ENTITY fn "a()"> ]>
<testsuites>
  <testsuite name="TestResults">
    <testcase classname="Mod.Suite" name="&fn;" time="1" >
      <failure message="x" />
    </testcase>
  </testsuite>
</testsuites>'
printed=""

# Without python3 the line scanner is the fallback: it finds a() in the toolchain's layout and runs it again, and the
# retry is then not accepted (python-test.sh).
hide_python
first_path="$work/bin:$work/nopy"
first no-python3 1 2 "no python3, the toolchain's layout: the line scanner runs a() again, not accepted (control)" \
"    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\" />
$fail_a" 'Mod.Suite/a()'
first_path=""

finish
