#!/bin/sh
# The retry gate (plan row 12; a failed retest once counted as a pass, bc7b2ef7). A retried test passes only when the
# second run's results hold a <testcase> with its own classname and name and no <failure>, <error> or <skipped>; the
# second run's exit status and how many <testcase> lines it wrote are not enough. Anything else is a real failure: the
# first run's status, no "counted as passed", nobody named as flaky, and a "retry-failed-tests: … a real failure" line.
set -eu
. "$(dirname "$0")/harness.sh"

retry_setup gate-pass 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the retry holds the test, passing: passes" passed

retry_setup gate-order 'Mod.Suite|a()'
printf '%s\n    <testcase name="a()" time="1" classname="Mod.Suite"></testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: name before classname, open and closed tag, passing: passes" passed

retry_setup gate-nothing 'Mod.Suite|a()'
xml > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the filter matched nothing (no <testcase>), exit 0: fails" rejected

retry_setup gate-skipped 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="0">\n      <skipped />\n    </testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the test was skipped in the retry: fails" rejected

retry_setup gate-skipped-message 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="0">\n      <skipped message="disabled" />\n    </testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the test was skipped with a message in the retry: fails" rejected

retry_setup gate-failure 'Mod.Suite|a()'
xml 'fail:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the retry's <testcase> has a <failure> (exit 0): fails" rejected

retry_setup gate-error 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1">\n      <error message="x" />\n    </testcase>\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the retry's <testcase> has an <error> (exit 0): fails" rejected

retry_setup gate-twice 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' 'fail:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the test twice in the retry, once failed: fails" rejected

retry_setup gate-other-suite 'Mod.Suite|a()'
xml 'pass:Mod.Suite.Inner|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the same function in another suite passed instead: fails" rejected

retry_setup gate-prefix-suite 'Mod.Suite|a()'
xml 'pass:Mod.SuiteTwo|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a suite whose name starts with the suite's passed instead: fails" rejected

retry_setup gate-arguments 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a(_:)' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a parameterised a(_:) passed instead of a(): fails" rejected

retry_setup gate-contained 'Mod.Suite|ab()'
xml 'pass:Mod.Suite|b()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a test whose name is contained in the id passed instead: fails" rejected

retry_setup gate-regex-near 'Mod.Suite|a.b()'
xml 'pass:Mod.Suite|aXb()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a name the id matches as a regex (a.b vs aXb) passed instead: fails" rejected

retry_setup gate-one-of-two 'Mod.Suite|a()' 'Mod|c()'
xml 'pass:Mod.Suite|a()' 'pass:Mod.Other|z()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: two retried, one passed and another test in place of the second: fails" rejected

retry_setup gate-more 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' 'pass:Mod.Suite|passes()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: the filter matched more than asked: fails" rejected

retry_setup gate-empty 'Mod.Suite|a()'
: > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: an empty result file, exit 0: fails" rejected

retry_setup gate-truncated 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" >\n' "$head" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a result file cut off inside the test's <testcase>, exit 0: fails" rejected

retry_setup gate-truncated-after 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" />\n' "$head" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: a result file cut off after the test (no </testsuites>), exit 0: fails" rejected

retry_setup gate-no-file 'Mod.Suite|a()'
echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: no result file at all, exit 0: fails" rejected

retry_setup gate-crash-before 'Mod.Suite|a()'
echo 134 > "$FAKE/run2.rc"
retry_verdict "gate: the retry crashed before the test ran (no result file): fails" rejected

retry_setup gate-crash-after 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 134 > "$FAKE/run2.rc"
retry_verdict "gate: a passing result left behind, but the retry crashed (exit 134): fails" rejected

# An id with characters that mean something to a regex, to the shell and to XML (a raw identifier): the filter is
# escaped, nothing in it is run, and the result's &amp; is read back as "&".
special='`a.b*+?[x] $(touch PWNED) & ^|{y}`()'
retry_setup gate-special "Mod.Suite|$special"
sed 's/&/\&amp;/g' "$FAKE/run1.xml" > "$FAKE/run1.tmp" && mv "$FAKE/run1.tmp" "$FAKE/run1.xml"
xml "pass:Mod.Suite|$special" | sed 's/&/\&amp;/g' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: an id with regex, shell and XML characters, passing: passes" passed
[ ! -e "$work/PWNED" ] || { echo "✘ gate: the id was run as a command"; failures=$((failures + 1)); }
grep -Fqx -- '^Mod\.Suite/`a\.b\*\+\?\[x\] \$\(touch PWNED\) & \^\|\{y\}`\(\)' "$FAKE/run2.args" \
    || { echo "✘ gate: the special id's filter isn't escaped:"; sed 's/^/    /' "$FAKE/run2.args"; failures=$((failures + 1)); }

retry_setup gate-special-near "Mod.Suite|$special"
sed 's/&/\&amp;/g' "$FAKE/run1.xml" > "$FAKE/run1.tmp" && mv "$FAKE/run1.tmp" "$FAKE/run1.xml"
xml 'pass:Mod.Suite|`aXbb x] & y`()' | sed 's/&/\&amp;/g' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "gate: an id with special characters, a near name passed instead: fails" rejected

finish
