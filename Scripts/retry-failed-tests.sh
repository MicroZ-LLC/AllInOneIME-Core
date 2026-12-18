#!/bin/sh
# Runs `swift test …` (the command given), and when it fails on a few tests only, runs those again once, alone and one at
# a time: a test that then passes failed under load (a busy CI machine's timeouts: ProcessOutputTests, a child process
# past its limit, a panel's layout), not on the change. Each such test is named as a GitHub warning ("flaky: …") and
# added to $FLAKY_TESTS_FILE (and the job's summary on GitHub), so that it gets fixed rather than forgotten.
#   - Nothing is run again when the build fails, when the run didn't end (a crash: no results file, no "Test run with"
#     line), when more than $RETRY_LIMIT tests failed (default 5:
#     load's timeouts fail one or two; more is a real break, and a change that breaks tests only in parallel shouldn't pass), when the failed
#     tests the run printed ("✘ Test a() failed after …") aren't, by name, those its results hold (so a test with a
#     display name, @Test("…"), which the log names by it, is never run again), when a failed test's name is also that
#     of a test of another suite that didn't fail (the log names a test without its suite, so it can't say which one
#     failed), when the run's own count of its issues, less its warnings and known issues, isn't the number of
#     failures and errors its results hold (an issue of a suite, or one recorded before its test started, is in no
#     test's entry, and no retry runs it; python3 reads it: below), or when a failed test's name can't be found again
#     in `swift test list`. The first run's status is then the result.
#   - The tests are found in Swift Testing's xUnit results (--xunit-output): a test's suite (`classname`, the module then
#     its types, "AllInOneIMECoreTests.Outer.Inner") and its function (`name`, "test(_:)"), which `swift test list` names
#     "AllInOneIMECoreTests.Outer/Inner/test(_:)" ("AllInOneIMECoreTests.test()" outside a type). A run with an XCTest
#     failure (none in this repository) isn't run again. The results are read as XML, as the retry's are (python3's
#     expat, from PATH; a report that isn't well-formed, declares a DOCTYPE or an entity, or has a <testcase> element
#     anywhere but in a <testsuite> child of the root <testsuites>, or a <testsuite> whose tests and skipped totals,
#     added, aren't the number of its own <testcase> children, or whose failures or errors total isn't the number of
#     <failure> or <error> children of those (Swift Testing counts each issue of a test that started), or whose tests'
#     <failure> and <error> children, all its suites', aren't the issues of the log's one "✘ Test run with … with 4
#     issues (including 1 warning and 1 known issue)." line less those two kinds, runs nothing again: a retry clears
#     only the failures the report names): a test failed when its <testcase> has a <failure> or <error> child; text,
#     CDATA and comments are no evidence. Without python3 a line scanner reads them (a line with "<testcase " opens a
#     test, a later "<failure" or "<error" marks it failed), and the retry is then never accepted (below).
#   - `swift test list --skip-build` looks for the built tests where its options say, so it is asked in the first run's
#     build: it takes the first run's arguments (after `swift test`) without the run's own options, --filter, --skip,
#     --xunit-output, --parallel/--no-parallel and --num-workers (either form, "--opt V" or "--opt=V", with its value),
#     which choose which tests run, where a report goes and how a run runs, not where the build is. The options that
#     choose the build (--package-path, --scratch-path or its old name --build-path, -c/--configuration, --triple,
#     --swift-sdk, --build-system, in whatever form given) reach it: without them it finds none of the tests of a run
#     built elsewhere, and nothing is run again.
#   - The second run takes the first one's arguments without its --filter, plus --skip-build, --no-parallel and a filter
#     of exactly these tests; its own per-test timeouts are the tests' own.
#   - The second run counts as passed only with its own passing result for each test: it exited 0, and its results file
#     is read as XML (python3's expat, from PATH: without python3 nothing is accepted) and is well-formed, with no
#     DOCTYPE or entity declaration; every <testcase> element in it is a child of a <testsuite> child of the root
#     <testsuites> (one anywhere else, nested or misplaced, refuses the whole file); each test it was asked for is
#     exactly one of them (the same decoded classname and name), finished (a `time` attribute that is a number,
#     "0.0" or "9.4125e-05": Swift Testing writes it only when the test reached its end), with no <failure>, <error>
#     or <skipped> child, and no other test is there (text, comments and CDATA are no evidence); and no <testsuite>
#     says a test didn't pass: its failures, errors and skipped totals (Swift Testing writes all three on each) are 0
#     and its tests total is the number of its own <testcase> children (suite by suite, not summed), where they are
#     there (one left out says nothing; one that isn't a count, digits only, proves no pass either).
#     Otherwise it's a real failure (the first run's status), and each thing not proven is named with the reason. The
#     verdict is held in a variable that only these checks' own exit statuses set: no written file decides it, so a
#     lost write can't make a pass. A list in its work folder that can't be written at all ends it before the retry,
#     with the first run's status.
#   - Known limit: a test that cancels itself (Test.cancel(…)) is in the results as a plain passing entry, so it would
#     count as passed; no test in this repository calls it.
# Usage: retry-failed-tests.sh swift test [--package-path P] [--filter F] [--skip S] …
set -u
limit=${RETRY_LIMIT:-5}
work=$(mktemp -d "${TMPDIR:-/tmp}/allinoneime-retry.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Runs a command, its output shown as it comes and kept in the file $1. Through a FIFO, not a pipe into `tee`: a pipe
# ends when every process holding it does, so a test's child left running (a `sleep 60` a timeout gave up on) kept the
# run waiting; here what's printed after the command ends has a moment to arrive, then the copy stops.
run_logged() {
    log=$1
    shift
    fifo="$work/output"
    rm -f "$fifo"
    mkfifo "$fifo" || return 1
    tee "$log" < "$fifo" &
    copier=$!
    "$@" > "$fifo" 2>&1
    code=$?
    waited=0
    while kill -0 "$copier" 2>/dev/null && [ "$waited" -lt 20 ]; do sleep 0.1; waited=$((waited + 1)); done
    kill "$copier" 2>/dev/null
    wait "$copier" 2>/dev/null
    rm -f "$fifo"
    return "$code"
}

# The first run.
status=0
run_logged "$work/first.log" "$@" --xunit-output "$work/first.xml" || status=$?
[ "$status" -eq 0 ] && exit 0

results="$work/first-swift-testing.xml"
give_up() { echo "retry-failed-tests: not run again: $1" >&2; exit "$status"; }
[ -s "$results" ] || give_up "no Swift Testing results (the build failed, or the run didn't end)"
grep -q "Test run with .* failed" "$work/first.log" || give_up "the run didn't end"
# XCTest's failures aren't in Swift Testing's results: one ("Executed 3 tests, with 1 failure") fails the run as it was.
grep -Eq "Executed [0-9]+ tests?, with [1-9][0-9]* failures?" "$work/first.log" && give_up "an XCTest test failed"

# xml_reader ARG… <<'PY' …: python3 (from PATH, isolated) runs the reader given on stdin with the arguments ARG…, after
# the part both readers (the first run's, the retry's) share: say(text) names a problem on stderr, and
# read_xml(file, start, end, path) reads the file through expat, calling start(name, attrs) and end(name) for each
# element (path: the open elements, kept by the handlers), or names why it can't and exits 1: it isn't well-formed XML
# (a file cut off, or with anything after its root), it declares a DOCTYPE or an entity (refused before anything is
# expanded: the macOS /usr/bin/python3 links an expat older than its own guard against nested entities), it has a
# <testcase> element anywhere but in a <testsuite> child of the root <testsuites> (under the root, in <properties> or
# <system-out>, in a nested suite or test: unseen by one reader's checks, or a test only one of them takes, so both
# refuse the whole report; real reports never have one there), or a handler raised Refused. Any other end of the
# reader (an exception, a crash) is non-zero too: the exit status is python3's.
xml_reader() { xml_program | python3 -I - "$@"; }
xml_program() {    # what xml_reader runs: the part shared, then the reader (this function's stdin)
    cat <<'PY'
import sys
from xml.parsers import expat

def say(text):
    print("retry-failed-tests:   " + text, file=sys.stderr)

class Refused(Exception):
    pass

def refuse(*_):
    raise Refused("it declares a DOCTYPE or an entity")

def read_xml(file, start, end, path):
    def placed(name, attrs):
        if name == "testcase" and path != ["testsuites", "testsuite"]:
            raise Refused("a <testcase> in <%s>" % "> <".join(path) if path else "a <testcase> as the root")
        start(name, attrs)

    parser = expat.ParserCreate()
    parser.StartElementHandler = placed
    parser.EndElementHandler = end
    parser.StartDoctypeDeclHandler = refuse
    parser.EntityDeclHandler = refuse
    try:
        with open(file, "rb") as f:
            parser.ParseFile(f)    # ends with a final parse: a file cut off, or with anything after the root, raises
        if path:
            raise Refused("it ends inside <%s>" % path[-1])
    except (expat.ExpatError, Refused, ValueError) as error:
        say("the results file is incomplete or not well-formed XML (%s)" % error)
        sys.exit(1)
PY
    cat
}

# The failed tests: "classname<TAB>name", once each.
if command -v python3 > /dev/null 2>&1; then
    # The reader (argv: the results file, the first run's log) prints them as an XML parse of the results says,
    # reading a test's result as the retry's reader does (below): a test failed when its <testcase> has a <failure> or
    # <error> child; its classname and name are those attributes' values, decoded. Text, CDATA, comments and other
    # attributes' values are no evidence of a test or of a failure, nor is a <failure> further down. A report it can't
    # read (see xml_reader: a <testcase> anywhere but in a <testsuite> child of the root <testsuites> refuses the whole
    # report, as the retry's reader does, since the log's check reads only the names of those that failed, not their
    # suites), one with a <testsuite> whose tests and skipped totals, added, aren't the number of its own <testcase>
    # children (a skipped test is in the second only) or whose failures or errors total isn't the number of <failure>
    # or <error> children of those (one it counts that no test holds would be cleared by no retry), one whose
    # <failure> and <error> elements aren't the issues the log's run counts (less its warnings and known issues), a
    # failed test whose classname or name holds a tab or a line break (it couldn't be one line of the list), or a
    # failed test whose name a <testcase> of another suite has without failing, says nothing: nothing is run again.
    xml_reader "$results" "$work/first.log" > "$work/failed.tsv" <<'PY' || give_up "the first run's results couldn't be read as XML, or don't say which tests failed"
import re

path = []      # the open elements, the root first
tests = []     # for each of them, the test it is when it's a <testcase> (only in its place: xml_reader), else None
failed = []    # the failed tests, (classname, name), once each, in the order found
cases = []     # each <testcase>, in the order found: [its test, whether it has a <failure> or <error> child]
suites = []    # the open <testsuite> elements: [its name, its tests and skipped totals (None: left out), its <testcase>
               # children, {"failure"/"error": [its failures/errors total (None: left out), its tests' such children]}]
issues = 0     # the <failure> and <error> children of its <testcase> elements, all suites'
COUNT = re.compile(r"[0-9]+\Z")    # a suite's total, as the retry's reader takes it (below); not int(): it takes " 1"

def start(name, attrs):
    global issues
    test = None
    if name == "testcase":
        test = (attrs.get("classname", ""), attrs.get("name", ""))
        suites[-1][3] += 1    # in a <testsuite> child of the root, the one open (xml_reader refuses it elsewhere)
        cases.append([test, False])
    elif name in ("failure", "error") and tests and tests[-1] is not None:
        cases[-1][1] = True   # its parent, the <testcase> open (one is never in another: xml_reader)
        suites[-1][4][name][1] += 1    # that <testcase>'s suite, the one open
        issues += 1
        if tests[-1] not in failed:
            failed.append(tests[-1])
    elif name == "testsuite":
        suites.append([attrs.get("name", ""), attrs.get("tests"), attrs.get("skipped"), 0,
                       {"failure": [attrs.get("failures"), 0], "error": [attrs.get("errors"), 0]}])
    path.append(name)
    tests.append(test)

def end(name):
    path.pop()
    tests.pop()
    if name == "testsuite":
        # Its tests and skipped totals: Swift Testing counts a test that ran in the first and a skipped one in the
        # second, and holds a <testcase> for each. Added, they are the number of its own <testcase> children (suite by
        # suite, not summed), or the report contradicts itself (a test it counts is not in it, or one it holds is not
        # counted). A tests total left out says nothing; a skipped total left out is 0. Each is a count, digits only.
        # Its failures and errors totals: Swift Testing counts each issue recorded under a test that started (a test
        # with two has two <failure>; a known issue none; one of a suite, or before its test started, is in no total:
        # the run's count, below) and writes no <error> (errors="0"). Each, on its own, is the number of <failure>
        # (<error>) children of its own <testcase> children, or it counts what went wrong where no test holds it, and
        # no retry runs it. One left out says nothing.
        suite, total, skipped, held, outcomes = suites.pop()
        if total is not None and not (COUNT.match(total) and (skipped is None or COUNT.match(skipped))
                                      and int(total) + int(skipped or "0") == held):
            raise Refused('the suite "%s" says tests="%s"%s and holds %d <testcase>: it contradicts itself'
                          % (suite, total, ' skipped="%s"' % skipped if skipped is not None else "", held))
        for child, (said, found) in outcomes.items():
            if said is not None and not (COUNT.match(said) and int(said) == found):
                raise Refused('the suite "%s" says %ss="%s" and its tests hold %d <%s>: it contradicts itself'
                              % (suite, child, said, found, child))

read_xml(sys.argv[1], start, end, path)
# The run's own count of its issues, on the line that ends a failed run ("✘ Test run with 3 tests in 1 suite failed
# after 0.1 seconds with 4 issues (including 1 warning and 1 known issue)."): every issue, also one recorded for a suite
# or before its test started (a suite trait's, an arguments' or an .enabled(if:) condition's error), which no
# <testcase> holds. Less its warnings and known issues (no <failure> either), it is the number of the report's <failure>
# and <error> (all its suites'), or something failed that no retry runs. Only that line counts (a test's and a suite's
# have counts of their own). SwiftPM runs each test target on its own, each run ending with its line (a passed one's
# "✔ …" or "━ …" has no issue that fails), and puts their results in one report: the one failed run's line is read;
# none, two (two failed runs, even with the same count), or one whose count isn't digits or names another kind of
# issue, says nothing.
RUN = re.compile(r"✘ Test run with .* failed after .* with ([0-9]+) issues?"
                 r"(?: \(including ([0-9]+) warnings?\)| \(including ([0-9]+) known issues?\)"
                 r"| \(including ([0-9]+) warnings? and ([0-9]+) known issues?\))?\.")
with open(sys.argv[2], encoding="utf-8", errors="replace") as f:
    ends = [line.rstrip("\n") for line in f if line.startswith("✘ Test run with ")]
said = RUN.fullmatch(ends[0]) if len(ends) == 1 else None
if said is None:
    say('the log has %d "✘ Test run with" lines, not one that counts its issues: %s' % (len(ends), " / ".join(ends)))
    sys.exit(1)
count, *kinds = (int(n or "0") for n in said.groups())
if count - sum(kinds) != issues:
    say("the run had %d issues that fail (%s), its results hold %d <failure> and <error>: one no test holds (a suite's,"
        " or before its test started) is run again by no retry" % (count - sum(kinds), ends[0], issues))
    sys.exit(1)
# The log names a failed test by its name alone, not its suite: a failed test whose name a <testcase> of another suite
# has without failing (passing, or skipped) leaves it unknown which of them the log says failed, and that one passing
# alone would clear the other's failure. Names are compared exactly. Tests of one name that all failed are all run
# again (the log names each).
not_failed = set(test for test, failing in cases if not failing)
for suite, test in failed:
    if any(c in suite + test for c in "\t\r\n"):
        say("a failed test's classname or name holds a tab or a line break: %r %r" % (suite, test))
        sys.exit(1)
    same = sorted(other for other, name in not_failed if name == test and other != suite)
    if same:
        say("%s %s failed, and a test of the same name in %s didn't: the log names a failed test without its suite"
            % (suite, test, ", ".join(same)))
        sys.exit(1)
    sys.stdout.buffer.write((suite + "\t" + test + "\n").encode("utf-8"))
PY
else
    # Without python3, a line scanner (the retry is then never accepted: below): a line with "<testcase " opens a test,
    # named by its classname and name on that line, and a later line with "<failure" or "<error" marks it failed.
    # An attribute's value in a tag, its entities decoded.
    attr_fn='
        function attr(line, key,    s) {
            # " name=" and not the end of " classname=".
            if (!match(line, " " key "=\"[^\"]*\"")) return ""
            s = substr(line, RSTART + length(key) + 3, RLENGTH - length(key) - 4)
            gsub(/&quot;/, "\"", s); gsub(/&apos;/, "\047", s); gsub(/&lt;/, "<", s); gsub(/&gt;/, ">", s); gsub(/&amp;/, "\\&", s)
            return s
        }'
    awk "$attr_fn"'
        /<testcase / { suite = attr($0, "classname"); test = attr($0, "name"); open = ($0 !~ /\/>[[:space:]]*$/); next }
        /<failure/ || /<error/ { if (open && !((suite, test) in seen)) { seen[suite, test] = 1; print suite "\t" test } }
        /<\/testcase>/ { open = 0 }
    ' "$results" > "$work/failed.tsv"
fi
count=$(wc -l < "$work/failed.tsv" | tr -d ' ')
[ "$count" -gt 0 ] || give_up "no failed test in the results"
[ "$count" -le "$limit" ] || give_up "$count tests failed (more than $limit)"
# Every failure the run printed is one of these: as many tests ("✘ Test a() failed after …", "✘ Test b(_:) with 2 test
# cases failed after …") as in the results, or something else failed the run too.
printed=$(grep -E '^✘ Test .*failed after' "$work/first.log" | grep -vc '^✘ Test run with') || true
[ "${printed:-0}" -eq "$count" ] || give_up "the run printed ${printed:-0} failed tests, its results $count"
# And they are the same tests: the names the log prints ("b(_:)" of "b(_:) with 2 test cases") are the names in the
# results, as many times each, or the results don't say which test failed (a log saying a() failed and a report
# saying c() did would run c() again, and c() passing would clear a()'s failure). A test with a display name
# (@Test("…")) is printed by it, not by its function's name, so it never matches: such a test is never run again.
printed_names=$(grep -E '^✘ Test .*failed after' "$work/first.log" | grep -v '^✘ Test run with' \
    | LC_ALL=C sed -e 's/^✘ Test \(.*\) failed after.*$/\1/' -e 's/ with [0-9][0-9]* test cases\{0,1\}$//' | LC_ALL=C sort)
reported_names=$(cut -f2 "$work/failed.tsv" | LC_ALL=C sort)
[ -n "$printed_names" ] && [ "$printed_names" = "$reported_names" ] \
    || give_up "the run printed other failed tests than its results name (printed: $(printf '%s\n' "$printed_names" \
        | paste -sd ' ' -); in its results: $(printf '%s\n' "$reported_names" | paste -sd ' ' -))"

# The first run's arguments without its --filter and --xunit-output, one per line, for the second run.
skip_next=0
# Each list is started with a plain command, never `: >`: a POSIX shell exits on a special built-in's failed
# redirection (status 1 on macOS's sh, 2 on dash, and no word), where this gives up with the first run's status.
printf '' > "$work/args" || give_up "can't write $work/args"
for arg in "$@"; do
    if [ "$skip_next" -eq 1 ]; then skip_next=0; continue; fi
    case $arg in
        --filter|--xunit-output) skip_next=1; continue ;;
        --filter=*|--xunit-output=*) continue ;;
    esac
    printf '%s\n' "$arg" >> "$work/args"
done

# Each failed test's id, as `swift test list` prints it, found there. The list is asked in the first run's build:
# list_tests ARG… (the first run's, `swift test …`) runs it with them, past `swift test` and without the run's own
# options (in the header), each with its value.
list_tests() {
    shift 2    # swift test
    value=0    # 1: this argument is the value of an option left out
    for arg in "$@"; do    # each taken off the front and, when kept, put back at the end
        shift
        if [ "$value" -eq 1 ]; then value=0; continue; fi
        case $arg in
            --filter|--skip|--xunit-output|--num-workers) value=1; continue ;;
            --filter=*|--skip=*|--xunit-output=*|--num-workers=*|--parallel|--no-parallel) continue ;;
        esac
        set -- "$@" "$arg"
    done
    swift test list --skip-build "$@"
}
listed="$work/listed"
list_tests "$@" > "$listed" 2>/dev/null || give_up "swift test list failed"

filter=""
printf '' > "$work/ids" || give_up "can't write $work/ids"
printf '' > "$work/asked.tsv" || give_up "can't write $work/asked.tsv"
while IFS="$(printf '\t')" read -r suite test; do
    module=${suite%%.*}
    if [ "$module" = "$suite" ]; then id="$module.$test"; else id="$module.$(printf '%s' "${suite#*.}" | tr . /)/$test"; fi
    grep -Fxq "$id" "$listed" || give_up "\"$id\" (from $suite $test) isn't in swift test list"
    printf '%s\n' "$id" >> "$work/ids"
    printf '%s\t%s\t%s\n' "$suite" "$test" "$id" >> "$work/asked.tsv"
    escaped=$(printf '%s' "$id" | sed 's/[][\\.*^$+?(){}|]/\\&/g')
    filter="${filter:+$filter|}^$escaped"
done < "$work/failed.tsv"

echo
echo "retry-failed-tests: $count failed; running them again, alone and one at a time:"
sed 's/^/  /' "$work/ids"
# The second run: the first's arguments (one per line in $work/args) without its filter, plus this one.
set --
while IFS= read -r arg; do set -- "$@" "$arg"; done < "$work/args"
second=0
run_logged "$work/second.log" "$@" --skip-build --no-parallel --filter "$filter" --xunit-output "$work/second.xml" || second=$?
# The gate: the second run proves each test passed only by its own result. The verdict is this variable, cleared by
# each check that fails; diagnostics go straight to stderr, and nothing written to a file decides anything (a lost
# write can only leave the verdict cleared, never set it). The checks: the retry exited 0; it wrote its results file;
# python3 is on PATH; and the reader below exits 0.
second_xml="$work/second-swift-testing.xml"
proven=1
say() { echo "retry-failed-tests:   $1" >&2; }
[ "$second" -eq 0 ] || { say "the retry exited with $second"; proven=0; }
if [ ! -f "$second_xml" ]; then
    say "the retry wrote no results file"; proven=0
elif ! command -v python3 > /dev/null 2>&1; then
    say "python3 is needed to read the retry's results as XML, and there is none on PATH: nothing is accepted"; proven=0
else
    # The reader (argv: the asked tests "classname<TAB>name<TAB>id", how many there must be, the results file) exits 0
    # only when the file is well-formed XML without a DOCTYPE or entity declaration (see xml_reader), every <testcase>
    # is a child of a <testsuite> child of the root <testsuites>, and each asked test is exactly one of them, with a
    # finished time, no <failure>, <error> or <skipped> child, and no other test is there, and no <testsuite> has a
    # failures, errors or skipped total other than 0, or a tests total other than its own number of <testcase>
    # children. Any other end (an exception, a crash) is non-zero.
    xml_reader "$work/asked.tsv" "$count" "$second_xml" <<'PY' || proven=0
import re

asked, order = {}, []
with open(sys.argv[1], encoding="utf-8") as f:
    for line in f:
        suite, test, ident = line.rstrip("\n").split("\t")
        if (suite, test) not in asked:
            order.append((suite, test))
        asked[(suite, test)] = ident
if len(order) != int(sys.argv[2]):    # the list of asked tests was not written whole
    say("the list of tests asked for holds %d, not %s" % (len(order), sys.argv[2]))
    sys.exit(1)

path = []         # the open elements, the root first
count = {}        # (classname, name) -> how many <testcase> elements
outcome = {}      # (classname, name) -> its first failure, error or skip
extra = []        # tests not asked for, in the order found
current = None    # the <testcase> open now, when it counts
marks = {"failure": "failed", "error": "had an error", "skipped": "was skipped"}
unfinished = set()  # (classname, name) of a <testcase> without a finished time
totals = []       # what a <testsuite>'s totals say against a pass, in the order found
suites = []       # the open <testsuite> elements: [its name, its tests total (None: left out), its <testcase> children]
# A finished test's time: Swift's Double description ("0.000207583", "9.4125e-05", "0.0"). Not float(): it takes
# "nan", "inf", "1_0" and spaces. Swift Testing writes `time` only when the test reached its end.
TIME = re.compile(r"[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\Z")
COUNT = re.compile(r"[0-9]+\Z")    # a suite's total, as Swift Testing writes it ("0"); not int(): it takes " 1", "+0"

def start(name, attrs):
    global current
    if name == "testcase":    # in a <testsuite> child of the root, the one open (xml_reader refuses it elsewhere)
        current = (attrs.get("classname", ""), attrs.get("name", ""))
        count[current] = count.get(current, 0) + 1
        suites[-1][2] += 1
        if not TIME.match(attrs.get("time", "")):
            unfinished.add(current)
        if current not in asked and current not in extra:
            extra.append(current)
    elif name in marks and current is not None and len(path) == 3:
        outcome.setdefault(current, marks[name])
    elif name == "testsuite":
        # Its totals are the report's own word on its tests, even where no <testcase> has a <failure>, <error> or
        # <skipped> child: one above 0 says a test didn't pass. Its tests total is checked at its end, against its own
        # <testcase> children: a test it counts and doesn't hold is unseen. A total left out says nothing.
        for key in ("failures", "errors", "skipped", "tests"):
            value = attrs.get(key)
            if value is None:
                continue
            if not COUNT.match(value):
                totals.append('the suite "%s" has %s="%s", not a count' % (attrs.get("name", ""), key, value))
            elif key != "tests" and int(value) != 0:
                totals.append('the suite "%s" says %s="%s": a test in it didn\'t pass'
                              % (attrs.get("name", ""), key, value))
        suites.append([attrs.get("name", ""), attrs.get("tests"), 0])
    path.append(name)

def end(name):
    global current
    path.pop()
    if len(path) == 2:
        current = None
    if name == "testsuite":
        suite, tests, held = suites.pop()
        if tests is not None and COUNT.match(tests) and int(tests) != held:
            totals.append('the suite "%s" says tests="%s" and holds %d <testcase>: it contradicts itself'
                          % (suite, tests, held))

read_xml(sys.argv[3], start, end, path)

ok = True
for text in totals:
    say(text)
    ok = False
for key in order:
    if key not in count:
        say("%s: not in the results" % asked[key])
    elif count[key] > 1:
        say("%s: in the results %d times" % (asked[key], count[key]))
    elif key in outcome:
        say("%s: %s" % (asked[key], outcome[key]))
    elif key in unfinished:
        say("%s: no finished time in the results" % asked[key])
    else:
        continue
    ok = False
for key in extra:
    say("not asked for, but in the results: %s %s" % key)
    ok = False
sys.exit(0 if ok else 1)
PY
fi
if [ "$proven" -ne 1 ]; then
    echo "retry-failed-tests: the retry didn't show all $count passing: a real failure" >&2
    exit "$status"
fi
while IFS= read -r id; do
    echo "::warning title=Flaky test::flaky: $id failed under load, passed alone"
    [ -n "${FLAKY_TESTS_FILE:-}" ] && printf '%s\n' "$id" >> "$FLAKY_TESTS_FILE"
    [ -n "${GITHUB_STEP_SUMMARY:-}" ] && printf -- '- flaky: `%s` failed under load, passed alone\n' "$id" >> "$GITHUB_STEP_SUMMARY"
done < "$work/ids"
echo "retry-failed-tests: all $count passed alone; counted as passed (named above as flaky)"
exit 0
