#!/bin/sh
# Offline test of retry-failed-tests.sh, with a fake `swift` that prints fixed results (retry-failed-tests-test/
# harness.sh), one behaviour a file in retry-failed-tests-test/, each of which also runs alone:
#   runs-test.sh      a test that fails once then passes is run again alone and counts as passed; one that fails
#                     again, a build error, a crash, too many failures, a name `swift test list` doesn't know, a failure
#                     the results don't hold and an XCTest failure each keep the first run's failure
#   list-test.sh      `swift test list` is asked in the first run's build: its build path, configuration, triple…
#                     ("list:"), and given none of the run's own options
#   first-run-test.sh the tests run again are those an XML parse of the first run's report says failed, whatever its
#                     layout; one it refuses runs nothing again, as one with a <testcase> outside `testsuites >
#                     testsuite` does; without python3 the line scanner reads it ("first:")
#   gate-test.sh      the retry gate: a retried test counts as passed only when the second run's results hold its own
#                     <testcase> (classname and name), with no failure, error or skip, and nothing else ("gate:")
#   xml-test.sh       the results are read as XML, so a comment, CDATA, a malformed file or a DOCTYPE proves nothing
#                     ("xml:"); a <testcase> element outside `testsuites > testsuite` refuses the report ("misplaced:")
#   evidence-test.sh  a passing entry needs a finished time ("evidence:"); real reports of the toolchain are accepted
#                     or refused as they should be ("real:"); a suite whose totals say a test failed, had an error or
#                     was skipped, or whose tests total isn't the number of its tests, proves no pass ("totals:")
#   write-test.sh     a failed write is never a pass: the list of tests asked for lost or refused ("write:")
#   python-test.sh    without python3 on PATH a shell reader accepts the plain passing retry and refuses what python3
#                     would ("python:"); a python3 that crashes proves nothing; python-retry-test.sh: one that reads
#                     the first report and crashes reading the retry's proves nothing either
#   agree-test.sh     the first run's log and report name the same failed tests ("agree:"), and the report's suite
#                     totals agree with its tests ("first totals:"), or no retry clears the failure
#   skipped-test.sh   a skipped test, a <testcase> counted in its suite's skipped total and not its tests total (as Swift
#                     Testing counts it), leaves the first report readable; totals that still don't add up to its
#                     <testcase> children refuse it ("skipped:")
#   same-name-test.sh the log names a failed test without its suite, the results with it: a failed test whose name a
#                     test of another suite also has is taken from the results, run again alone and cleared when it
#                     passes; it stays failed only where they can't tell (one classname and name both failing and not
#                     failing, a missing or empty classname with a name another test has, a log and results that
#                     disagree on how many tests of the name failed) ("same name:")
#   outcomes-test.sh  a first report's failures and errors totals are, suite by suite, the number of <failure> and
#                     <error> children of its tests (Swift Testing counts each issue), or no retry clears its failure:
#                     an error or failure no entry holds isn't run again ("outcomes:")
#   issues-test.sh    the run's own issue count ("✘ Test run with … with 2 issues (including 1 warning)."), less its
#                     warnings and known issues, is the number of the report's <failure> and <error> elements, or no
#                     retry clears its failure: an issue recorded for a suite, or before a test started, is in no entry;
#                     a count that can't be read says nothing ("issues:")
#   two-bundles-test.sh  each test bundle's failed run has its own line: every one counts its issues and their sum is
#                     the report's, or nothing is run again; the limit is the whole run's, and the retry over two
#                     bundles, a <testsuite> each, is judged as one is ("two bundles:")
# Second pass: every test above except python-test.sh and python-retry-test.sh (about python3 itself) runs again with
# RETRY_TEST_NO_PYTHON=1 (harness.sh: a PATH without python3, lines tagged "[no python3]"). Without python3 a shell
# reader replaces it for both reports with the same checks: every case that keeps the first run's failure or refuses a
# retry with python3 does without it, and the plain cases are accepted (a strict subset reader: it may refuse an
# unusual valid form, never accept what python3 refuses).
# `make retry-test` (part of `make lint`) runs it.
set -u
here=$(cd "$(dirname "$0")" && pwd)
failed=""
for test in "$here"/retry-failed-tests-test/*-test.sh; do
    "$test" || failed="$failed ${test##*/}"
done
for test in gate xml evidence write list runs first-run agree same-name outcomes issues skipped two-bundles; do
    RETRY_TEST_NO_PYTHON=1 "$here/retry-failed-tests-test/$test-test.sh" || failed="$failed $test-test.sh(no python3)"
done
[ -z "$failed" ] || { echo "retry-failed-tests-test: failed:$failed"; exit 1; }
echo "retry-failed-tests-test: all passed"
