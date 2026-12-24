# Sourced by each of the tests of retry-failed-tests.sh in this folder (*-test.sh; Scripts/retry-failed-tests-test.sh
# runs them all): a fake `swift` that prints fixed results, the cases' helpers and a work folder of the test's own,
# removed at its end. `finish` ends a test: its count, and its status.
here=$(cd "$(dirname "$0")/.." && pwd)    # Scripts, where retry-failed-tests.sh is
work=$(mktemp -d "${TMPDIR:-/tmp}/allinoneime-retry-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
cd "$work"    # where a command hidden in a test's id would leave its file

# The fake: `swift test list` prints $FAKE/list (and keeps its arguments in $FAKE/list.args); `swift test … --xunit-output P` is run N (counted in $FAKE/runs), which
# writes $FAKE/runN.xml to P-swift-testing.xml when there is one, prints $FAKE/runN.log, keeps its arguments in
# $FAKE/runN.args and exits with $FAKE/runN.rc. Like SwiftPM, it finds the built tests only in the build the first run
# made (build_of below): `swift test list` or a later run given another fails as SwiftPM's do with --skip-build.
cat > "$work/bin/swift" <<'FAKE'
#!/bin/sh
# The build a command works in, where SwiftPM puts the built tests and looks for them: the options that choose it, as
# one line (the last of each wins; --build-path is the old name of --scratch-path; "--opt V", "--opt=V" and "-c=V").
build_of() {
    package=. scratch=.build configuration=debug triple="" sdk="" system="" prev=""
    for arg in "$@"; do
        case $prev in
            --package-path) package=$arg ;;
            --scratch-path|--build-path) scratch=$arg ;;
            -c|--configuration) configuration=$arg ;;
            --triple) triple=$arg ;;
            --swift-sdk) sdk=$arg ;;
            --build-system) system=$arg ;;
        esac
        case $arg in
            --package-path=*) package=${arg#*=} ;;
            --scratch-path=*|--build-path=*) scratch=${arg#*=} ;;
            -c=*|--configuration=*) configuration=${arg#*=} ;;
            --triple=*) triple=${arg#*=} ;;
            --swift-sdk=*) sdk=${arg#*=} ;;
            --build-system=*) system=${arg#*=} ;;
        esac
        prev=$arg
    done
    echo "package=$package scratch=$scratch configuration=$configuration triple=$triple swift-sdk=$sdk build-system=$system"
}
not_built() { echo "error: Test build artifacts were not found in the build folder. ($(build_of "$@"))"; exit 1; }
if [ "$1 $2" = "test list" ]; then
    printf '%s\n' "$@" > "$FAKE/list.args"
    [ ! -f "$FAKE/built" ] || [ "$(build_of "$@")" = "$(cat "$FAKE/built")" ] || not_built "$@" >&2
    cat "$FAKE/list"; exit 0
fi
n=$(( $(cat "$FAKE/runs" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE/runs"
printf '%s\n' "$@" > "$FAKE/run$n.args"
if [ "$n" -eq 1 ]; then build_of "$@" > "$FAKE/built"; elif [ "$(build_of "$@")" != "$(cat "$FAKE/built")" ]; then not_built "$@"; fi
xunit=""
prev=""
printf '' > "$FAKE/run$n.filters"
for arg in "$@"; do
    case $prev in --xunit-output) xunit=$arg ;; --filter) printf '%s\n' "$arg" >> "$FAKE/run$n.filters" ;; esac
    case $arg in --filter=*) printf '%s\n' "${arg#--filter=}" >> "$FAKE/run$n.filters" ;; esac
    prev=$arg
done
rc=0
if [ -f "$FAKE/run$n.xml" ]; then
    [ -n "$xunit" ] && cp "$FAKE/run$n.xml" "${xunit%.xml}-swift-testing.xml"
elif [ "$n" -gt 1 ] && [ -f "$FAKE/alone" ] && [ -n "$xunit" ]; then
    # A later run without its own runN.xml runs what it's asked, alone: each test of $FAKE/alone ("classname|name|pass"
    # or "…|fail") whose id (as `swift test list` names it) a --filter matches, with that result; the ids in runN.ran.
    printf '' > "$FAKE/run$n.ran"
    {
        printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n  <testsuite name="TestResults">\n'
        while IFS='|' read -r suite fn result; do
            module=${suite%%.*}
            if [ "$module" = "$suite" ]; then id="$module.$fn"; else id="$module.$(printf '%s' "${suite#*.}" | tr . /)/$fn"; fi
            printf '%s\n' "$id" | grep -Eqf "$FAKE/run$n.filters" || continue
            printf '%s\n' "$id" >> "$FAKE/run$n.ran"
            if [ "$result" = pass ]; then printf '    <testcase classname="%s" name="%s" time="1" />\n' "$suite" "$fn"
            else printf '    <testcase classname="%s" name="%s" time="1" >\n      <failure message="x" />\n    </testcase>\n' "$suite" "$fn"; fi
        done < "$FAKE/alone"
        printf '  </testsuite>\n</testsuites>\n'
    } > "${xunit%.xml}-swift-testing.xml"
    ! grep -q '<failure' "${xunit%.xml}-swift-testing.xml" || rc=1
fi
[ -f "$FAKE/run$n.log" ] && cat "$FAKE/run$n.log"
exit "$(cat "$FAKE/run$n.rc" 2>/dev/null || echo "$rc")"
FAKE
chmod +x "$work/bin/swift"

# hide_python: $work/nopy, every command of the system folders but python3 (macOS has /usr/bin/python3), for a PATH
# without it.
hide_python() {
    [ ! -d "$work/nopy" ] || return 0
    mkdir "$work/nopy"
    for nopy_dir in /usr/bin /bin /usr/sbin /sbin; do
        for nopy_tool in "$nopy_dir"/*; do
            nopy_name=${nopy_tool##*/}
            case $nopy_name in python*) continue ;; esac
            if [ -x "$nopy_tool" ] && [ ! -e "$work/nopy/$nopy_name" ]; then ln -s "$nopy_tool" "$work/nopy/$nopy_name"; fi
        done
    done
}

# RETRY_TEST_NO_PYTHON=1 (set by retry-failed-tests-test.sh for a second pass over the retry-gate tests): the whole test
# runs with a PATH that has no python3 (the Linux CI container's), so every case is also run for the script's shell
# reader: a case the python3 reader refuses is refused there too, the plain passing retry and the real reports of the
# toolchain are accepted. `tag` marks its lines.
tag=""
if [ -n "${RETRY_TEST_NO_PYTHON:-}" ]; then
    hide_python
    PATH="$work/nopy"
    tag="[no python3] "
fi

failures=0
extra=""    # more arguments of the first run, for the cases that need them
within=""   # "run_within SECONDS" for a case that must end in time (run_within is defined with those cases)
# case NAME EXPECTED_STATUS EXPECTED_RUNS [VAR=VALUE …]: runs the script in $FAKE (set up before) and checks its status
# and how many times `swift test` ran.
check() {
    name=$1 expected=$2 runs=$3
    shift 3
    status=0
    $within env PATH="$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" "$@" \
        "$here/retry-failed-tests.sh" swift test --package-path /p $extra --filter Original --skip Skipped > "$FAKE/out" 2>&1 \
        || status=$?
    ran=$(cat "$FAKE/runs" 2>/dev/null || echo 0)
    if [ "$status" -ne "$expected" ] || [ "$ran" -ne "$runs" ]; then
        echo "✘ $tag$name: status $status (expected $expected), swift test ran $ran times (expected $runs)"
        sed 's/^/    /' "$FAKE/out"
        failures=$((failures + 1))
    else
        echo "✔ $tag$name"
    fi
}
setup() {
    FAKE="$work/$1"
    mkdir "$FAKE"
    printf '%s\n' 'Mod.Suite/a()' 'Mod.Suite/Inner/b(_:)' 'Mod.c()' 'Mod.Suite/passes()' > "$FAKE/list"
}
xml() {
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n  <testsuite name="TestResults">\n'
    for test in "$@"; do
        case $test in
            fail:*) set -- "${test#fail:}"; printf '    <testcase classname="%s" name="%s" time="1" >\n      <failure message="x" />\n    </testcase>\n' "${1%%|*}" "${1#*|}" ;;
            pass:*) set -- "${test#pass:}"; printf '    <testcase classname="%s" name="%s" time="1" />\n' "${1%%|*}" "${1#*|}" ;;
        esac
    done
    printf '  </testsuite>\n</testsuites>\n'
}
# ended N: the line that ends a failing run of N issues, each a <failure> or <error> of its report (Swift Testing's
# count when every issue is a test's own, none a warning or a known issue): the run's word on its issues, which its
# report must account for (issues-test.sh).
ended() {
    if [ $(($1)) -eq 1 ]; then set -- "1 issue"; else set -- "$(($1)) issues"; fi
    echo "✘ Test run with 4 tests in 2 suites failed after 1 seconds with $1."
}

# retry_setup NAME ID…: the first run fails these tests ("classname|name") and only these, one issue each; `swift test
# list` knows them.
retry_setup() {
    setup "$1"
    shift
    for test in "$@"; do
        suite=${test%%|*} fn=${test#*|} module=${suite%%.*}
        if [ "$module" = "$suite" ]; then printf '%s.%s\n' "$module" "$fn"; else printf '%s.%s/%s\n' "$module" "$(printf '%s' "${suite#*.}" | tr . /)" "$fn"; fi >> "$FAKE/list"
    done
    : > "$FAKE/run1.log"
    for test in "$@"; do printf '✘ Test %s failed after 1 seconds with 1 issue.\n' "${test#*|}" >> "$FAKE/run1.log"; done
    for test in "$@"; do shift; set -- "$@" "fail:$test"; done
    xml "$@" > "$FAKE/run1.xml"
    ended $# >> "$FAKE/run1.log"
    echo 1 > "$FAKE/run1.rc"
}
# retry_verdict NAME passed|rejected [STATUS [VAR=VALUE …]]: runs the script (after retry_setup and the second run's
# run2.xml/run2.rc, with these variables) and checks its status (when rejected: STATUS, the first run's, default 1),
# that it ran `swift test` twice, and what it said.
retry_verdict() {
    verdict_name=$1 verdict=$2 first=${3:-1}
    shift 2; [ $# -eq 0 ] || shift
    if [ "$verdict" = passed ]; then check "$verdict_name" 0 2 "$@"; else check "$verdict_name" "$first" 2 "$@"; fi
    set -- "$verdict_name" "$verdict"
    if [ "$2" = passed ]; then
        grep -q '^retry-failed-tests: all .* passed alone; counted as passed' "$FAKE/out" && [ -s "$FAKE/flaky" ] \
            || { echo "✘ $tag$1: not counted as passed, or nobody named as flaky"; failures=$((failures + 1)); }
    else
        if grep -q 'counted as passed' "$FAKE/out" || grep -q '::warning' "$FAKE/out" || [ -s "$FAKE/flaky" ]; then
            echo "✘ $tag$1: counted as passed (or named as flaky) though the retry didn't show the test passing"
            failures=$((failures + 1))
        elif ! grep -q '^retry-failed-tests: .*a real failure' "$FAKE/out"; then
            echo "✘ $tag$1: rejected without a \"retry-failed-tests: … a real failure\" line:"
            sed 's/^/    /' "$FAKE/out"
            failures=$((failures + 1))
        fi
    fi
}
# The failing first run's lines, in xml()'s format, written raw for the cases xml() can't express.
head='<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults">'
tail='  </testsuite>
</testsuites>'
pass_a='    <testcase classname="Mod.Suite" name="a()" time="1" />'

# The first run's evidence (agree-test.sh, skipped-test.sh, same-name-test.sh): its failure kept or cleared.
# first_run NAME REPORT LOG…: a first run that fails (status 1) with REPORT (the lines between $head and $tail; a whole
# file when it starts with "<?xml"), its log printing each LOG line, then the end of the run, its issues REPORT's
# <failure> and <error> tags (none of these reports holds one in a comment or text). `swift test list` knows every
# test named here, and each passes alone.
first_run() {
    setup "agree-$1"
    case $2 in
        '<?xml'*) printf '%s\n' "$2" ;;
        *) printf '%s\n%s\n%s\n' "$head" "$2" "$tail" ;;
    esac > "$FAKE/run1.xml"
    shift 2
    { printf '%s\n' "$@"; ended "$(grep -o -e '<failure[ />]' -e '<error[ />]' "$FAKE/run1.xml" | wc -l)"; } > "$FAKE/run1.log"
    echo 1 > "$FAKE/run1.rc"
    echo 'Mod.Suite/Inner/a()' >> "$FAKE/list"
    printf '%s\n' 'Mod.Suite|a()|pass' 'Mod.Suite.Inner|a()|pass' 'Mod.Suite.Inner|b(_:)|pass' 'Mod|c()|pass' \
        'Mod.Suite|passes()|pass' > "$FAKE/alone"
}
# known CLASSNAME|NAME…: after first_run, `swift test list` knows these tests too, and each passes alone.
known() {
    for test in "$@"; do
        suite=${test%%|*} fn=${test#*|} module=${suite%%.*}
        if [ "$module" = "$suite" ]; then printf '%s.%s\n' "$module" "$fn"; else printf '%s.%s/%s\n' "$module" "$(printf '%s' "${suite#*.}" | tr . /)" "$fn"; fi >> "$FAKE/list"
        printf '%s|pass\n' "$test" >> "$FAKE/alone"
    done
}
run_script() {
    status=0
    env PATH="$work/bin:$PATH" FAKE="$FAKE" GITHUB_STEP_SUMMARY= FLAKY_TESTS_FILE="$FAKE/flaky" \
        "$here/retry-failed-tests.sh" swift test --package-path /p --filter Original > "$FAKE/out" 2>&1 || status=$?
    runs=$(cat "$FAKE/runs" 2>/dev/null || echo 0)
}
# kept DESCRIPTION: the script keeps the first run's failure.
kept() {
    run_script
    if [ "$status" -eq 1 ] && ! grep -q 'counted as passed' "$FAKE/out" && ! grep -q '::warning' "$FAKE/out" \
        && [ ! -s "$FAKE/flaky" ] && grep -q '^retry-failed-tests: ' "$FAKE/out"; then
        echo "✔ $tag$1"
    else
        echo "✘ $tag$1: status $status (expected the first run's 1), swift test ran $runs times; counted as passed, someone named as flaky, or no \"retry-failed-tests:\" line says why:"
        sed 's/^/    /' "$FAKE/out"
        failures=$((failures + 1))
    fi
}
# cleared DESCRIPTION ID…: the script runs exactly the tests ID… again (as `swift test list` names them, in any order)
# and counts them as passed (status 0, each named as flaky).
cleared() {
    description=$1
    shift
    run_script
    ran=$(LC_ALL=C sort "$FAKE/run2.ran" 2>/dev/null | paste -sd ' ' -)
    flaky=$(LC_ALL=C sort "$FAKE/flaky" 2>/dev/null | paste -sd ' ' -)
    want=$(printf '%s\n' "$@" | LC_ALL=C sort | paste -sd ' ' -)
    if [ "$status" -eq 0 ] && [ "$runs" -eq 2 ] && [ "$ran" = "$want" ] && [ "$flaky" = "$want" ]; then
        echo "✔ $tag$description"
    else
        echo "✘ $tag$description: status $status (expected 0), swift test ran $runs times (expected 2), the second run ran ${ran:-nothing} and named ${flaky:-nobody} as flaky (expected $want)"
        sed 's/^/    /' "$FAKE/out"
        failures=$((failures + 1))
    fi
}
failing() {    # failing CLASSNAME NAME: a failing <testcase>, as the toolchain writes it
    printf '    <testcase classname="%s" name="%s" time="1" >\n      <failure message="x" />\n    </testcase>' "$1" "$2"
}
line() { echo "✘ Test $1 failed after 1 seconds with 1 issue."; }

finish() {
    [ "$failures" -eq 0 ] || { echo "$tag${0##*/}: $failures failed"; exit 1; }
    echo "$tag${0##*/}: all passed"
}
