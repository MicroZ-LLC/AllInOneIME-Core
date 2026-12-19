#!/bin/sh
# Which tests are run again is what an XML parse of the first run's report says failed (retry gate follow-up), not
# what a line scanner makes of its text ("first:"). The rule, the gate's reader's for the second run: a test failed
# when its <testcase> element has a <failure> or <error> child element; its classname and name are those attributes'
# values as the parser reads them (in any order, quoted either way, on any line, with any whitespace between them,
# entities and character references decoded); each such test once. Text, CDATA, comments and other attributes' values
# are no evidence of a test or of a failure, and a <failure> further down (in a child of the test's child) or an
# element whose name only starts with "failure" isn't the test's failure. A report that isn't well-formed, or that
# declares a DOCTYPE or an entity (SwiftPM never writes one; the gate's reader refuses it too), says nothing: nothing
# is run again. That is with python3 on PATH; without it a shell/awk reader replaces python3 for both reports with the same
# checks (a strict subset: it may refuse an unusual valid form, then nothing is run again; never the reverse), and
# retry-failed-tests-test.sh runs this file again without python3 (RETRY_TEST_NO_PYTHON=1). The cases that show where a
# LINE scanner goes wrong stay as they are: they say the XML reading is right, whichever reader does it.
# Each case: the first run fails with a report, its log printing by name the failed tests the XML holds (a log that
# names other tests than its report contradicts it: agree-test.sh), and as many issues in the run's line, one a test
# (or $issues: the report's <failure> elements; issues-test.sh); each test then run alone (harness.sh's
# $FAKE/alone, the second run's report following its --filter) passes, unless the case says a() fails again. Checked:
# the script's status, how many times `swift test` ran, and which tests the second run ran.
set -eu
. "$(dirname "$0")/harness.sh"

whole_file_marker="whole-file:"
fails_alone=""    # "classname|name" of a test that fails again alone (none: every test passes alone)
printed=""        # the failed tests the first run's log prints, by name (none: each ID's, "a()" for Mod.Suite/a())
issues=""         # the issues the first run's log says it had (none: one for each failed test it prints)
first_path=""     # the PATH the script runs with (none: the fake `swift`, then this one's)
# first NAME STATUS RUNS DESCRIPTION REPORT [ID…]: the script, on a first run that fails with REPORT (the lines between
# $head and $tail; a whole file when it starts with "<?xml"). Checks its STATUS, that `swift test` ran RUNS times and
# that the second run ran exactly the tests IDs (as `swift test list` names them, in any order; none: no second run).
first() {
    first_name=$1 want_status=$2 want_runs=$3 description=$4 report=$5
    shift 5
    setup "first-$first_name"
    case $report in
        "$whole_file_marker"*) printf '%s\n' "${report#"$whole_file_marker"}" ;;
        '<?xml'*) printf '%s\n' "$report" ;;
        *) printf '%s\n%s\n%s\n' "$head" "$report" "$tail" ;;
    esac > "$FAKE/run1.xml"
    names=$printed
    if [ -z "$names" ]; then for id in "$@"; do fn=${id##*/}; names="$names ${fn#*.}"; done; fi
    for fn in $names; do echo "✘ Test $fn failed after 1 seconds with 1 issue."; done > "$FAKE/run1.log"
    ended "${issues:-$(echo $names | wc -w)}" >> "$FAKE/run1.log"; echo 1 > "$FAKE/run1.rc"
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
        echo "✔ ${tag}first: $description"
    else
        echo "✘ ${tag}first: $description: status $status (expected $want_status), swift test ran $runs times (expected $want_runs), the second run ran ${ran:-nothing} (expected ${want:-nothing})"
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
issues=2    # a <failure> in each entry
first twice 0 2 "a() failing in two entries: run again once (control)" "$fail_a
$fail_a" 'Mod.Suite/a()'
issues=""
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
printed="a()"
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

# A <testcase> element anywhere but `testsuites > testsuite` refuses the first run's report, as the gate's reader refuses
# the retry's (xml-test.sh, "misplaced:"; review of #23, F2): nothing is run again. Checking only a test's parent let a
# <testcase> in a <testsuite> nested under <properties>, or in another <testsuite>, name a test to run again; and as the
# log check compares only how many failed, such an entry chose which test was run. Real reports never have one there
# (xml-test.sh). In each case the log prints, by name, the failed tests a reader that checks only the parent finds
# (a() and c() where it takes the misplaced c(), a() where it passes over it), so the log check can't refuse the report
# for the reader: only the reader can. Each twin holds the same report with the misplaced <testcase> in a comment: the
# place isn't refused (an empty nested <testsuite> stays), the element is, and the well-placed failing a() is run again.
mis_c='<testcase classname="Mod" name="c()" time="1"><failure message="x" /></testcase>'
# first_misplaced NAME PRINTED WHERE FORMAT: a failing a() well placed and a failing c() WHERE; FORMAT, a whole report,
# holds both (its %s: c()); PRINTED, the failed tests the log prints.
first_misplaced() {
    printed=$2
    first "misplaced-$1" 1 1 "a failing c() $3, beside a failing a(): nothing is run again" "$(printf "$4" "$mis_c")"
    printed="a()"
    first "misplaced-$1-twin" 0 2 "the same with that c() in a comment: a() run again (control)" \
        "$(printf "$4" "<!-- $mis_c -->")" 'Mod.Suite/a()'
    printed=""
}
first_misplaced in-properties-suite "a() c()" "in a <testsuite> nested in the suite's <properties>" \
    "$head\n    <properties>\n      <testsuite name=\"Misplaced\">%s</testsuite>\n    </properties>\n$fail_a\n$tail"
first_misplaced nested-suite "a() c()" "in a <testsuite> nested in the <testsuite>" \
    "$head\n    <testsuite name=\"Inner\">%s</testsuite>\n$fail_a\n$tail"
first_misplaced suite-in-testcase "a() c()" "in a <testsuite> nested in a passing passes()'s <testcase>" \
    "$head\n    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\"><testsuite name=\"Inner\">%s</testsuite></testcase>\n$fail_a\n$tail"
first_misplaced in-properties "a()" "inside the suite's <properties>" \
    "$head\n    <properties>%s</properties>\n$fail_a\n$tail"
first_misplaced under-root "a()" "directly under <testsuites>" "$head\n$fail_a\n  </testsuite>\n  %s\n</testsuites>"
first_misplaced in-testcase "a()" "nested in a passing passes()'s <testcase>" \
    "$head\n    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\">%s</testcase>\n$fail_a\n$tail"
first_misplaced in-system-out "a()" "as an element in the suite's <system-out>" \
    "$head\n$fail_a\n    <system-out>%s</system-out>\n$tail"
# The misplaced entry is the run's only failure: the run printed one failed test, and the report's one failing entry
# is a() in a <testsuite> under <properties>, every well-placed test passing. Taking it ran a() again, and a pass alone
# turned the failed run into a pass.
printed="a()"
first misplaced-only-failure 1 1 "the only failing <testcase> is a() in a <testsuite> under <properties>: nothing is run again" \
"    <properties>
      <testsuite name=\"Misplaced\">$fail_a</testsuite>
    </properties>
    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\" />"
first misplaced-root-suite 1 1 "a <testsuite> root without <testsuites>, a() failing in it: nothing is run again" \
"<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<testsuite name=\"TestResults\">
$fail_a
</testsuite>"
printed=""

linux_body=$(tail -n +2 "$here/retry-failed-tests-test/linux-first-run.xml")
linux_form="$(cat "$here/retry-failed-tests-test/linux-first-run.xml")"
printed="a()"
first linux-form 0 2 "Linux's report (utf-8 declaration with standalone=\"no\", empty suites with a blank line): a() is run again, and passes" \
    "$linux_form" 'Mod.Suite/a()'
fails_alone="Mod.Suite|a()"
first linux-form-fails-again 1 2 "Linux's report, a() failing again alone: the first run's failure stands" "$linux_form" 'Mod.Suite/a()'
fails_alone=""
linux_variant() {
    first "linux-variant-$1" 1 1 "$2: refused, nothing is run again" "${whole_file_marker}$(printf '%b\n%s' "$3" "$linux_body")"
}
linux_variant leading-newline "Linux's declaration after a newline" '\n<?xml version="1.0" encoding="utf-8" standalone="no"?>'
linux_variant leading-space "Linux's declaration after a space" ' <?xml version="1.0" encoding="utf-8" standalone="no"?>'
linux_variant twice "Linux's declaration twice" '<?xml version="1.0" encoding="utf-8" standalone="no"?>\n<?xml version="1.0" encoding="utf-8" standalone="no"?>'
linux_variant encoding-unknown "encoding utf-9" '<?xml version="1.0" encoding="utf-9" standalone="no"?>'
linux_variant encoding-utf16 "encoding utf-16 on UTF-8 bytes" '<?xml version="1.0" encoding="utf-16" standalone="no"?>'
linux_variant encoding-empty "an empty encoding" '<?xml version="1.0" encoding="" standalone="no"?>'
linux_variant encoding-twice "two encodings" '<?xml version="1.0" encoding="utf-8" encoding="utf-8" standalone="no"?>'
linux_variant standalone-first "standalone before encoding" '<?xml version="1.0" standalone="no" encoding="utf-8"?>'
linux_variant standalone-maybe "standalone maybe" '<?xml version="1.0" encoding="utf-8" standalone="maybe"?>'
linux_variant standalone-capitals "standalone NO" '<?xml version="1.0" encoding="utf-8" standalone="NO"?>'
linux_variant extra-attribute "an extra attribute" '<?xml version="1.0" encoding="utf-8" standalone="no" extra="1"?>'
linux_variant no-version "no version" '<?xml encoding="utf-8" standalone="no"?>'
linux_variant capitals-target "<?XML …?>" '<?XML version="1.0" encoding="utf-8" standalone="no"?>'
linux_variant text-after "text after the declaration" '<?xml version="1.0" encoding="utf-8" standalone="no"?>x'
printed=""

# Updated to the decided rule (no python3: the shell reader replaces python3 for both reports): it reads the toolchain's
# layout, runs a() again, and the plain passing retry is accepted (python-test.sh).
hide_python
first_path="$work/bin:$work/nopy"
first no-python3 0 2 "no python3, the toolchain's layout: the shell reader runs a() again, accepted (control)" \
"    <testcase classname=\"Mod.Suite\" name=\"passes()\" time=\"1\" />
$fail_a" 'Mod.Suite/a()'
first_path=""

finish
