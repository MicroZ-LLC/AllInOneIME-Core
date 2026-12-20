# Rules for working on AllInOneIME Core

The rules are https://github.com/MicroZ-LLC/AllInOneIME/blob/mainline/AGENTS.md: read it first (`gh api
repos/MicroZ-LLC/AllInOneIME/contents/AGENTS.md -H 'Accept: application/vnd.github.raw'`; the review workflow puts a
copy in `.github/review/AGENTS.md`). It is the one source of the rules for both repositories: nothing here adds to them
or changes them. Where it says `Core/`, it means this repository.

This repository's own commands: `make lint` (the static checks, against their baselines), `make test` (the core's
build for iOS and in release, then its tests, offline; on Linux `Scripts/test.sh`), `make check` (both: the gate CI's
"Quality gate" runs on every PR) and `make strings` (the String Catalog in step with the code).

## Comments

Rule 21 of those rules, as this repository's `make lint` checks it:

21. **Code explains itself**: names, types and small functions say what the code does and why. No code comments:
    code is the source of truth. `make lint` fails on any Swift comment (Scripts/check-no-comments.py); only tool
    directives such as `// swift-tools-version` and `// swiftlint:` stay. Where code is hard to follow, make the code
    clearer (rename, extract, add a type), never add a comment. **(checked: `make lint`)**
    *Why: the owner, 2026-12-19: code is the source of truth.*
