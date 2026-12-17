#!/bin/sh
# Runs `swift test …` (the command given), and when it fails on a few tests only, runs those again once, alone and one at
# a time: a test that then passes failed under load (a busy CI machine's timeouts: ProcessOutputTests, a child process
# past its limit, a panel's layout), not on the change. Each such test is named as a GitHub warning ("flaky: …") and
# added to $FLAKY_TESTS_FILE (and the job's summary on GitHub), so that it gets fixed rather than forgotten.
#   - Nothing is run again when the build fails, when the run didn't end (a crash: no results file, no "Test run with"
#     line), when more than $RETRY_LIMIT tests failed (default 5:
#     load's timeouts fail one or two; more is a real break, and a change that breaks tests only in parallel shouldn't pass), or when a failed test's name
#     can't be found again in `swift test list`. The first run's status is then the result.
#   - The tests are found in Swift Testing's xUnit results (--xunit-output): a test's suite (`classname`, the module then
#     its types, "AllInOneIMECoreTests.Outer.Inner") and its function (`name`, "test(_:)"), which `swift test list` names
#     "AllInOneIMECoreTests.Outer/Inner/test(_:)" ("AllInOneIMECoreTests.test()" outside a type). A run with an XCTest
#     failure (none in this repository) isn't run again.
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
#     where they are there (one left out says nothing; one that isn't a count, digits only, proves no pass either).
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

# The failed tests: "classname<TAB>name", once each.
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
count=$(wc -l < "$work/failed.tsv" | tr -d ' ')
[ "$count" -gt 0 ] || give_up "no failed test in the results"
[ "$count" -le "$limit" ] || give_up "$count tests failed (more than $limit)"
# Every failure the run printed is one of these: as many tests ("✘ Test a() failed after …", "✘ Test b(_:) with 2 test
# cases failed after …") as in the results, or something else failed the run too.
printed=$(grep -E '^✘ Test .*failed after' "$work/first.log" | grep -vc '^✘ Test run with') || true
[ "${printed:-0}" -eq "$count" ] || give_up "the run printed ${printed:-0} failed tests, its results $count"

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
    # only when the file is well-formed XML without a DOCTYPE or entity declaration (refused before anything is
    # expanded: the macOS /usr/bin/python3 links an expat older than its own guard against nested entities), every
    # <testcase> is a child of a <testsuite> child of the root <testsuites>, and each asked test is exactly one of them,
    # with a finished time, no <failure>, <error> or <skipped> child, and no other test is there, and no <testsuite>
    # has a failures, errors or skipped total other than 0. Any other end (an exception, a crash) is non-zero.
    python3 -I - "$work/asked.tsv" "$count" "$second_xml" <<'PY' || proven=0
import re
import sys
from xml.parsers import expat

def say(text):
    print("retry-failed-tests:   " + text, file=sys.stderr)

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

class Refused(Exception):
    pass

def refuse(*_):
    raise Refused("it declares a DOCTYPE or an entity")

path = []         # the open elements, the root first
count = {}        # (classname, name) -> how many <testcase> elements
outcome = {}      # (classname, name) -> its first failure, error or skip
extra = []        # tests not asked for, in the order found
current = None    # the <testcase> open now, when it counts
marks = {"failure": "failed", "error": "had an error", "skipped": "was skipped"}
unfinished = set()  # (classname, name) of a <testcase> without a finished time
totals = []       # what a <testsuite>'s totals say against a pass, in the order found
# A finished test's time: Swift's Double description ("0.000207583", "9.4125e-05", "0.0"). Not float(): it takes
# "nan", "inf", "1_0" and spaces. Swift Testing writes `time` only when the test reached its end.
TIME = re.compile(r"[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\Z")
COUNT = re.compile(r"[0-9]+\Z")    # a suite's total, as Swift Testing writes it ("0"); not int(): it takes " 1", "+0"

def start(name, attrs):
    global current
    if name == "testcase" and path != ["testsuites", "testsuite"]:
        # Anywhere else (under the root, in <properties> or <system-out>, in a nested suite or test) it would be
        # unseen by the checks below: the whole report is refused.
        raise Refused("a <testcase> in <%s>" % "> <".join(path) if path else "a <testcase> as the root")
    if name == "testcase":
        current = (attrs.get("classname", ""), attrs.get("name", ""))
        count[current] = count.get(current, 0) + 1
        if not TIME.match(attrs.get("time", "")):
            unfinished.add(current)
        if current not in asked and current not in extra:
            extra.append(current)
    elif name in marks and current is not None and len(path) == 3:
        outcome.setdefault(current, marks[name])
    elif name == "testsuite":
        # Its totals are the report's own word on its tests, even where no <testcase> has a <failure>, <error> or
        # <skipped> child: one above 0 says a test didn't pass. A total left out says nothing.
        for key in ("failures", "errors", "skipped"):
            value = attrs.get(key)
            if value is None:
                continue
            if not COUNT.match(value):
                totals.append('the suite "%s" has %s="%s", not a count' % (attrs.get("name", ""), key, value))
            elif int(value) != 0:
                totals.append('the suite "%s" says %s="%s": a test in it didn\'t pass'
                              % (attrs.get("name", ""), key, value))
    path.append(name)

def end(name):
    global current
    path.pop()
    if len(path) == 2:
        current = None

parser = expat.ParserCreate()
parser.StartElementHandler = start
parser.EndElementHandler = end
parser.StartDoctypeDeclHandler = refuse
parser.EntityDeclHandler = refuse
try:
    with open(sys.argv[3], "rb") as f:
        parser.ParseFile(f)    # ends with a final parse: a file cut off, or with anything after the root, raises
    if path:
        raise Refused("it ends inside <%s>" % path[-1])
except (expat.ExpatError, Refused, ValueError) as error:
    say("the results file is incomplete or not well-formed XML (%s)" % error)
    sys.exit(1)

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
