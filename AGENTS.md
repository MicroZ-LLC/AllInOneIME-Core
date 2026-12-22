# Rules for working on AllInOneIME Core

The rules are https://github.com/MicroZ-LLC/AllInOneIME/blob/mainline/AGENTS.md: read it first (`gh api
repos/MicroZ-LLC/AllInOneIME/contents/AGENTS.md -H 'Accept: application/vnd.github.raw'`; the review workflow puts a
copy in `.github/review/AGENTS.md`). It is the one source of the rules for both repositories: nothing here adds to them
or changes them. Where it says `Core/`, it means this repository.

This repository's own commands: `make lint` (the static checks, against their baselines), `make test` (the core's
build for iOS and in release, then its tests, offline; on Linux `Scripts/test.sh`), `make check` (both: the gate CI's
"Quality gate" runs on every PR) and `make strings` (the String Catalog in step with the code).

A prompt that asks a model for a format gets a row in `AnswerFormat.all` (Tests/AllInOneIMECoreTests/Acceptance/
AnswerFormatRobustnessTable.swift), which reads it with every deviation models make **(checked: `make test`)**.

## Comments

Rule 21 of those rules, as this repository's `make lint` checks it:

21. **Code explains itself**: names, types and small functions say what the code does and why. No code comments:
    code is the source of truth. `make lint` fails on any Swift comment (Scripts/check-no-comments.py); only tool
    directives such as `// swift-tools-version` and `// swiftlint:` stay. Where code is hard to follow, make the code
    clearer (rename, extract, add a type), never add a comment. **(checked: `make lint`)**
    *Why: the owner, 2026-12-19: code is the source of truth.*

## Bugs, follow-ups and agents

Rules 20, 22 and 23 of those rules; CI's Quality gate checks 20 and 22 on every PR here (repro-check and
follow-up-check, which read the PR's body):

20. **Every bug is reproduced first**, before any fix: a test that fails because of it (written by a separate agent
    where the rules above ask for one). The test is part of the fix's PR: it fails on the PR's base and passes on its
    head, and the PR's body says `Bug fix: yes` and names it (`Reproduction test:`, as
    `.github/pull_request_template.md` shows) **(checked: CI's repro-check builds the PR's tests on the base's code and
    runs them: a named one must fail there, twice, then pass on the head, in the same job)**. What a test can't drive
    directly (the window server, focus, keys, other apps) it reaches through a simulated environment, a fake host that
    plays the app or the system (as the tests' `FakeHost` does). Where a script can reach the real thing, a scripted
    run on a real Mac shows the bug too, with the exact steps and what was seen; where no script can (the Teams or Lark
    magic key, Accessibility), the fake host's test is the reproduction. A crash is reproduced with an exit test
    (`#expect(processExitsWith:)`), so that the run itself doesn't crash. The fix is verified by the same reproduction
    now passing. A bug that can't be reproduced is reported as such, with what was tried; a fix is then only a
    defensive change plus the logging that would catch it next time, said so plainly, and its PR says `Bug fix: no`.
    repro-check runs the Swift tests under `Tests/`, so these say `Bug fix: no` too and name their reproduction in the
    body: a fix of a script, a workflow or the pipeline (reproduced by that script's own offline test); a PR to the
    Mac app that only pins a Core fix (the Core PR carries the test, and its repro-check ran there); a Core PR whose
    bug only a test running the input method shows (the reproduction goes in the Mac app's tests, in the PR that pins
    the fix, which says `yes`). Any other PR that fixes a bug says `yes` (the independent review checks it). A GitHub
    issue for a bug that we (a person or an agent: a review, a bug hunt, the pipeline) found is opened only once it's
    verified real this way, with the reproduction in it; an unverified suspicion stays in the notes, not in the issue
    list.
    *Why: the owner, 2026-11-14: fixes made from a guess came back; a reproduction proves the cause and the fix; the
    issue list holds only real bugs. The owner, 2026-12-19: the failing test goes in the PR, and CI checks it.*

22. **Three tries, then the design.** A PR that fixes a problem a merged PR was meant to fix is a follow-up of it, and
    its body says so: `Follow-up of: #N` (a PR of the other repository: `MicroZ-LLC/AllInOneIME-Core#N` or
    `MicroZ-LLC/AllInOneIME#N`); any other PR says `Follow-up of: none`. Follow-ups of one problem make one chain:
    each names the one before it. The second follow-up in a chain (a follow-up of a follow-up) also says why the last
    fix didn't hold (`Why the last fix didn't hold:`, the cause it missed). At the third, the work stops: it goes on,
    and the PR merges, only once the owner has looked at the design and labelled the PR `owner-design-ok` (only the
    owner adds that label) **(checked: CI's follow-up-check walks the chain through the linked PRs' bodies)**.
    A PR whose behaviour only shows in real apps on screen (Teams, Lark, WeChat, Slack, focus, drafts, AX timing) gets
    the label `needs-manual-verification`. No follow-up PR in that area is merged until the owner has tried it by hand:
    the earlier PR then carries the label `manually-verified` (only the owner adds it; an agent never adds it). The
    Mac mini's on-screen runs come first, but they don't replace the owner's try **(checked: follow-up-check fails a
    follow-up of a PR labelled `needs-manual-verification` that lacks `manually-verified`, or whose label an admin
    didn't add)**.
    *Why: the owner, 2026-12-19: the Teams fix took four PRs (Core #27, #32, #33, #35); a fix that keeps coming back
    is a design problem, and another patch hides it.*

23. **At most three agent jobs at once**, across both repositories and every machine (a pipeline build, a job handed
    to another machine, a coding session on a branch; a job's own helpers are part of it). Small fixes are batched
    into fewer PRs (several small fixes of one area in one PR), not one PR each.
    *Why: the owner, 2026-12-19: each job and each PR loads the one Mac mini (its builds, CI, the reviews) and the
    owner's reading, and parallel PRs on the same code collide.*
