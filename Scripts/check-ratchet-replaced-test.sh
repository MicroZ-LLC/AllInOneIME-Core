#!/bin/sh
# Scripts/check-ratchet.sh --base: a file's line is renamed to the path git sees it renamed to only when the old path
# is gone (review of #23: a staged rename and an untracked replacement shared one allowance). After `git mv` stages an
# oversized file's rename, a different oversized file made at the old path is untracked: git still sees the rename
# (it diffs only what it tracks), while the sizes are read from the working tree, which has both files. So the old
# path kept its own line and the new path took the same line again; a deletion elsewhere kept the totals from going
# up, and nothing was caught. Staged, the same replacement is caught (git sees the old path changed and nothing
# renamed): so is it untracked. The controls: the rename alone, and the replacement staged. Run by `make lint`
# (`make ratchet-test`), as Scripts/check-ratchet-test.sh, whose fixtures these follow.
#
#   Scripts/check-ratchet-replaced-test.sh
set -eu
script="$(cd "$(dirname "$0")" && pwd)/check-ratchet.sh"
work=$(mktemp -d "${TMPDIR:-/tmp}/allinoneime-ratchet-replaced-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
# Repositories of their own: none of the caller's repository variables reaches them (check-ratchet-test.sh).
for var in $(git rev-parse --local-env-vars); do unset "$var"; done
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Alex Chen" GIT_AUTHOR_EMAIL=alex.chen@example.com
export GIT_COMMITTER_NAME="Alex Chen" GIT_COMMITTER_EMAIL=alex.chen@example.com
failures=0 cases=0 n=0

# code NAME N: a Swift file of N lines of code, NAME in every line (files of different names share no line).
code() { awk -v name="$1" -v n="$2" 'BEGIN { for (i = 1; i <= n; i++) printf "let %s%d = %d\n", name, i, i }'; }
list() { { echo '# The oversized files: "SIZE PATH".'; printf '%s\n' "$@"; } > Scripts/oversized-files.txt; }
# start: a fresh repository, the current folder, whose one commit ($base) lists Sources/Dropped.swift (500 lines of
# code) and Sources/Other.swift (450); rename detection off in its settings.
start() {
    n=$((n + 1))
    mkdir -p "$work/$n/Sources" "$work/$n/Scripts"
    cd "$work/$n"
    git init -q .
    git config diff.renames false
    code dropped 500 > Sources/Dropped.swift
    code other 450 > Sources/Other.swift
    list "500 Sources/Dropped.swift" "450 Sources/Other.swift"
    echo '[]' > .swiftlint.baseline.json
    git add -A && git commit -q -m "The base"
    base=$(git rev-parse HEAD)
}
# expect pass NAME | expect fail NAME: the script with --base $base, on the working tree as it is, passes; or fails
# (status 1) naming Sources/Dropped.swift or Sources/Renamed.swift (which of the two keeps the line is the script's
# choice).
expect() {
    cases=$((cases + 1))
    status=0
    "$script" --base "$base" Sources > "$work/out" 2>&1 || status=$?
    if [ "$1" = pass ] && [ "$status" -eq 0 ]; then
        echo "✔ $2"
    elif [ "$1" = fail ] && [ "$status" -eq 1 ] && grep -Eq 'Sources/(Dropped|Renamed)\.swift' "$work/out"; then
        echo "✔ $2"
    else
        if [ "$1" = pass ]; then echo "✘ $2: exit $status, not 0"; else echo "✘ $2: exit $status, not 1 naming Sources/Dropped.swift or Sources/Renamed.swift"; fi
        sed 's/^/    /' "$work/out"
        failures=$((failures + 1))
    fi
}

# The rename staged, Other.swift deleted (its 450 lines keep the totals down), a new 450-line file at the old path.
start
git mv Sources/Dropped.swift Sources/Renamed.swift
git rm -q Sources/Other.swift
code replacement 450 > Sources/Dropped.swift
list "450 Sources/Dropped.swift" "500 Sources/Renamed.swift"
expect fail "replaced: a file renamed with git mv, a new oversized file untracked at its old path, both lines kept: caught"

start
git mv Sources/Dropped.swift Sources/Renamed.swift
git rm -q Sources/Other.swift
list "500 Sources/Renamed.swift"
expect pass "replaced: a file renamed with git mv, another deleted, nothing at the old path (control)"

start
git mv Sources/Dropped.swift Sources/Renamed.swift
git rm -q Sources/Other.swift
code replacement 450 > Sources/Dropped.swift
git add Sources/Dropped.swift
list "450 Sources/Dropped.swift" "500 Sources/Renamed.swift"
expect fail "replaced: the same, the new file at the old path staged: caught (control)"

if [ "$failures" -gt 0 ]; then
    echo "check-ratchet-replaced-test: $failures of $cases cases failed"
    exit 1
fi
echo "check-ratchet-replaced-test: all $cases cases pass"
