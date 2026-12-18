#!/bin/sh
# The retry's results are read as XML (review of 59891e1): what proves a test passed is a <testcase> element in a
# well-formed document, not text shaped like one. The rule pinned here, from how SwiftPM writes both Swift Testing's
# and XCTest's xUnit files (<testsuites> holding <testsuite name="TestResults"> holding one <testcase> per test, see
# xml() in harness.sh): a test's evidence is a <testcase> child of a <testsuite> child of the root <testsuites> (any
# number of <testsuite>); a <testcase> anywhere else, in a comment, in CDATA or as text is no evidence; a testcase
# passes when it has no <failure>, <error> or <skipped> child (other children such as <system-out> are ignored, their
# text too); a document that isn't well-formed, or that declares a DOCTYPE or an entity, proves nothing. Each rejected
# case's twin (marked "passes") shows the reader isn't merely stricter than asked. And a <testcase> element outside
# `testsuites > testsuite` refuses the report ("misplaced:").
set -eu
. "$(dirname "$0")/harness.sh"

retry_setup xml-comment-only 'Mod.Suite|a()'
printf '%s\n    <!-- %s -->\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test's only <testcase> is in a comment: fails" rejected

retry_setup xml-comment-twin 'Mod.Suite|a()'
printf '%s\n%s\n    <!-- <testcase classname="Mod.Suite" name="a()" time="1"><failure message="x" /></testcase> -->\n%s\n' \
    "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a passing <testcase> and a failing one commented out: passes (a comment is ignored)" passed

retry_setup xml-cdata-only 'Mod.Suite|a()'
printf '%s\n    <system-out><![CDATA[%s]]></system-out>\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test's only <testcase> is CDATA text in the suite's <system-out>: fails" rejected

retry_setup xml-system-out-other 'Mod.Suite|a()' 'Mod|c()'
printf '%s\n    <testcase classname="Mod" name="c()" time="1">\n      <system-out><![CDATA[%s]]></system-out>\n    </testcase>\n%s\n' \
    "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a() only as CDATA text in c()'s <system-out>: fails" rejected

retry_setup xml-system-out-twin 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1">\n      <system-out><![CDATA[printed: <failure message="x" /> <testcase name="z()">]]></system-out>\n    </testcase>\n%s\n' \
    "$head" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a passing <testcase> whose <system-out> prints tag-shaped text: passes (text isn't an element)" passed

retry_setup xml-no-testsuite-end 'Mod.Suite|a()'
printf '%s\n%s\n</testsuites>\n' "$head" "$pass_a" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: no </testsuite>, but </testsuites> at the end: fails (malformed)" rejected

retry_setup xml-mismatched 'Mod.Suite|a()'
printf '%s\n%s\n  </testsuit>\n</testsuites>\n' "$head" "$pass_a" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a mismatched end tag (</testsuit>): fails (malformed)" rejected

retry_setup xml-unclosed 'Mod.Suite|a()'
printf '%s\n    <properties>\n%s\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: an element never closed (<properties>): fails (malformed)" rejected

retry_setup xml-two-roots 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites></testsuites>\n<testsuites>\n  <testsuite name="TestResults">\n%s\n%s\n' \
    "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: two root elements: fails (malformed)" rejected

retry_setup xml-garbage-after 'Mod.Suite|a()'
printf '%s\n%s\n%s\ngarbage</testsuites>\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: garbage after the root, the file still ending with </testsuites>: fails (malformed)" rejected

retry_setup xml-garbage-line 'Mod.Suite|a()'
printf '%s\n%s\n%s\ngarbage\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a garbage line after the root: fails (malformed)" rejected

retry_setup xml-raw-amp 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" note="R&D" />\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: an unescaped & in an attribute: fails (malformed)" rejected

retry_setup xml-escaped-amp 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" note="R&amp;D &lt;x&gt;" />\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: an escaped &amp; and &lt; in another attribute: passes" passed

retry_setup xml-raw-lt 'Mod.Suite|a()'
printf '%s\n    <testcase classname="Mod.Suite" name="a()" time="1" note="a<b" />\n%s\n' "$head" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: an unescaped < in an attribute: fails (malformed)" rejected

retry_setup xml-wrong-encoding 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-16"?>\n<testsuites>\n  <testsuite name="TestResults">\n%s\n%s\n' "$pass_a" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: declared UTF-16, written as 8-bit text: fails (malformed)" rejected

retry_setup xml-bad-utf8 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n  <testsuite name="Test\377Results">\n%s\n%s\n' "$pass_a" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a byte that isn't UTF-8 (0xFF) in a UTF-8 file: fails (malformed)" rejected
retry_setup xml-bad-utf8-c 'Mod.Suite|a()'
cp "$work/xml-bad-utf8/run2.xml" "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a byte that isn't UTF-8 (0xFF) in a UTF-8 file, in the C locale: fails (malformed)" rejected 1 LC_ALL=C

retry_setup xml-utf8-twin 'Mod.Suite|测试()'
xml 'pass:Mod.Suite|测试()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a test named in UTF-8 (测试()), passing: passes" passed

retry_setup xml-under-root 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n%s\n</testsuites>\n' "$pass_a" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the <testcase> right under <testsuites> (no <testsuite>): fails" rejected

retry_setup xml-in-properties 'Mod.Suite|a()'
printf '%s\n    <properties>\n  %s\n    </properties>\n%s\n' "$head" "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the <testcase> inside the suite's <properties>: fails" rejected

retry_setup xml-root-testsuite 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuite name="TestResults">\n%s\n</testsuite>\n' "$pass_a" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: a <testsuite> root without <testsuites>: fails" rejected

retry_setup xml-second-suite 'Mod.Suite|a()'
printf '%s\n%s\n  <testsuite name="More">\n%s\n%s\n' "$head" "  </testsuite>" "$pass_a" "$tail" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the <testcase> in a second <testsuite>: passes" passed

# Two passing entries for the same asked test are refused on their own (the duplicate check, without a <failure> to
# hide behind; review 2 of #9).
retry_setup xml-twice-passing 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test twice in the retry, both passing: fails" rejected

# A real <testcase> element anywhere but `testsuites > testsuite` makes the report not accepted, even beside a valid
# passing entry for the same test (review 2 of #9: a failing duplicate there was ignored). Real reports never have one
# elsewhere: Swift Testing's JUnit recorder (swift-testing 6.4.4, Event.JUnitXMLRecorder.swift) and SwiftPM's XCTest
# xUnit writer both write one flat <testsuite name="TestResults">, no nested <testsuite>, no <properties>, one
# <testcase> per test function (a parameterised test's cases are one entry, "param(n:)"). Each twin holds the same
# shape with the misplaced <testcase> commented out: the place isn't refused, the element is.
fail_a='<testcase classname="Mod.Suite" name="a()" time="1"><failure message="x" /></testcase>'
misplaced() {    # misplaced NAME DESCRIPTION FORMAT: FORMAT's %s is the failing a(), then (twin) that in a comment
    retry_setup "misplaced-$1" 'Mod.Suite|a()'
    printf "$3" "$fail_a" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
    retry_verdict "misplaced: a failing a() $2, next to a passing one: fails" rejected
    retry_setup "misplaced-$1-twin" 'Mod.Suite|a()'
    printf "$3" "<!-- $fail_a -->" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
    retry_verdict "misplaced: the same with that a() in a comment: passes" passed
}
misplaced properties "inside the suite's <properties>" \
    "$head\n    <properties>\n      <property name=\"x\" value=\"1\" />\n      %s\n    </properties>\n$pass_a\n$tail\n"
misplaced under-root "directly under <testsuites>" "$head\n$pass_a\n  </testsuite>\n  %s\n</testsuites>\n"
misplaced in-testcase "nested in the passing <testcase>" \
    "$head\n    <testcase classname=\"Mod.Suite\" name=\"a()\" time=\"1\">\n      %s\n    </testcase>\n$tail\n"
misplaced nested-suite "in a <testsuite> nested in the <testsuite>" \
    "$head\n    <testsuite name=\"Inner\">\n      %s\n    </testsuite>\n$pass_a\n$tail\n"
misplaced in-system-out "as an element in the suite's <system-out>" "$head\n$pass_a\n    <system-out>%s</system-out>\n$tail\n"
# Nested in another asked test's passing <testcase> (b() is asked too, so only the misplaced a() decides).
retry_setup misplaced-in-asked-testcase 'Mod.Suite|a()' 'Mod.Suite|b()'
printf "$head\n$pass_a\n    <testcase classname=\"Mod.Suite\" name=\"b()\" time=\"1\">%s</testcase>\n$tail\n" "$fail_a" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "misplaced: a failing a() nested in asked b()'s passing <testcase>: fails" rejected
retry_setup misplaced-in-asked-testcase-twin 'Mod.Suite|a()' 'Mod.Suite|b()'
printf "$head\n$pass_a\n    <testcase classname=\"Mod.Suite\" name=\"b()\" time=\"1\"><!-- %s --></testcase>\n$tail\n" "$fail_a" > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
retry_verdict "misplaced: the same with that a() in a comment: passes" passed

# A DOCTYPE (never written by SwiftPM) is rejected before anything in it is expanded: an entity must never turn into
# the test's name or its <testcase>, and entities nested to a billion characters must end fast (the macOS
# /usr/bin/python3 links expat 2.2.8, older than expat's own guard against this, 2.4.0).
retry_setup xml-entity-name 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE testsuites [ <!ENTITY fn "a()"> ]>\n<testsuites>\n  <testsuite name="TestResults">\n    <testcase classname="Mod.Suite" name="&fn;" time="1" />\n%s\n' \
    "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test's name from a DOCTYPE entity: fails" rejected

retry_setup xml-entity-element 'Mod.Suite|a()'
printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE testsuites [ <!ENTITY tc '"'"'%s'"'"'> ]>\n<testsuites>\n  <testsuite name="TestResults">\n    &tc;\n%s\n' \
    "$pass_a" "$tail" > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "xml: the test's <testcase> from a DOCTYPE entity: fails" rejected

# run_within SECONDS COMMAND…: runs the command in its own process group, killed whole (exit 124) after SECONDS.
run_within() {
    perl -e '$s = shift; $p = fork; if (!$p) { setpgrp(0, 0); exec @ARGV; exit 127 }
        $SIG{ALRM} = sub { kill "KILL", -$p; exit 124 }; alarm $s; waitpid($p, 0);
        exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' "$@"
}
retry_setup xml-laughs 'Mod.Suite|a()'
{
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE testsuites [\n  <!ENTITY l0 "lol">\n'
    for i in 1 2 3 4 5 6 7 8 9; do
        printf '  <!ENTITY l%s "' "$i"; for j in 1 2 3 4 5 6 7 8 9 10; do printf '&l%s;' $((i - 1)); done; printf '">\n'
    done
    printf ']>\n<testsuites>\n  <testsuite name="&l9;">\n%s\n%s\n' "$pass_a" "$tail"
} > "$FAKE/run2.xml"
echo 0 > "$FAKE/run2.rc"
within="run_within 20"
retry_verdict "xml: entities nested to a billion characters (\"billion laughs\"): fails within 20 seconds" rejected
within=""

finish
