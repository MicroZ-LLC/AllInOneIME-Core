#!/bin/sh
# Whether a change needs the quality gate's test jobs (quality.yml's `changes` job): reads the paths it changed, one a
# line, and prints `tests=true|false` for $GITHUB_OUTPUT. Only the docs nobody's tests read need none: docs/, the
# Markdown files in the root (README.md, THIRD_PARTY_NOTICES.md, AGENTS.md, CLAUDE.md) and LICENSE. Anything else,
# Markdown elsewhere among them (an extension's or a pack's README the tests may read), runs every test job. A push to
# mainline or a release branch, or a run with no base to compare with, runs them all without asking this.
#
#   git diff --name-only --no-renames origin/<base>...HEAD | Scripts/test-scope.sh
#
# Scripts/test-scope-test.sh, part of `make lint`, checks it against a table of paths.
set -eu
tests=false
while IFS= read -r path || [ -n "$path" ]; do
    case $path in
    '' | docs/* | LICENSE) ;;
    */*) tests=true ;;
    *.md) ;;
    *) tests=true ;;
    esac
done
echo "tests=$tests"
