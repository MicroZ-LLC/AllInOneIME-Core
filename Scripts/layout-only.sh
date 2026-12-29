#!/bin/sh
# Whether COMMIT only lays its parent's Swift code out anew: its FOLDERs hold what `make format` makes of the parent's with
# COMMIT's .swift-format, byte for byte, and in its SwiftLint baseline no file has more violations of a rule than in the
# parent's, but for the two rules on length, whose violations are all ones that SwiftLint finds in COMMIT's code
# with its parent's .swiftlint.yml (Scripts/swiftlint.sh). Exits with 0 if so. Run by Scripts/check-ratchet.sh.
#
#   Scripts/layout-only.sh COMMIT LINT_BASELINE FOLDER...
set -eu
scripts=$(cd "$(dirname "$0")" && pwd)
commit=$1 lint_baseline=$2
shift 2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/before" "$tmp/after"
git archive "$commit^" -- .swiftlint.yml "$lint_baseline" "$@" | tar -x -C "$tmp/before"
git archive "$commit" -- .swift-format "$lint_baseline" "$@" | tar -x -C "$tmp/after"
python3 - "$tmp/before/$lint_baseline" "$tmp/after/$lint_baseline" <<'EOF'
import collections, json, sys
LENGTH = {"function_body_length", "type_body_length"}
found = lambda path: collections.Counter(
    (e["violation"]["location"]["file"], e["violation"]["ruleIdentifier"]) for e in json.load(open(path)))
sys.exit(any(rule not in LENGTH for _, rule in found(sys.argv[2]) - found(sys.argv[1])))
EOF

cp "$tmp/after/$lint_baseline" "$tmp/submitted.json"
cp "$tmp/before/.swiftlint.yml" "$tmp/after/"
(cd "$tmp/after" && "$scripts/swiftlint.sh" --write-baseline >&2)
python3 - "$tmp/submitted.json" "$tmp/after/.swiftlint.baseline.json" <<'EOF'
import collections, json, sys
LENGTH = {"function_body_length", "type_body_length"}
found = lambda path: collections.Counter(
    (e["violation"]["location"]["file"], e["violation"]["ruleIdentifier"], e["text"])
    for e in json.load(open(path)) if e["violation"]["ruleIdentifier"] in LENGTH)
unfounded = found(sys.argv[1]) - found(sys.argv[2])
for file, rule, text in sorted(unfounded):
    print(f"layout-only: {file}: {rule} in the baseline, but SwiftLint finds none: {text.strip()}", file=sys.stderr)
sys.exit(bool(unfounded))
EOF

cd "$tmp/before"
for _ in 1 2; do
    swift format --in-place --recursive --parallel --configuration ../after/.swift-format "$@"
done
for folder in "$@"; do
    diff -rq "$folder" "../after/$folder" >&2
done
