#!/bin/sh
# `swift test list` is asked in the build the first run made (Core PR #3 review). With --skip-build it looks for the
# built tests where its options say: --package-path, --scratch-path (or its old name --build-path), -c/--configuration,
# --triple, --swift-sdk and --build-system each choose the build (harness.sh's fake, like SwiftPM, finds the tests only
# in the first run's: "Test build artifacts were not found in the build folder" anywhere else). So a run that built
# with `-c release` or `--build-path B` finds none of its tests in a list asked without them, and nothing is run again.
# Each case: a() fails in a first run with these options and passes alone; the list (and the second run) must be asked
# in that build, so that a() is run again and counts as passed ("list:"). Every form SwiftPM takes: "--opt V",
# "--opt=V" and, for -c, "-c=V".
# Decided (Swift 6.4's `swift test list --help-hidden`, and its parser): the list takes `swift test`'s own options too
# (--filter, --skip, --xunit-output, --parallel, --num-workers: SwiftPM parses them there and hands its command line to
# Swift Testing, which reads them), but they choose which tests run, where a report goes and how a run runs, not where
# the build is: none of them is passed to the list (the control "list: the run's own options").
set -eu
. "$(dirname "$0")/harness.sh"

# built NAME DESCRIPTION OPTIONS: a() fails in a first run with OPTIONS (more words after `--package-path /p`) and
# passes alone; the list is asked in that build, and a() is run again there and counts as passed.
built() {
    retry_setup "list-$1" 'Mod.Suite|a()'
    xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
    extra=$3
    retry_verdict "list: $2: the list is asked in that build, and a() run again there: passes" passed
    extra=""
}
built build-path "built in --build-path /b" "--build-path /b"
built build-path-equals "built in --build-path=/b" "--build-path=/b"
built c "built with -c release" "-c release"
built c-equals "built with -c=release" "-c=release"
built configuration "built with --configuration release" "--configuration release"
built configuration-equals "built with --configuration=release" "--configuration=release"
built triple "built for --triple x86_64-apple-macosx" "--triple x86_64-apple-macosx"
built triple-equals "built for --triple=x86_64-apple-macosx" "--triple=x86_64-apple-macosx"
built swift-sdk "built with --swift-sdk x86_64-swift-linux-musl" "--swift-sdk x86_64-swift-linux-musl"
built build-system "built by --build-system native" "--build-system native"
built together "built in --build-path=/b with --configuration release for --triple x86_64-unknown-linux-gnu" \
    "--build-path=/b --configuration release --triple x86_64-unknown-linux-gnu"

# The controls, passing before the fix: what the list was already given.
built scratch-path "built in --scratch-path /s (control)" "--scratch-path /s"
built scratch-path-equals "built in --scratch-path=/s (control)" "--scratch-path=/s"
built package-path-equals "the package at --package-path=/q, after --package-path /p (control)" "--package-path=/q"

# The run's own options (besides harness.sh's --filter Original --skip Skipped): the retry happens, and the list is
# given none of them, in either form, nor their values.
built run-options "the run's own options, --parallel, --num-workers, --xunit-output, --filter=, --skip= (control)" \
    "--parallel --num-workers 3 --xunit-output mine.xml --filter=Other --skip=Also --num-workers=2 --xunit-output=other.xml"
if grep -Eq -e '^--(filter|skip|xunit-output|parallel|no-parallel|num-workers)(=|$)' \
    -e '^(Original|Skipped|mine\.xml|3)$' "$FAKE/list.args"; then
    echo "✘ list: the list was given an option of the run's own:"; sed 's/^/    /' "$FAKE/list.args"
    failures=$((failures + 1))
else
    echo "✔ list: none of the run's own options was given to the list"
fi

finish
