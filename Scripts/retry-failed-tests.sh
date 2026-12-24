#!/bin/sh
# Runs `swift test …` (the command given), and when it fails on a few tests only, runs those again once, alone and one at
# a time: a test that then passes failed under load (a busy CI machine's timeouts: ProcessOutputTests, a child process
# past its limit, a panel's layout), not on the change. Each such test is named as a GitHub warning ("flaky: …") and
# added to $FLAKY_TESTS_FILE (and the job's summary on GitHub), so that it gets fixed rather than forgotten.
#   - Nothing is run again when the build fails, when the run didn't end (a crash: no results file, no "Test run with"
#     line), when more than $RETRY_LIMIT tests failed (default 5:
#     load's timeouts fail one or two; more is a real break, and a change that breaks tests only in parallel shouldn't pass), when the failed
#     tests the run printed ("✘ Test a() failed after …") aren't, by name, those its results hold (so a test with a
#     display name, @Test("…"), which the log names by it, is never run again), when a failed test has no
#     classname, or its classname and name are also those of a test that didn't fail (the results can't say which
#     one failed; the log names a test without its suite, so the suite is taken from the results), when the run's own
#     count of its issues, less its warnings and known issues (added over the test targets that failed, each of which
#     ends with its own count), isn't the number of failures and errors its results hold (an issue of a suite, or one
#     recorded before its test started, is in no test's entry, and no retry runs it; python3 reads it: below), or when a failed test's name can't be found again
#     in `swift test list`. The first run's status is then the result.
#   - The tests are found in Swift Testing's xUnit results (--xunit-output): a test's suite (`classname`, the module then
#     its types, "AllInOneIMECoreTests.Outer.Inner") and its function (`name`, "test(_:)"), which `swift test list` names
#     "AllInOneIMECoreTests.Outer/Inner/test(_:)" ("AllInOneIMECoreTests.test()" outside a type). A run with an XCTest
#     failure (none in this repository) isn't run again. The results are read as XML, as the retry's are (python3's
#     expat, from PATH, or without python3 a shell reader, below; a report that isn't well-formed, declares a DOCTYPE or an entity, or has a <testcase> element
#     anywhere but in a <testsuite> child of the root <testsuites>, or a <testsuite> whose tests and skipped totals,
#     added, aren't the number of its own <testcase> children, or whose failures or errors total isn't the number of
#     <failure> or <error> children of those (Swift Testing counts each issue of a test that started), or whose tests'
#     <failure> and <error> children, all its suites', aren't the issues of the log's "✘ Test run with … with 4
#     issues (including 1 warning and 1 known issue)." lines (one for each test target that failed), added, less those
#     two kinds, runs nothing again: a retry clears only the failures the report names): a test failed when its
#     <testcase> has a <failure> or <error> child; text, CDATA and comments are no evidence.
#   - Without python3 on PATH (the Linux CI container's) a POSIX sh and awk reader (shell_reader) replaces it, for the
#     first run's report and the retry's, with the same checks. It is a strict subset reader, a small XML parser of the
#     forms Swift Testing writes: whatever it doesn't fully understand (a form of valid XML it doesn't read: a
#     DOCTYPE, a processing instruction, a carriage return, a NUL byte, a name that isn't ASCII, a reference in a
#     classname or name to a character that isn't printable ASCII) it refuses, as a report that isn't well-formed:
#     then nothing is run again (first run) or accepted (retry), the first run's status stands, and a line says why. It
#     never accepts what python3's reader refuses. A python3 that is on PATH but fails or crashes proves nothing, and
#     isn't replaced. Its awk is POSIX only (macOS's BWK awk, Ubuntu's mawk and gawk run it, in the C locale).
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
#     is read as XML (python3's expat, from PATH, or without python3 the shell reader above) and is well-formed, with no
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
say() { echo "retry-failed-tests:   $1" >&2; }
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

# shell_reader MODE FILE… (without python3): the same checks in POSIX sh and awk, which the Linux CI container (swift:6.4)
# has and macOS has (BWK awk, mawk and gawk run it the same: only POSIX awk, in the C locale, no extensions). MODE
# "first": the files are the first run's results and its log, and the failed tests are printed as python3's reader
# prints them; MODE "retry": the asked tests list, the count of them and the retry's results (the reader's exit
# status is its verdict). A strict subset reader: it is a small XML parser of exactly the forms Swift Testing writes
# (elements with quoted attributes, the five predefined entities and numeric character references, comments, CDATA,
# the plain XML declaration, UTF-8), and whatever it doesn't fully understand (any other markup, a DOCTYPE or
# processing instruction, a carriage return, a NUL byte, a name that isn't ASCII, a character reference in a
# classname or name that isn't a printable ASCII character, a tab or line break in one) it refuses with a line
# saying why, as for a report that isn't well-formed: nothing is run again, nothing is accepted. It checks what
# python3's reader checks, in the same words: shared (xml_program's read_xml) well-formedness, no DOCTYPE or entity,
# a <testcase> only in a <testsuite> child of the root <testsuites>; first (the python reader of the first report)
# the suites' tests, skipped, failures and errors totals against their own children, the log's run lines, added,
# against the report's <failure> and <error> elements, a failed test's classname and name against the passing
# tests'; retry the asked tests, each exactly once, finished, with no <failure>, <error> or <skipped> child, no other
# test, and no suite total above 0 or tests total other than its own <testcase> children.
shell_reader() {
    reader_mode=$1
    shift
    case $reader_mode in
        first) reader_xml=$1 ;;
        retry) reader_xml=$3; set -- "$1" want="$2" "$3" ;;    # the asked list, how many there must be, the results
    esac
    # A NUL byte: awk may cut a line short or keep going, expat says it isn't well-formed.
    LC_ALL=C tr -d '\000' < "$reader_xml" | cmp -s - "$reader_xml" || {
        say "the results file is incomplete or not well-formed XML (it holds a NUL byte, or can't be read)"
        return 1
    }
    LC_ALL=C RETRY_XML=$reader_xml awk "$(awk_program)" mode="$reader_mode" "$@"
}
awk_program() {
    cat <<'AWK'
function say(msg) { print "retry-failed-tests:   " msg > "/dev/stderr" }
# refuse(why): the report can't be read as the python3 reader reads it (not well-formed, or a form this reader refuses).
function refuse(why) {
    say("the results file is incomplete or not well-formed XML (" why ")")
    bad = 1
    exit 1
}
function stop(msg) { say(msg); bad = 1; exit 1 }
function has(k) { return (k in A) }
function attr(k) { return (k in A) ? A[k] : "" }

# MARK: - Bytes: UTF-8, character references

# One run of bytes that aren't printable ASCII or a tab: well-formed UTF-8 (expat's: no surrogates, no U+FFFE or
# U+FFFF, no control characters other than a tab and a line break).
function cont(p, k, lo, hi,    c) {
    if (k > length(p)) return 0
    c = ORD[substr(p, k, 1)] + 0
    return (c >= lo && c <= hi)
}
function utf8_ok(p,    n, k, b) {
    n = length(p); k = 1
    while (k <= n) {
        b = ORD[substr(p, k, 1)] + 0
        if (b == 127) k++
        else if (b >= 194 && b <= 223) { if (!cont(p, k + 1, 128, 191)) return 0; k += 2 }
        else if (b == 224) { if (!(cont(p, k + 1, 160, 191) && cont(p, k + 2, 128, 191))) return 0; k += 3 }
        else if (b == 237) { if (!(cont(p, k + 1, 128, 159) && cont(p, k + 2, 128, 191))) return 0; k += 3 }
        else if (b == 239) {
            if (!(cont(p, k + 1, 128, 191) && cont(p, k + 2, 128, 191))) return 0
            if (ORD[substr(p, k + 1, 1)] == 191 && ORD[substr(p, k + 2, 1)] >= 190) return 0
            k += 3
        }
        else if (b >= 225 && b <= 239) { if (!(cont(p, k + 1, 128, 191) && cont(p, k + 2, 128, 191))) return 0; k += 3 }
        else if (b == 240) {
            if (!(cont(p, k + 1, 144, 191) && cont(p, k + 2, 128, 191) && cont(p, k + 3, 128, 191))) return 0
            k += 4
        }
        else if (b >= 241 && b <= 243) {
            if (!(cont(p, k + 1, 128, 191) && cont(p, k + 2, 128, 191) && cont(p, k + 3, 128, 191))) return 0
            k += 4
        }
        else if (b == 244) {
            if (!(cont(p, k + 1, 128, 143) && cont(p, k + 2, 128, 191) && cont(p, k + 3, 128, 191))) return 0
            k += 4
        }
        else return 0
    }
    return 1
}
function text_ok(line,    from, len) {
    while (match(line, NONASCII)) {
        from = RSTART; len = RLENGTH
        if (!utf8_ok(substr(line, from, len))) return 0
        line = substr(line, from + len)
    }
    return 1
}
# charref(n): the character of the reference &#n; when it is a printable ASCII one; else dec_undec says a character
# this reader doesn't decode (an XML character: its place holds "\001"), or dec_err that XML doesn't allow it.
function charref(n) {
    if (!(n == 9 || n == 10 || n == 13 || (n >= 32 && n <= 55295) || (n >= 57344 && n <= 65533) \
          || (n >= 65536 && n <= 1114111))) {
        dec_err = "a character reference to a character XML doesn't allow"
        return ""
    }
    if (n >= 32 && n <= 126) return sprintf("%c", n)
    dec_undec = 1
    return "\001"
}
# decode(s): s with its references (&amp; &lt; &gt; &quot; &apos; &#10; &#x0a;) decoded; dec_err is set when one isn't
# one XML knows (an undefined entity, a & without its ;), dec_undec when one isn't decoded here.
function decode(s,    out, i, j, ref, d, n, k) {
    out = ""; dec_err = ""; dec_undec = 0
    while ((i = index(s, "&")) > 0) {
        out = out substr(s, 1, i - 1)
        s = substr(s, i + 1)
        j = index(s, ";")
        if (j == 0) { dec_err = "a & that starts no reference"; return out }
        ref = substr(s, 1, j - 1)
        s = substr(s, j + 1)
        if (ref == "amp") out = out "&"
        else if (ref == "lt") out = out "<"
        else if (ref == "gt") out = out ">"
        else if (ref == "quot") out = out "\""
        else if (ref == "apos") out = out "'"
        else if (ref ~ /^#[0-9]+$/) {
            d = substr(ref, 2); sub(/^0+/, "", d)
            if (length(d) > 7) { dec_err = "a character reference to a character XML doesn't allow"; return out }
            out = out charref(d + 0)
            if (dec_err != "") return out
        } else if (ref ~ /^#x[0-9A-Fa-f]+$/) {
            d = tolower(substr(ref, 3)); sub(/^0+/, "", d)
            if (length(d) > 6) { dec_err = "a character reference to a character XML doesn't allow"; return out }
            n = 0
            for (k = 1; k <= length(d); k++) n = n * 16 + index("0123456789abcdef", substr(d, k, 1)) - 1
            out = out charref(n)
            if (dec_err != "") return out
        } else { dec_err = "an undefined entity or a bad reference, &" ref ";"; return out }
    }
    return out s
}

# MARK: - Markup: the tokens, then the elements

# on_text(t): text between markup. Outside the root only white space; inside, no ]]>, and only references XML knows.
function on_text(t) {
    if (depth == 0) {
        if (t !~ ("^" WS "*$")) refuse("text outside the root element")
        return
    }
    if (index(t, "]]>") > 0) refuse("]]> in text")
    decode(t)
    if (dec_err != "") refuse(dec_err)
}
# on_tag(tag): a whole start or empty-element tag, as TAGRE matched it (so every attribute is name="value" or
# name='value', after white space, its value without a <).
function on_tag(tag,    name, rest, n, an, q, j, val, d, empty, k) {
    empty = (substr(tag, length(tag) - 1) == "/>")
    match(tag, "^<" NAME)
    name = substr(tag, 2, RLENGTH - 1)
    rest = substr(tag, RLENGTH + 1)
    for (k in A) delete A[k]
    for (k in D) delete D[k]
    while (match(rest, "^" WS "+" NAME)) {
        n = RLENGTH
        an = substr(rest, 1, n)
        rest = substr(rest, n + 1)
        sub("^" WS "+", "", an)
        match(rest, "^" WS "*=" WS "*")
        rest = substr(rest, RLENGTH + 1)
        q = substr(rest, 1, 1)
        rest = substr(rest, 2)
        j = index(rest, q)
        val = substr(rest, 1, j - 1)
        rest = substr(rest, j + 1)
        if (an in A) refuse("<" name "> has the attribute " an " twice")
        A[an] = val
        d = decode(val)
        if (dec_err != "") refuse(dec_err)
        if (name == "testcase" && (an == "classname" || an == "name")) {
            # The names that are compared are decoded, so what isn't decoded here is refused.
            if (dec_undec) refuse("a " an " with a character reference this reader doesn't decode")
            if (val ~ ("[" TAB NL "]")) refuse("a " an " with a tab or a line break")
            D[an] = d
        }
    }
    if (depth == 0 && rooted) refuse("anything after the root element")
    if (name == "testcase" && !(depth == 2 && path[1] == "testsuites" && path[2] == "testsuite")) {
        refuse((depth > 0) ? ("a <testcase> in <" pathto() ">") : "a <testcase> as the root")
    }
    if (mode == "first") f_start(name); else r_start(name)
    depth++
    path[depth] = name
    if (empty) on_close(name)
}
function pathto(    k, s) {
    s = path[1]
    for (k = 2; k <= depth; k++) s = s "> <" path[k]
    return s
}
function on_close(name) {
    if (depth == 0 || path[depth] != name) refuse("an end tag </" name "> that closes nothing open")
    depth--
    if (mode == "first") f_end(name); else r_end(name)
    if (depth == 0) rooted = 1
}
# drain(final): takes the complete tokens off the front of buf, leaving a tag that isn't complete yet for the next
# line. A comment or CDATA section that isn't ended (lex) waits too; a line's end is in buf, so a terminator never
# straddles two lines.
function drain(final,    i, t, n) {
    while (buf != "") {
        if (lex == "comment") {
            i = index(buf, "--")
            if (i == 0) { buf = ""; return }
            if (substr(buf, i + 2, 1) != ">") refuse("-- inside a comment")
            buf = substr(buf, i + 3); lex = ""; continue
        }
        if (lex == "cdata") {
            i = index(buf, "]]>")
            if (i == 0) { buf = ""; return }
            buf = substr(buf, i + 3); lex = ""; continue
        }
        if (substr(buf, 1, 1) != "<") {
            i = index(buf, "<")
            if (i == 0) {
                if (!final) return
                t = buf; buf = ""
            } else { t = substr(buf, 1, i - 1); buf = substr(buf, i) }
            started = 1
            on_text(t)
            continue
        }
        if (substr(buf, 1, 4) == "<!--") { buf = substr(buf, 5); lex = "comment"; started = 1; continue }
        if (substr(buf, 1, 9) == "<![CDATA[") {
            if (depth == 0) refuse("CDATA outside the root element")
            buf = substr(buf, 10); lex = "cdata"; started = 1; continue
        }
        if (substr(buf, 1, 2) == "<!") refuse("it declares a DOCTYPE or an entity, or has markup this reader doesn't know")
        if (substr(buf, 1, 2) == "<?") {
            if (started || !match(buf, XMLDECL)) refuse("a processing instruction, or an XML declaration other than the plain one")
            buf = substr(buf, RLENGTH + 1); started = 1; continue
        }
        started = 1
        if (substr(buf, 1, 2) == "</") {
            if (!match(buf, ENDRE)) {
                if (final) refuse("a malformed end tag")
                if (length(buf) > 4000000) refuse("an end tag over 4 MB")
                return
            }
            n = RLENGTH
            t = substr(buf, 3, n - 3)
            sub(WS "+$", "", t)
            buf = substr(buf, n + 1)
            on_close(t)
            continue
        }
        if (!match(buf, TAGRE)) {
            if (final) refuse("a malformed tag, or markup this reader doesn't know")
            if (length(buf) > 4000000) refuse("a tag over 4 MB")
            return
        }
        n = RLENGTH
        t = substr(buf, 1, n)
        buf = substr(buf, n + 1)
        on_tag(t)
    }
}
function feed(line) {
    if (index(line, "\r") > 0) refuse("a carriage return")
    if (!text_ok(line)) refuse("not well-formed UTF-8, or a control character")
    buf = buf line "\n"
    drain(0)
}

# MARK: - The first run's results (mode first)

function f_start(name,    key) {
    if (name == "testcase") {
        ncase++
        ccls[ncase] = ("classname" in D) ? D["classname"] : ""
        cnm[ncase] = ("name" in D) ? D["name"] : ""
        cfail[ncase] = 0
        held[sp]++
        cur = ncase
    } else if ((name == "failure" || name == "error") && depth == 3 && path[3] == "testcase") {
        cfail[cur] = 1
        found[sp, name]++
        issues++
        key = ccls[cur] SUBSEP cnm[cur]
        if (!(key in failedset)) {
            failedset[key] = 1
            nfailed++
            fcls[nfailed] = ccls[cur]
            fnm[nfailed] = cnm[cur]
        }
    } else if (name == "testsuite") {
        sp++
        sname[sp] = attr("name")
        hasTests[sp] = has("tests"); vTests[sp] = attr("tests")
        hasSkipped[sp] = has("skipped"); vSkipped[sp] = attr("skipped")
        hasOut[sp, "failure"] = has("failures"); vOut[sp, "failure"] = attr("failures")
        hasOut[sp, "error"] = has("errors"); vOut[sp, "error"] = attr("errors")
        held[sp] = 0
        found[sp, "failure"] = 0
        found[sp, "error"] = 0
    }
}
# A suite's end: its tests and skipped totals, added, are the number of its own <testcase> children (one left out says
# nothing, a skipped one is 0), and its failures and errors totals, each, the number of <failure> and <error> children
# of those. Each total is a count, digits only.
function f_end(name,    k, kind) {
    if (name != "testsuite") return
    if (hasTests[sp] && !(vTests[sp] ~ COUNT && (!hasSkipped[sp] || vSkipped[sp] ~ COUNT) \
                          && vTests[sp] + (hasSkipped[sp] ? vSkipped[sp] : 0) == held[sp])) {
        refuse("the suite \"" sname[sp] "\" says tests=\"" vTests[sp] "\"" (hasSkipped[sp] ? " skipped=\"" vSkipped[sp] "\"" : "") \
               " and holds " held[sp] " <testcase>: it contradicts itself")
    }
    for (k = 1; k <= 2; k++) {
        kind = (k == 1) ? "failure" : "error"
        if (hasOut[sp, kind] && !(vOut[sp, kind] ~ COUNT && vOut[sp, kind] + 0 == found[sp, kind])) {
            refuse("the suite \"" sname[sp] "\" says " kind "s=\"" vOut[sp, kind] "\" and its tests hold " found[sp, kind] \
                   " <" kind ">: it contradicts itself")
        }
    }
    sp--
}
# issues_of(line): the issues that fail (its count less its warnings and known issues) of a line that ends a failed run,
# "✘ Test run with … failed after … with 4 issues (including 1 warning and 1 known issue)."; "" when it doesn't count them.
function issues_of(line,    kinds, count, rest, tail) {
    if (!match(line, / with [0-9]+ issues?( \(including [0-9]+ warnings?\)| \(including [0-9]+ known issues?\)| \(including [0-9]+ warnings? and [0-9]+ known issues?\))?[.]$/) \
        || substr(line, 1, RSTART - 1) !~ ("^" MARK " Test run with .* failed after .*$")) return ""
    tail = substr(line, RSTART + 6)
    count = tail + 0
    kinds = 0
    if (index(tail, "(including ") > 0) {
        rest = substr(tail, index(tail, "(including ") + 11)
        kinds = rest + 0
        if (rest ~ /^[0-9]+ warnings? and /) { sub(/^[0-9]+ warnings? and /, "", rest); kinds += rest + 0 }
    }
    return count - kinds
}
function f_final(    k, m, ended, unread, failing, n) {
    # The run's own count of its issues: the sum of its failed runs' lines, one for each test target that failed, every
    # one of which must count its issues (see the python3 reader).
    unread = (nlog == 0)
    for (k = 1; k <= nlog; k++) {
        ended = ended (k > 1 ? " / " : "") logline[k]
        n = issues_of(logline[k])
        if (n == "") unread = 1
        failing += n
    }
    if (unread) {
        stop(sprintf("the log has %d \"" MARK " Test run with\" lines, not %s that counts its issues: %s", nlog, (nlog > 1) ? "every one" : "one", ended))
    }
    if (failing != issues) {
        stop(sprintf("the run had %d issues that fail (%s), its results hold %d <failure> and <error>: one no test holds (a suite's, or before its test started) is run again by no retry", failing, ended, issues))
    }
    # The results name the failed test's suite (classname): only it is run again. Not told apart where it has none, or
    # where one classname and name both failed and didn't.
    for (k = 1; k <= nfailed; k++) {
        if (fcls[k] == "") stop(fnm[k] " failed, and its classname is missing or empty: the results don't say its suite")
        for (m = 1; m <= ncase; m++) {
            if (!cfail[m] && cnm[m] == fnm[k] && ccls[m] == fcls[k]) {
                stop(fcls[k] " " fnm[k] " failed, and a test of the same classname and name didn't: the results can't say which one failed")
            }
        }
    }
    for (k = 1; k <= nfailed; k++) printf "%s\t%s\n", fcls[k], fnm[k]
}

# MARK: - The retry's results (mode retry)

function r_start(name,    k, key, keys) {
    if (name == "testcase") {
        key = (("classname" in D) ? D["classname"] : "") SUBSEP (("name" in D) ? D["name"] : "")
        cur = key; curset = 1
        seen[key]++
        held[sp]++
        if (!(attr("time") ~ TIME)) unfinished[key] = 1
        if (!(key in askedid) && !(key in extra)) { extra[key] = 1; nextra++; extrakey[nextra] = key }
    } else if ((name == "failure" || name == "error" || name == "skipped") && curset && depth == 3) {
        if (!(cur in outcome)) outcome[cur] = (name == "failure") ? "failed" : (name == "error") ? "had an error" : "was skipped"
    } else if (name == "testsuite") {
        # Its totals are the report's own word on its tests: failures, errors and skipped above 0 say a test didn't
        # pass. Its tests total is checked at its end. A total left out says nothing; one that isn't a count is none.
        keys = "failures errors skipped tests"
        for (k = 1; k <= 4; k++) {
            key = (k == 1) ? "failures" : (k == 2) ? "errors" : (k == 3) ? "skipped" : "tests"
            if (!has(key)) continue
            if (!(A[key] ~ COUNT)) { say("the suite \"" attr("name") "\" has " key "=\"" A[key] "\", not a count"); ok = 0 }
            else if (key != "tests" && A[key] + 0 != 0) {
                say("the suite \"" attr("name") "\" says " key "=\"" A[key] "\": a test in it didn't pass"); ok = 0
            }
        }
        sp++
        sname[sp] = attr("name"); hasTests[sp] = has("tests"); vTests[sp] = attr("tests"); held[sp] = 0
    }
}
function r_end(name) {
    if (depth == 2) curset = 0
    if (name != "testsuite") return
    if (hasTests[sp] && vTests[sp] ~ COUNT && vTests[sp] + 0 != held[sp]) {
        say("the suite \"" sname[sp] "\" says tests=\"" vTests[sp] "\" and holds " held[sp] " <testcase>: it contradicts itself")
        ok = 0
    }
    sp--
}
function r_final(    k, key, parts) {
    for (k = 1; k <= norder; k++) {
        key = order[k]
        if (!(key in seen)) say(askedid[key] ": not in the results")
        else if (seen[key] > 1) say(askedid[key] ": in the results " seen[key] " times")
        else if (key in outcome) say(askedid[key] ": " outcome[key])
        else if (key in unfinished) say(askedid[key] ": no finished time in the results")
        else continue
        ok = 0
    }
    for (k = 1; k <= nextra; k++) {
        split(extrakey[k], parts, SUBSEP)
        say("not asked for, but in the results: " parts[1] " " parts[2])
        ok = 0
    }
}

# MARK: - The files

BEGIN {
    FS = "\t"    # the asked list's lines; the XML's and the log's are taken whole
    TAB = sprintf("%c", 9); NL = "\n"
    MARK = "\342\234\230"
    for (i = 1; i < 256; i++) ORD[sprintf("%c", i)] = i
    WS = "[ " TAB NL "]"
    NAME = "[A-Za-z_:][-A-Za-z0-9_:.]*"
    NONASCII = "[^" TAB " -~]+"
    ATTR = WS "+" NAME WS "*=" WS "*(\"[^\"<]*\"|'[^'<]*')"
    TAGRE = "^<" NAME "(" ATTR ")*" WS "*/?>"
    ENDRE = "^</" NAME WS "*>"
    XMLDECL = "^<[?]xml version=\"1[.]0\"( encoding=\"(UTF-8|utf-8)\")?( standalone=\"(yes|no)\")?" WS "*[?]>"
    COUNT = "^[0-9]+$"    # a total, as the python3 reader takes it: digits only (not " 1", "+0")
    TIME = "^[0-9]+([.][0-9]+)?([eE][-+]?[0-9]+)?$"    # a finished test's time: Swift's Double description
    xmlfile = ENVIRON["RETRY_XML"]
    ok = 1
}
{
    if (FILENAME == xmlfile) feed($0)
    else if (mode == "first") {
        # python3 reads the log with universal newlines: a "\r" ends a line too
        np = split($0, piece, "\r")
        for (pi = 1; pi <= np; pi++)
            if (index(piece[pi], MARK " Test run with ") == 1) { nlog++; logline[nlog] = piece[pi] }
    } else if (NF != 3) {
        stop("the list of tests asked for has a line that isn't classname, name and id")
    } else {
        key = $1 SUBSEP $2
        if (!(key in askedid)) { norder++; order[norder] = key }
        askedid[key] = $3
    }
}
END {
    if (bad) exit 1
    drain(1)
    if (buf != "" || lex != "") refuse("it ends inside markup")
    if (depth > 0) refuse("it ends inside <" path[depth] ">")
    if (!rooted) refuse("it has no root element")
    if (mode == "first") f_final()
    else {
        if (norder != want + 0) stop("the list of tests asked for holds " norder ", not " want)
        r_final()
    }
    exit (ok ? 0 : 1)
}
AWK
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
    # <failure> and <error> elements aren't the issues the log's failed runs count, added (less their
    # warnings and known issues), a failed test whose classname or name holds a tab or a line break (it couldn't be one line of the list), or a
    # failed test with no classname or whose classname and name a <testcase> has without failing, says nothing:
    # nothing is run again.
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
# "✔ …" or "━ …" has no issue that fails), and puts their results in one report, a <testsuite> for each: every failed
# run's line is read, and their counts are added. No such line, or any whose count isn't digits or names another kind
# of issue, says nothing.
RUN = re.compile(r"✘ Test run with .* failed after .* with ([0-9]+) issues?"
                 r"(?: \(including ([0-9]+) warnings?\)| \(including ([0-9]+) known issues?\)"
                 r"| \(including ([0-9]+) warnings? and ([0-9]+) known issues?\))?\.")
with open(sys.argv[2], encoding="utf-8", errors="replace") as f:
    ends = [line.rstrip("\n") for line in f if line.startswith("✘ Test run with ")]
said = [RUN.fullmatch(line) for line in ends]
if not said or None in said:
    say('the log has %d "✘ Test run with" lines, not %s that counts its issues: %s'
        % (len(ends), "every one" if len(ends) > 1 else "one", " / ".join(ends)))
    sys.exit(1)
failing = 0    # the issues that fail, all the failed runs'
for run in said:
    count, *kinds = (int(n or "0") for n in run.groups())
    failing += count - sum(kinds)
if failing != issues:
    say("the run had %d issues that fail (%s), its results hold %d <failure> and <error>: one no test holds (a suite's,"
        " or before its test started) is run again by no retry" % (failing, " / ".join(ends), issues))
    sys.exit(1)
# The results name the failed test's suite (classname): only it is run again, also where a test of that name in another
# suite passed. Not told apart where it has no classname, or where one classname and name both failed and didn't
# (passing, or skipped): that one passing alone would clear the failure. Compared exactly.
not_failed = set(test for test, failing in cases if not failing)
for suite, test in failed:
    if any(c in suite + test for c in "\t\r\n"):
        say("a failed test's classname or name holds a tab or a line break: %r %r" % (suite, test))
        sys.exit(1)
    if suite == "":
        say("%s failed, and its classname is missing or empty: the results don't say its suite" % test)
        sys.exit(1)
    if (suite, test) in not_failed:
        say("%s %s failed, and a test of the same classname and name didn't: the results can't say which one failed"
            % (suite, test))
        sys.exit(1)
    sys.stdout.buffer.write((suite + "\t" + test + "\n").encode("utf-8"))
PY
else
    shell_reader first "$results" "$work/first.log" > "$work/failed.tsv" || give_up "the first run's results couldn't be read as XML, or don't say which tests failed"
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
# and the reader (python3's below, or without python3 on PATH the shell reader) exits 0.
second_xml="$work/second-swift-testing.xml"
proven=1
[ "$second" -eq 0 ] || { say "the retry exited with $second"; proven=0; }
if [ ! -f "$second_xml" ]; then
    say "the retry wrote no results file"; proven=0
elif ! command -v python3 > /dev/null 2>&1; then
    shell_reader retry "$work/asked.tsv" "$count" "$second_xml" || proven=0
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
