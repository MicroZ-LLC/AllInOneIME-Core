#!/bin/sh
# Scripts/test-scope.sh against a table: the paths a change touched, and whether it then needs the test jobs. A wrong
# line in test-scope.sh skips the tests without a word; this fails instead. Run by `make lint`.
#
#   Scripts/test-scope-test.sh
set -eu
scope=$(cd "$(dirname "$0")" && pwd)/test-scope.sh
failures=0
checks=0

# expect WHAT WANT INPUT: WANT is test-scope.sh's `tests` for INPUT (the paths, a line each).
expect() {
    checks=$((checks + 1))
    got=$(printf '%s' "$3" | "$scope" | sed -n 's/^tests=//p') || got=failed
    if [ "$got" = "$2" ]; then
        echo "✔ $1: $got"
    else
        echo "✘ $1: $got, not $2"
        failures=$((failures + 1))
    fi
}

expect "nothing changed" false ""
expect "a doc" false "docs/input-session.md"
expect "the README and the notices" false "README.md
THIRD_PARTY_NOTICES.md"
expect "the rules' pointers" false "AGENTS.md
CLAUDE.md"
expect "the license" false "LICENSE"
expect "the code" true "Sources/AllInOneIMECore/Composer.swift"
expect "a test" true "Tests/AllInOneIMECoreTests/ComposerTests.swift"
expect "the catalog" true "Resources/Localizable.xcstrings"
expect "a README the tests may read" true "Examples/README.md"
expect "a coding pack's README" true "CodingPacks/README.md"
expect "the manifest" true "Package.swift"
expect "the pins" true "Package.resolved"
expect "the Makefile" true "Makefile"
expect "a script" true "Scripts/test.sh"
expect "the workflow" true ".github/workflows/quality.yml"
expect "a hidden file in the root" true ".gitattributes"
expect "a doc and the code" true "docs/wire-protocol-v1.md
Sources/AllInOneIMEWire/WireServer.swift"
expect "a path with a space" true "Tests/AllInOneIMECoreTests/Fixtures/a b.txt"
expect "no newline at the end" true "README.md
Package.swift"

if [ "$failures" -gt 0 ]; then
    echo "test-scope-test: $failures of $checks failed"
    exit 1
fi
echo "test-scope-test: all $checks passed"
