# Rules for working on AllInOneIME Core

The rules are https://github.com/MicroZ-LLC/AllInOneIME/blob/mainline/AGENTS.md: read it first (`gh api
repos/MicroZ-LLC/AllInOneIME/contents/AGENTS.md -H 'Accept: application/vnd.github.raw'`; the review workflow puts a
copy in `.github/review/AGENTS.md`). It is the one source of the rules for both repositories: nothing here adds to them
or changes them. Where it says `Core/`, it means this repository.

This repository's own commands: `make lint` (the static checks, against their baselines), `make test` (the core's
build for iOS and in release, then its tests, offline; on Linux `Scripts/test.sh`), `make check` (both: the gate CI's
"Quality gate" runs on every PR) and `make strings` (the String Catalog in step with the code).
