#!/bin/sh
# Scripts/check-ratchet-test.sh's fixtures keep to their own repositories (review of #23, F1). `make lint` may run from
# a hook or a wrapper that exported git's repository variables (`git rev-parse --local-env-vars`): git gives a
# pre-commit hook GIT_INDEX_FILE; a hook in a linked worktree, or a wrapper run with --git-dir, has GIT_DIR too. Run so,
# the fixtures change nothing of the repository those name: its branches, HEAD, index, config, objects and files stay as
# they were; and their cases come out as they do without the variables (same verdicts, same status), so they were not
# merely refused. The repository named is a throwaway decoy in a temporary folder, never this one. Run by `make lint`
# (`make ratchet-test`).
#
#   Scripts/check-ratchet-fixtures-test.sh
set -eu
fixtures="$(cd "$(dirname "$0")" && pwd)/check-ratchet-test.sh"
# This script's own git commands (the decoy's) see none of its caller's repository variables.
for var in $(git rev-parse --local-env-vars 2>/dev/null || true) GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE \
    GIT_OBJECT_DIRECTORY GIT_COMMON_DIR; do
    unset "$var"
done
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Alex Chen" GIT_AUTHOR_EMAIL=alex.chen@example.com
export GIT_COMMITTER_NAME="Alex Chen" GIT_COMMITTER_EMAIL=alex.chen@example.com
work=$(mktemp -d "${TMPDIR:-/tmp}/allinoneime-ratchet-fixtures-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
failures=0 cases=0 n=0

# decoy: a fresh repository ($decoy), as a caller's is in the middle of a commit: one commit, a change staged, a file
# untracked.
decoy() {
    n=$((n + 1))
    decoy="$work/decoy$n"
    git init -q "$decoy"
    echo "a caller's file" > "$decoy/README"
    git -C "$decoy" add README
    git -C "$decoy" commit -q -m "The caller's commit"
    echo "a change being committed" > "$decoy/staged.txt"
    git -C "$decoy" add staged.txt
    echo "not added" > "$decoy/untracked.txt"
}
# snapshot: the decoy as files and git's records, read without writing anything (no `git status`: it may refresh the
# index).
snapshot() {
    echo "HEAD: $(cat "$decoy/.git/HEAD")"
    git -C "$decoy" for-each-ref --format='%(refname) %(objectname)'
    echo "index: $(cksum < "$decoy/.git/index")"
    echo "config:"; cat "$decoy/.git/config"
    echo "objects: $(cd "$decoy/.git/objects" && find . -type f | LC_ALL=C sort | tee "$work/objects" | wc -l | tr -d ' ')" \
        "($(cksum < "$work/objects"))"
    echo "files:"; (cd "$decoy" && find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | while IFS= read -r f; do
        echo "$f $(cksum < "$f")"; done)
}
# run OUT VAR=VALUE…: check-ratchet-test.sh from the decoy's root (where `make lint` runs), with these variables;
# its status, and its verdicts (its "✔"/"✘" lines and its last line, not the indented details: commits) in OUT.
run() {
    out=$1; shift
    status=0
    (cd "$decoy" && env "$@" "$fixtures") > "$out.log" 2>&1 || status=$?
    { grep -E '^(✔|✘) ' "$out.log" || true; tail -n 1 "$out.log"; echo "status $status"; } > "$out"
}

# The verdicts without any variable, the ones each case must match (today's, whatever they are).
decoy
run "$work/control"

# expect_untouched NAME VAR SUFFIX: the fixtures, run with VAR exported naming a fresh decoy (its path, then SUFFIX:
# absolute, as git exports it), leave the decoy as it was, with the control's verdicts.
expect_untouched() {
    name=$1 var=$2 suffix=$3
    cases=$((cases + 1))
    decoy
    snapshot > "$work/before"
    run "$work/verdicts" "$var=$decoy$suffix"
    snapshot > "$work/after"
    if ! cmp -s "$work/before" "$work/after"; then
        echo "✘ $name: the caller's repository changed:"
        diff "$work/before" "$work/after" | sed -n '1,40s/^/    /p'
        failures=$((failures + 1))
    elif ! cmp -s "$work/control" "$work/verdicts"; then
        echo "✘ $name: the fixtures' verdicts differ from those without the variable:"
        diff "$work/control" "$work/verdicts" | sed 's/^/    /'
        failures=$((failures + 1))
    else
        echo "✔ $name"
    fi
}

expect_untouched "GIT_DIR exported (a hook of a linked worktree, a wrapper run with --git-dir): the caller's repository untouched" \
    GIT_DIR /.git
expect_untouched "GIT_INDEX_FILE exported (as git gives a pre-commit hook): the caller's index untouched" \
    GIT_INDEX_FILE /.git/index
expect_untouched "GIT_OBJECT_DIRECTORY exported: the caller's objects untouched" \
    GIT_OBJECT_DIRECTORY /.git/objects

if [ "$failures" -gt 0 ]; then
    echo "check-ratchet-fixtures-test: $failures of $cases cases failed"
    exit 1
fi
echo "check-ratchet-fixtures-test: all $cases cases pass"
