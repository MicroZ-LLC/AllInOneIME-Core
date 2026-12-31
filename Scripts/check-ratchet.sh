#!/bin/sh
# The size ratchet: keeps the shipped Swift files (the folders given, default Sources) from growing past what one person
# can review, without a rewrite first. A file's size is its lines of code: lines that aren't blank or only a comment (so
# explaining code never counts against it). A file may have at most LIMIT of them; the files over it today are listed
# in the list (--list, default Scripts/oversized-files.txt) with their size, and may not grow past it. A file that
# shrank is locked in at its new size with --update (the script says when); nothing here ever raises a number. With
# --base REF (CI: the PR's base) it also checks that the baselines themselves only went down: no listed file's number
# raised; no path listed that REF's list lacks, unless git sees it as a file REF's list names, renamed (git diff -M;
# a file moved with a plain `mv` once its new path is staged, which the check says when it isn't) and gone from its
# old path (a file there again keeps that path's line), at no more than
# that file's number (so a new file can't take the line of one deleted or gone under the limit); no more files or
# lines listed in all; and no SwiftLint violation in the SwiftLint baseline (--lint-baseline, default
# .swiftlint.baseline.json) that REF's lacks (a moved file is fine).
# Laying the code out anew makes files and functions longer. A commit since REF that does only that, with the baselines
# recorded anew in it, says so in its message, on a line "Layout-only: yes"; when Scripts/layout-only.sh finds that it is
# true, the baselines are compared with that commit's instead of REF's, and its parent's with those where it left REF;
# its own list must have the exact sizes of the code it laid out, or a later commit could grow a file up to them. So
# a release branch with such a commit in it still passes against a mainline without it.
# Every path is relative to the current directory, the root of the repository it checks: this repository's
# `make ratchet` (part of `make lint`; `make lint LINT_BASE=REF` passes --base) runs it here, and the macOS shell runs
# this same copy (from its checkout of this package) in its own root, with its own folders and list.
#
#   Scripts/check-ratchet.sh [OPTIONS] [FOLDER ...]             check
#   Scripts/check-ratchet.sh [OPTIONS] --update [FOLDER ...]    lower the numbers of files that shrank, drop those back
#                                                               under LIMIT
#   Scripts/check-ratchet.sh [OPTIONS] --base REF [FOLDER ...]  check, and that the baselines didn't grow since REF (a
#                                                               git commit or branch)
#   Scripts/check-ratchet.sh [OPTIONS] --report [FOLDER ...]    "PATH RECORDED NOW" for each listed file (the weekly
#                                                               health report)
# OPTIONS: --list FILE (default Scripts/oversized-files.txt), --lint-baseline FILE (default .swiftlint.baseline.json).
set -eu
scripts=$(cd "$(dirname "$0")" && pwd)
LIMIT=400
list=Scripts/oversized-files.txt
lint_baseline=.swiftlint.baseline.json
usage() {
    echo "usage: $0 [--list FILE] [--lint-baseline FILE] [--update | --base REF | --report] [FOLDER ...]" >&2
    exit 2
}

mode=check
while [ $# -gt 0 ]; do
    case $1 in
    --update | --report) mode=$1; shift ;;
    --base) [ $# -ge 2 ] || usage; mode=--base base=$2; shift 2 ;;
    --list) [ $# -ge 2 ] || usage; list=$2; shift 2 ;;
    --lint-baseline) [ $# -ge 2 ] || usage; lint_baseline=$2; shift 2 ;;
    --) shift; break ;;
    -*) usage ;;
    *) break ;;
    esac
done
# Paths in the repository only: --base reads the same path at the base, and an absolute one has none there (the file
# would then be compared with itself).
for f in "$list" "$lint_baseline"; do
    case $f in /*) echo "check-ratchet: $f: give a path in the repository, not an absolute one" >&2; exit 2 ;; esac
done
[ $# -gt 0 ] || set -- Sources
for folder in "$@"; do
    [ -d "$folder" ] || { echo "check-ratchet: no folder $folder here (run it from its repository's root)" >&2; exit 2; }
done
[ -f "$list" ] || { echo "check-ratchet: no list $list here (run it from the repository's root)" >&2; exit 2; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# "SIZE PATH" for every file in scope, by lines of code.
find "$@" -name '*.swift' -type f | LC_ALL=C sort | while IFS= read -r file; do
    awk -v file="$file" '
        { line = $0; sub(/^[ \t]+/, "", line) }
        block { if (index(line, "*/")) block = 0; next }
        line == "" || line ~ /^\/\// { next }
        line ~ /^\/\*/ { if (!index(substr(line, 3), "*/")) block = 1; next }
        { n++ }
        END { print n + 0, file }' "$file"
done >"$tmp/now"

# A list's "SIZE PATH" lines, without its comments.
entries() { grep -v -e '^#' -e '^[[:space:]]*$' "$1" || true; }
entries "$list" >"$tmp/listed"

if [ "$mode" = --report ]; then
    awk 'NR == FNR { now[$2] = $1; next } { print $2, $1, ($2 in now) ? now[$2] : "gone" }' "$tmp/now" "$tmp/listed"
    exit 0
fi

# Today's sizes against the list: "fail MESSAGE" for each file over its number, "keep SIZE PATH" for each file still
# over the limit (its new number), and "shrank" if any number can go down or any line can go.
awk -v limit="$LIMIT" -v list="$list" -v listed="$tmp/listed" '
    BEGIN { while ((getline entry < listed) > 0) { split(entry, f, " "); allowed[f[2]] = f[1] } }
    {
        size = $1; path = $2; seen[path] = 1
        if (path in allowed) {
            if (size > allowed[path])
                printf "fail %s grew to %d lines of code, past its %d (it is over the limit, %d): make it smaller\n", path, size, allowed[path], limit
            else {
                if (size > limit) print "keep", size, path
                if (size < allowed[path] || size <= limit) shrank = 1
            }
        } else if (size > limit)
            printf "fail %s has %d lines of code, over the limit (%d): split it (only renamed it? rename it in %s)\n", path, size, limit, list
    }
    END { for (path in allowed) if (!(path in seen)) shrank = 1; if (shrank) print "shrank" }' "$tmp/now" >"$tmp/result"
sed -n 's/^fail //p' "$tmp/result" >"$tmp/failures"

if [ "$mode" = --update ]; then
    if [ -s "$tmp/failures" ]; then
        sed 's/^/check-ratchet: /' "$tmp/failures" >&2
        echo "check-ratchet: fix these first: --update only lowers numbers" >&2
        exit 1
    fi
    { grep '^#' "$list"; sed -n 's/^keep //p' "$tmp/result" | LC_ALL=C sort -k2; } >"$tmp/new"
    cp "$tmp/new" "$list"
    echo "check-ratchet: $list updated: $(entries "$list" | wc -l | tr -d ' ') files over $LIMIT lines of code"
    exit 0
fi

status=0
if [ -s "$tmp/failures" ]; then
    sed 's/^/check-ratchet: /' "$tmp/failures" >&2
    status=1
fi

if [ "$mode" = --base ]; then
    if ! git rev-parse --verify --quiet "$base^{commit}" >/dev/null; then
        echo "check-ratchet: no commit $base to compare the baselines with" >&2
        exit 2
    fi
    layout=$(git log -1 --no-merges --format=%H --grep='^Layout-only: yes$' "$base..HEAD")
    if [ -n "$layout" ] && "$scripts/layout-only.sh" "$layout" "$lint_baseline" "$@"; then
        fork=$(git merge-base "$base" "$layout^")
        git worktree add --quiet --detach "$tmp/before" "$layout^"
        (cd "$tmp/before" && "$scripts/check-ratchet.sh" --list "$list" --lint-baseline "$lint_baseline" --base "$fork" "$@") ||
            status=1
        git worktree remove --force "$tmp/before"
        [ "$status" -eq 0 ] || echo "check-ratchet: the above is about $layout^, before the code was laid out anew" >&2
        git worktree add --quiet --detach "$tmp/laid-out" "$layout"
        (cd "$tmp/laid-out" && "$scripts/check-ratchet.sh" --list "$list" --lint-baseline "$lint_baseline" "$@") || {
            echo "check-ratchet: the above is about $layout: its $list must have the sizes of the code it laid out" >&2
            status=1
        }
        git worktree remove --force "$tmp/laid-out"
        echo "check-ratchet: $layout only lays the code out anew: the baselines are compared with its own, not $base's"
        base=$layout
    fi
fi

if [ "$mode" = --base ]; then
    # A base from before the ratchet has no baselines: nothing to compare.
    git show "$base:./$list" >"$tmp/was.txt" 2>/dev/null || cp "$list" "$tmp/was.txt"
    entries "$tmp/was.txt" >"$tmp/was"
    # The renames since the base as git sees them, "RSCORE OLD NEW": base and working tree, as the sizes and the list
    # are read; -M, whatever the machine's diff.renames says. No -C or -B: a file still there was not renamed, so a
    # file that only went under the limit leaves its line to no one. git sees only the files it tracks: a file moved
    # with a plain `mv` is a rename once its new path is staged (`git add`), so a new path that is still untracked
    # (in the folders checked, not in the index) is named as such.
    git -c core.quotePath=false diff -M --name-status --diff-filter=R "$base" -- >"$tmp/renames"
    git -c core.quotePath=false ls-files --others -- "$@" >"$tmp/untracked"
    awk -v base="$base" '
        # The first inputs are told by their names, not by NR == FNR: with an empty list at the base, that test holds
        # for the next input as well. (No apostrophe in here: this is inside the single-quoted awk program.)
        FILENAME == ARGV[1] { was[$2] = $1; files0++; lines0 += $1; next }
        FILENAME == ARGV[2] { from[$3] = $2; next }
        FILENAME == ARGV[3] { untracked[$0] = 1; next }
        FILENAME == ARGV[4] { here[$2] = 1; next }
        {
            files1++; lines1 += $1
            # A path the base listed keeps its own number; a new one only that of the listed file renamed to it, once
            # that file is gone from its path: a file there again (untracked, so git still sees the rename) keeps it.
            if ($2 in was) old = $2
            else if (($2 in from) && (from[$2] in was) && !(from[$2] in here)) old = from[$2]
            else if (($2 in from) && (from[$2] in was)) {
                printf "  %s: %d, new: renamed from %s, and a file is there again, which keeps that line\n", $2, $1, from[$2]
                next
            } else {
                printf "  %s: %d, new: the list at %s names neither it nor a file git sees renamed to it%s\n",
                    $2, $1, base, (($2 in untracked) ? " (it is untracked: git sees a file moved with mv as" \
                    " renamed once it is staged, git add it)" : "")
                next
            }
            if ($1 > was[old]) printf "  %s: %d, was %d%s\n", $2, $1, was[old], (old == $2 ? "" : " as " old)
        }
        END { if (files1 > files0) printf "  %d files listed, were %d\n", files1, files0
              if (lines1 > lines0) printf "  %d lines listed in all, were %d\n", lines1, lines0 }' \
        "$tmp/was" "$tmp/renames" "$tmp/untracked" "$tmp/now" "$tmp/listed" >"$tmp/raised"
    if [ -s "$tmp/raised" ]; then
        echo "check-ratchet: $list went up since $base:" >&2
        cat "$tmp/raised" >&2
        status=1
    fi
    git show "$base:./$lint_baseline" >"$tmp/lint" 2>/dev/null || cp "$lint_baseline" "$tmp/lint"
    python3 - "$tmp/lint" "$lint_baseline" >"$tmp/added" <<'EOF'
import collections, json, sys
# A violation is its rule and its line's text: its file and line number may change (the file moved, code above it).
count = lambda path: collections.Counter((e["violation"]["ruleIdentifier"], e["text"]) for e in json.load(open(path)))
old, new = count(sys.argv[1]), count(sys.argv[2])
for (rule, text), n in sorted(new.items()):
    if n > old[(rule, text)]:
        print(f"  {rule}: {text.strip()[:100]}")
EOF
    if [ -s "$tmp/added" ]; then
        echo "check-ratchet: $lint_baseline has violations $base's lacks; fix them instead:" >&2
        cat "$tmp/added" >&2
        status=1
    fi
fi

# A file that shrank has its number lowered in the same change, or it could grow back to the old number later unseen.
if [ "$mode" != --update ] && grep -q '^shrank$' "$tmp/result"; then
    echo "check-ratchet: files shrank or went under the limit; lock that in with make lint-baseline (check-ratchet.sh --update) and commit $list" >&2
    status=1
fi
[ $status -eq 0 ] || exit 1
echo "check-ratchet: no file grew ($(wc -l <"$tmp/listed" | tr -d ' ') listed over $LIMIT lines of code)"
