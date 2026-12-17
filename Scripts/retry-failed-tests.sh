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
#   - The second run takes the first one's arguments without its --filter, plus --skip-build, --no-parallel and a filter
#     of exactly these tests; its own per-test timeouts are the tests' own.
#   - The second run counts as passed only with its own passing result for each test: it exited 0, its results file is
#     whole (ends with </testsuites>), each test it was asked for has exactly one <testcase> there (the same decoded
#     classname and name, attributes in any order) with no <failure, <error or <skipped in it, and no other test is
#     there. Otherwise it's a real failure (the first run's status), and each test not proven is named with the reason.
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
# An attribute's value in a tag, its entities decoded (shared by both awk programs below).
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

# The first run's arguments without its --filter and --xunit-output, one per line, for the second run; its package path
# and its scratch path for `swift test list` (which looks for the built tests there: without the scratch path it finds
# none of a run that built somewhere else, and nothing is run again).
skip_next=0
package=""
scratch=""
prev=""
: > "$work/args"
for arg in "$@"; do
    case $prev in --package-path) package=$arg ;; --scratch-path) scratch=$arg ;; esac
    prev=$arg
    if [ "$skip_next" -eq 1 ]; then skip_next=0; continue; fi
    case $arg in
        --filter|--xunit-output) skip_next=1; continue ;;
        --filter=*|--xunit-output=*) continue ;;
        --package-path=*) package=${arg#--package-path=} ;;
        --scratch-path=*) scratch=${arg#--scratch-path=} ;;
    esac
    printf '%s\n' "$arg" >> "$work/args"
done

# Each failed test's id, as `swift test list` prints it, found there.
listed="$work/listed"
swift test list --skip-build ${package:+--package-path "$package"} ${scratch:+--scratch-path "$scratch"} > "$listed" \
    2>/dev/null || give_up "swift test list failed"

filter=""
: > "$work/ids"
: > "$work/asked.tsv"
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
# The gate: the second run proves each test passed only by its own result. Its exit status is 0; its results file is
# whole (its last line ends with </testsuites>); each asked test has exactly one <testcase> there (decoded classname
# and name, in any order of attributes), closed with no <failure, <error or <skipped in it; and no other test is there.
# Prints one line for each thing not proven and exits 1 when there is one.
second_xml="$work/second-swift-testing.xml"
: > "$work/unproven"
[ "$second" -eq 0 ] || echo "the retry exited with $second" >> "$work/unproven"
if [ -f "$second_xml" ]; then
    awk -F '\t' "$attr_fn"'
        # The line with every "…" value made "_…_" of the same length: its tags are found there, not in a test name.
        function mask(s,    out, n, fill) {
            out = ""
            while (match(s, /"[^"]*"/)) {
                fill = ""
                for (n = RLENGTH - 2; n > 0; n--) fill = fill "_"
                out = out substr(s, 1, RSTART - 1) "\"" fill "\""
                s = substr(s, RSTART + RLENGTH)
            }
            return out s
        }
        function shown(key,    p) { split(key, p, SUBSEP); return p[1] " " p[2] }
        function bad(key, what) { if (!(key in outcome)) outcome[key] = what }
        NR == FNR { asked[$1, $2] = $3; order[++n] = $1 SUBSEP $2; next }
        {
            line = $0
            m = mask(line)
            if (m ~ /[^ \t\r]/) last = m
            while (1) {
                if (cur == "") {
                    if (!match(m " ", "<testcase[ \t\r/>]")) break
                    m = substr(m, RSTART); line = substr(line, RSTART)
                    end = index(m, ">")
                    if (end == 0) { broken = 1; break }    # a tag over more than one line: not written by Swift Testing
                    key = attr(substr(line, 1, end), "classname") SUBSEP attr(substr(line, 1, end), "name")
                    count[key]++
                    if (!(key in asked) && !(key in extra)) { extra[key] = 1; extras[++nextra] = key }
                    if (substr(m, end - 1, 1) == "/") closed[key] = 1; else cur = key
                    m = substr(m, end + 1); line = substr(line, end + 1)
                    continue
                }
                # In an open <testcase>: the first of its failure, error, skip, end, or a next <testcase> (no end).
                first = 0; what = ""
                split("<failure <error <skipped </testcase> <testcase", tokens, " ")
                for (t = 1; t <= 5; t++) {
                    p = index(m, tokens[t])
                    if (p > 0 && (first == 0 || p < first)) { first = p; what = tokens[t] }
                }
                if (first == 0) break
                if (what == "<testcase") { bad(cur, "its <testcase> is not closed"); cur = ""; m = substr(m, first); line = substr(line, first); continue }
                if (what == "</testcase>") { closed[cur] = 1; cur = "" }
                else if (what == "<failure") bad(cur, "failed")
                else if (what == "<error") bad(cur, "had an error")
                else bad(cur, "was skipped")
                m = substr(m, first + length(what)); line = substr(line, first + length(what))
            }
        }
        END {
            if (cur != "") bad(cur, "its <testcase> is not closed")
            if (broken) print "a <testcase> tag in the results is not on one line"
            if (last !~ /<\/testsuites>[ \t\r]*$/) print "the results file is incomplete (it does not end with </testsuites>)"
            for (i = 1; i <= n; i++) {
                key = order[i]
                if (!(key in count)) print asked[key] ": not in the results"
                else if (count[key] > 1) print asked[key] ": in the results " count[key] " times"
                else if (key in outcome) print asked[key] ": " outcome[key]
                else if (!(key in closed)) print asked[key] ": its <testcase> is not closed"
            }
            for (i = 1; i <= nextra; i++) print "not asked for, but in the results: " shown(extras[i])
        }
    ' "$work/asked.tsv" "$second_xml" >> "$work/unproven" \
        || echo "the results could not be read" >> "$work/unproven"
else
    echo "the retry wrote no results file" >> "$work/unproven"
fi
if [ -s "$work/unproven" ]; then
    sed 's/^/retry-failed-tests:   /' "$work/unproven" >&2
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
