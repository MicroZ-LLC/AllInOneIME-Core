#!/bin/sh
# Scripts/check-ratchet.sh --base against small repositories of real commits: since the base, the list of oversized
# files may only go down, and a path it names that the base's list didn't is only a file the base's list named under
# another path, renamed (as git sees it), at no more than that file's number. So a new oversized file can't take the
# line of a file that was deleted or went under the limit, however the totals come out ("caught"), and a file renamed
# with its line renamed passes ("allowed"). A file moved in the working tree and not staged yet is that rename too, or
# is named as untracked ("unstaged"). Run by `make lint`.
#
#   Scripts/check-ratchet-test.sh
set -eu
script="$(cd "$(dirname "$0")" && pwd)/check-ratchet.sh"
work=$(mktemp -d "${TMPDIR:-/tmp}/allinoneime-ratchet-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
# The fixtures are repositories of their own: none of the caller's repository variables reaches them (a hook's
# GIT_INDEX_FILE, a wrapper's GIT_DIR: `git add` and `git commit` would write to the caller's index and branch;
# check-ratchet-fixtures-test.sh).
for var in $(git rev-parse --local-env-vars); do unset "$var"; done
# The fixtures' commits: a made-up author, and none of this machine's git settings (hooks, signing, rename detection).
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Alex Chen" GIT_AUTHOR_EMAIL=alex.chen@example.com
export GIT_COMMITTER_NAME="Alex Chen" GIT_COMMITTER_EMAIL=alex.chen@example.com
failures=0 cases=0 n=0

# code NAME N: a Swift file of N lines of code. NAME is in every line, so files of different names share no line and
# git sees no rename between them; the same NAME, more or fewer lines, is the same file grown or shrunk.
code() { awk -v name="$1" -v n="$2" 'BEGIN { for (i = 1; i <= n; i++) printf "let %s%d = %d\n", name, i, i }'; }
# list "SIZE PATH" ...: the repository's Scripts/oversized-files.txt.
list() { { echo '# The oversized files: "SIZE PATH".'; printf '%s\n' "$@"; } > Scripts/oversized-files.txt; }
commit() { git add -A && git commit -q -m "$1"; }
# start: a fresh repository, the current folder, whose one commit ($base) lists Sources/Dropped.swift (500 lines of
# code) and Sources/Other.swift (450); Sources/Small.swift (20) is under the limit. Rename detection is off in its
# settings, as a machine's own may have it: what the script needs of git, it asks for.
start() {
    n=$((n + 1))
    mkdir -p "$work/$n/Sources" "$work/$n/Scripts"
    cd "$work/$n"
    git init -q .
    git config diff.renames false
    code dropped 500 > Sources/Dropped.swift
    code other 450 > Sources/Other.swift
    code small 20 > Sources/Small.swift
    list "500 Sources/Dropped.swift" "450 Sources/Other.swift"
    echo '[]' > .swiftlint.baseline.json
    echo 'included: [Sources]' > .swiftlint.yml
    commit "The base"
    base=$(git rev-parse HEAD)
}
# expect pass NAME | expect fail NAME PATH: the script with --base $base, on the repository as it is now, passes; or
# fails (status 1) and names PATH.
expect() {
    cases=$((cases + 1))
    status=0
    "$script" --base "$base" Sources > "$work/out" 2>&1 || status=$?
    if [ "$1" = pass ] && [ "$status" -eq 0 ]; then
        echo "✔ $2"
    elif [ "$1" = fail ] && [ "$status" -eq 1 ] && grep -qF "$3" "$work/out"; then
        echo "✔ $2"
    else
        if [ "$1" = pass ]; then echo "✘ $2: exit $status, not 0"; else echo "✘ $2: exit $status, not 1 naming $3"; fi
        sed 's/^/    /' "$work/out"
        failures=$((failures + 1))
    fi
}

# MARK: - Caught: a file the base's list didn't name, in another's place

start
git rm -q Sources/Dropped.swift
code newcomer 500 > Sources/Newcomer.swift
list "500 Sources/Newcomer.swift" "450 Sources/Other.swift"
commit "A new file in a deleted file's line"
expect fail "caught: a new file takes a deleted file's line, at its number" Sources/Newcomer.swift

start
git rm -q Sources/Dropped.swift
code newcomer 450 > Sources/Newcomer.swift
list "450 Sources/Newcomer.swift" "450 Sources/Other.swift"
commit "A new file in a deleted file's line"
expect fail "caught: a new file takes a deleted file's line, under its number" Sources/Newcomer.swift

start
git rm -q Sources/Dropped.swift
commit "Drop a file"
code newcomer 500 > Sources/Newcomer.swift
list "500 Sources/Newcomer.swift" "450 Sources/Other.swift"
commit "A new file"
expect fail "caught: a file deleted in one commit, a new file in its line in the next" Sources/Newcomer.swift

start
code dropped 390 > Sources/Dropped.swift
code newcomer 480 > Sources/Newcomer.swift
list "480 Sources/Newcomer.swift" "450 Sources/Other.swift"
commit "A new file in the line of a file that went under the limit"
expect fail "caught: a new file takes the line of a file that went under the limit" Sources/Newcomer.swift

start
git mv Sources/Dropped.swift Sources/Renamed.swift
code dropped 520 > Sources/Renamed.swift
code other 430 > Sources/Other.swift
list "520 Sources/Renamed.swift" "430 Sources/Other.swift"
commit "A renamed file grows, another shrinks as much"
expect fail "caught: a renamed file's number goes up, another file's going down as much" Sources/Renamed.swift

# MARK: - Allowed: what passed before, and still must

start
code small 30 > Sources/Small.swift
commit "A small file grows, under the limit"
expect pass "allowed: the list unchanged"

start
git mv Sources/Dropped.swift Sources/Renamed.swift
list "500 Sources/Renamed.swift" "450 Sources/Other.swift"
commit "Rename a file"
expect pass "allowed: a file renamed, its line renamed"

start
git mv Sources/Dropped.swift Sources/Renamed.swift
code dropped 480 > Sources/Renamed.swift
list "480 Sources/Renamed.swift" "450 Sources/Other.swift"
commit "Rename a file, and shrink it"
expect pass "allowed: a file renamed and smaller, its line renamed and lowered"

start
git mv Sources/Dropped.swift Sources/Renamed.swift
list "500 Sources/Renamed.swift" "450 Sources/Other.swift"
commit "Rename a file"
code small 30 > Sources/Small.swift
commit "A small file grows, under the limit"
expect pass "allowed: a file renamed in an earlier commit than the last"

start
git mv Sources/Dropped.swift Sources/Renamed.swift
git rm -q Sources/Other.swift
list "500 Sources/Renamed.swift"
commit "Rename a file, delete another"
expect pass "allowed: a file renamed, another deleted, both lines updated"

start
code other 430 > Sources/Other.swift
list "500 Sources/Dropped.swift" "430 Sources/Other.swift"
commit "Shrink a file"
expect pass "allowed: a number lowered"

start
git rm -q Sources/Dropped.swift
list "450 Sources/Other.swift"
commit "Delete a file"
expect pass "allowed: a deleted file's line dropped"

start
code dropped 390 > Sources/Dropped.swift
list "450 Sources/Other.swift"
commit "A file goes under the limit"
expect pass "allowed: the line of a file that went under the limit dropped"

# MARK: - Caught before: a number raised

start
code other 460 > Sources/Other.swift
list "500 Sources/Dropped.swift" "460 Sources/Other.swift"
commit "A file grows, its number raised"
expect fail "caught: a number raised" Sources/Other.swift

# MARK: - A commit that only lays all code out anew

# The formatter here is a stand-in for `swift format`: it breaks the first ten constants of each file in two lines.
mkdir "$work/bin"
cat > "$work/bin/swift" <<'EOF'
#!/bin/sh
for folder; do :; done
find "$folder" -name '*.swift' -type f | while IFS= read -r file; do
    awk '/^let [a-z]+([1-9]|10) = / { sub(/ = /, " =\n    ") } { print }' "$file" > "$file.new" && mv "$file.new" "$file"
done
EOF
chmod +x "$work/bin/swift"
PATH="$work/bin:$PATH"
# The SwiftLint here is a stand-in too, where Scripts/swiftlint.sh keeps the one it downloaded: it finds one function
# too long, in Sources/Other.swift, once that is laid out anew; with "strict" in .swiftlint.yml, one in Small.swift.
export ALLINONEIME_TOOL_CACHE="$work/tools"
version=$(sed -n 's/^VERSION=//p' "$(dirname "$script")/swiftlint.sh")
mkdir -p "$work/tools/swiftlint-$version"
cat > "$work/tools/swiftlint-$version/swiftlint" <<'EOF'
#!/bin/sh
for baseline; do :; done
if grep -q strict .swiftlint.yml; then
    printf '[{"text": "let other1 =", "violation": {"ruleIdentifier": "function_body_length", "location": {"file": "Sources/Small.swift", "line": 1}}}]\n'
elif grep -q '^let other1 =$' Sources/Other.swift; then
    printf '[{"text": "let other1 =", "violation": {"ruleIdentifier": "function_body_length", "location": {"file": "Sources/Other.swift", "line": 1}}}]\n'
else
    echo '[]'
fi > "$baseline"
EOF
chmod +x "$work/tools/swiftlint-$version/swiftlint"
cp "$work/tools/swiftlint-$version/swiftlint" "$work/tools/swiftlint-$version/swiftlint-static"
# violation RULE [FILE]: a SwiftLint baseline with one violation of RULE, in FILE.
violation() {
    printf '[{"text": "let other1 =", "violation": {"ruleIdentifier": "%s", "location": {"file": "%s"}}}]\n' \
        "$1" "${2:-Sources/Other.swift}" > .swiftlint.baseline.json
}
# lay_out: .swift-format, all code laid out by it, and the numbers raised to the new sizes.
lay_out() {
    echo '{}' > .swift-format
    swift format Sources
    list "510 Sources/Dropped.swift" "460 Sources/Other.swift"
}

# commit_layout SUBJECT: a commit whose message says that it only lays the code out.
commit_layout() { commit "$1

Layout-only: yes"; }

start
lay_out
violation function_body_length
commit_layout "Lay out all code anew"
expect pass "allowed: numbers and lengths raised by the change that only lays the code out anew"

base=$(git rev-parse HEAD)
code extra 5 >> Sources/Other.swift
list "510 Sources/Dropped.swift" "465 Sources/Other.swift"
commit "A file grows, its number raised, after that change"
expect fail "caught: a number raised after the change that lays the code out" Sources/Other.swift

start
lay_out
list "500 Sources/Dropped.swift" "450 Sources/Other.swift"
commit_layout "Lay out all code anew, the list left as it was"
expect fail "caught: a file past its number in the change that lays the code out" Sources/Other.swift

start
lay_out
list "510 Sources/Dropped.swift" "490 Sources/Other.swift"
commit_layout "Lay out all code anew, a number above its file's size"
expect fail "caught: a number above its file's size in the change that lays the code out" "files shrank"

code extra 25 >> Sources/Other.swift
commit "A file grows up to that number"
expect fail "caught: a file grown to a number the layout set above its size" "must have the sizes"

start
lay_out
violation function_body_length Sources/Small.swift
commit_layout "Lay out all code anew, with a length nobody finds"
expect fail "caught: a length in the baseline of the change that lays the code out, but not in its code" "SwiftLint finds none"

start
lay_out
echo '# strict' >> .swiftlint.yml
violation function_body_length Sources/Small.swift
commit_layout "Lay out all code anew, with a stricter rule on length"
expect fail "caught: a length found only by the rules of the change that lays the code out" "SwiftLint finds none"

start
lay_out
violation force_unwrapping
commit_layout "Lay out all code anew, with another rule's violation"
expect fail "caught: another rule's violation in the change that lays the code out" force_unwrapping

start
violation force_unwrapping Sources/Small.swift
commit "A violation"
base=$(git rev-parse HEAD)
lay_out
violation force_unwrapping
commit_layout "Lay out all code anew, with a violation in another one's place"
expect fail "caught: a violation in another one's place in the change that lays the code out" Sources/Other.swift

start
lay_out
sed 's/small20 = 20/small20 = 21/' Sources/Small.swift > "$work/changed" && cp "$work/changed" Sources/Small.swift
commit_layout "Lay out all code anew, and change some"
expect fail "caught: a number raised in a change that lays the code out and changes some" Sources/Other.swift

start
lay_out
code newcomer 20 > Sources/Newcomer.swift
commit_layout "Lay out all code anew, and add a file"
expect fail "caught: a number raised in a change that lays the code out and adds a file" Sources/Other.swift

start
lay_out
commit "Lay out all code anew, and not say so"
expect fail "caught: numbers raised by a layout that its commit's message doesn't name" Sources/Other.swift

# The base's own numbers, then a layout, then more work: a release branch on its way into mainline.
start
code more 3 >> Sources/Small.swift
commit "Work before the layout"
lay_out
commit_layout "Lay out all code anew"
code dropped 9 > Sources/Dropped.swift
list "460 Sources/Other.swift"
commit "Work after the layout"
expect pass "allowed: a layout among other commits, no number raised by those"

code extra 5 >> Sources/Other.swift
list "465 Sources/Other.swift"
commit "A file grows after the layout"
expect fail "caught: a number raised after the layout, the base before it" Sources/Other.swift

start
code extra 5 >> Sources/Other.swift
list "500 Sources/Dropped.swift" "455 Sources/Other.swift"
commit "A file grows before the layout"
lay_out
list "510 Sources/Dropped.swift" "465 Sources/Other.swift"
commit_layout "Lay out all code anew"
expect fail "caught: a number raised before the layout, in the same change" "Sources/Other.swift: 455, was 450"

start
echo '{}' > .swift-format
commit "A layout of an older formatter"
base=$(git rev-parse HEAD)
lay_out
commit_layout "Lay out all code anew, as the new formatter does"
expect pass "allowed: a second layout, the base with .swift-format already"

# MARK: - In the working tree: a file moved, not staged yet ("unstaged:")

# `make lint LINT_BASE=REF` reads the sizes and the list from the working tree, as they are before anything is staged
# (review of #23, F5). A file moved with a plain `mv` and its line renamed is the same file renamed, so either the check
# passes, as it does for `git mv`, or it fails saying why: the destination is untracked, and the rename counts once it is
# staged (`git add`). A plain "new" (today's message) tells nobody what to do. The controls: the same move staged
# passes, and an untracked new file in a deleted file's line, or a moved file that grows, is still caught.
# expect_unstaged NAME PATH: the script with --base $base passes; or fails (status 1) naming PATH and saying that it is
# untracked, or that it is to be staged.
expect_unstaged() {
    cases=$((cases + 1))
    status=0
    "$script" --base "$base" Sources > "$work/out" 2>&1 || status=$?
    if [ "$status" -eq 0 ]; then
        echo "✔ $1 (passes)"
    elif [ "$status" -eq 1 ] && grep -F "$2" "$work/out" | grep -Eqi 'untracked|git add|stage'; then
        echo "✔ $1 (fails, saying $2 is untracked or to be staged)"
    else
        echo "✘ $1: exit $status, not 0, nor 1 naming $2 as untracked or to be staged (git add)"
        sed 's/^/    /' "$work/out"
        failures=$((failures + 1))
    fi
}

start
mv Sources/Dropped.swift Sources/Renamed.swift
list "500 Sources/Renamed.swift" "450 Sources/Other.swift"
expect_unstaged "unstaged: a file moved with mv, its line renamed, nothing staged" Sources/Renamed.swift

start
mv Sources/Dropped.swift Sources/Renamed.swift
code dropped 480 > Sources/Renamed.swift
list "480 Sources/Renamed.swift" "450 Sources/Other.swift"
expect_unstaged "unstaged: a file moved with mv and smaller, its line renamed and lowered, nothing staged" Sources/Renamed.swift

start
git mv Sources/Dropped.swift Sources/Renamed.swift
list "500 Sources/Renamed.swift" "450 Sources/Other.swift"
expect pass "unstaged: a file moved with git mv (staged), its line renamed, not committed (control)"

start
mv Sources/Dropped.swift Sources/Renamed.swift
list "500 Sources/Renamed.swift" "450 Sources/Other.swift"
git add -A
expect pass "unstaged: a file moved with mv, then staged (git add -A), not committed (control)"

start
rm Sources/Dropped.swift
code newcomer 500 > Sources/Newcomer.swift
list "500 Sources/Newcomer.swift" "450 Sources/Other.swift"
expect fail "unstaged: an untracked new file takes a deleted file's line: caught (control)" Sources/Newcomer.swift

start
mv Sources/Dropped.swift Sources/Renamed.swift
code dropped 520 > Sources/Renamed.swift
list "520 Sources/Renamed.swift" "450 Sources/Other.swift"
expect fail "unstaged: a file moved with mv grows, its line renamed and raised: caught (control)" Sources/Renamed.swift

if [ "$failures" -gt 0 ]; then
    echo "check-ratchet-test: $failures of $cases cases failed"
    exit 1
fi
echo "check-ratchet-test: all $cases cases pass"
