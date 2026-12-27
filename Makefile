# AllInOneIME's core, the package every platform's shell shares (the macOS input method in MicroZ-LLC/AllInOneIME,
# Windows in MicroZ-LLC/AllInOneIME-Windows). This repository is the core's only source; a shell depends on it by URL.
# Nothing here needs `make deps` or the shell's ThirdParty: the core builds no input method and links no librime (the
# shell does), and its tests run offline.
#
#   make lint     the static checks, against today's baselines (CI's lint)
#   make test     its build for iOS and in release, then its tests, offline (CI's core-test on macOS)
#   make check    both: what every change passes (AGENTS.md's gate)
#   make format   lays out Sources/ with Xcode's `swift format`, as `make lint` checks it
#   make strings  the String Catalog (Resources/Localizable.xcstrings) and the keys' names in step with the code

.PHONY: all check lint format format-check test build release check-ios swiftlint ratchet ratchet-test portable strings strings-check \
	strings-test retry-test scope-check no-comments pr-rules lint-baseline redaction-words clean

all: build

build:
	swift build --build-tests

check: lint test

# The static checks, the gate every change passes before it merges (AGENTS.md; CI's quality.yml runs it on each PR):
# the code's format (`format-check`), SwiftLint's rules (.swiftlint.yml) and the size ratchet
# (Scripts/check-ratchet.sh), both against today's baselines so
# that only new problems fail; the core's portability and standalone guards (`portable`); the String Catalog and the
# keys' names in step with the code (`strings-check`); the size ratchet's, the String Catalog tool's and the test
# retry's own tests; which CI test jobs a change runs (Scripts/test-scope.sh, against its table); no comment in any
# Swift file but a tool's directive (`no-comments`, Scripts/check-no-comments.py).
# LINT_BASE=<a commit> (CI: the PR's base) also fails when a baseline went up since it. `make lint-baseline` lowers the
# baselines after a fix.
lint: format-check swiftlint ratchet portable strings-check ratchet-test strings-test retry-test scope-check no-comments pr-rules

# One layout for all shipped code, Xcode's own `swift format` with .swift-format: layout only, its other rules are off.
# `format` runs it twice: a second pass still moves a line now and then, a third none. When a new Xcode's `swift format`
# lays code out otherwise, `format-check` fails for everyone until one commit has the result of `make format` and the
# baselines recorded anew, and says "Layout-only: yes" in its message (Scripts/check-ratchet.sh).
FORMAT_ARGS := --recursive --parallel --configuration .swift-format Sources

format:
	swift format --in-place $(FORMAT_ARGS)
	swift format --in-place $(FORMAT_ARGS)

format-check:
	@swift format lint --strict $(FORMAT_ARGS) || { echo "format-check: run \`make format\`" >&2; exit 1; }

swiftlint:
	Scripts/swiftlint.sh

ratchet:
	Scripts/check-ratchet.sh $(if $(LINT_BASE),--base $(LINT_BASE)) Sources

# Scripts/check-ratchet.sh --base on small repositories of real commits (a file renamed, or a new one in its place), and
# those repositories kept to themselves when git's repository variables are exported (a hook's GIT_INDEX_FILE).
ratchet-test:
	Scripts/check-ratchet-test.sh
	Scripts/check-ratchet-replaced-test.sh
	Scripts/check-ratchet-fixtures-test.sh

# The core stays platform-neutral (Scripts/check-core-portable.sh, and its own tests) and standalone: nothing in it
# reaches above this folder (Scripts/check-core-standalone.sh).
portable:
	Scripts/check-core-portable-test.sh
	Scripts/check-core-portable.sh
	Scripts/check-core-standalone.sh

# The String Catalog tool (Scripts/strings/main.swift) on a fixture core and shell.
strings-test:
	Scripts/strings-test.sh

# Scripts/retry-failed-tests.sh (Scripts/test.sh runs the tests through it) against a fake `swift`.
retry-test:
	Scripts/retry-failed-tests-test.sh

scope-check:
	Scripts/test-scope-test.sh

no-comments:
	python3 -B Scripts/check-no-comments.py --check
	python3 -B Scripts/test_check_no_comments.py

pr-rules:
	python3 -B Scripts/test_check_pr_rules.py

lint-baseline:
	Scripts/swiftlint.sh --write-baseline
	Scripts/check-ratchet.sh --update Sources

# --disable-sandbox: in SwiftPM's plugin sandbox, macOS 27.2 never answers the plugin's first folder listing (its
# Core Services lookup waits for ever: make test-mac hung on the Mac mini runners, 2026-12-13). The plugin is ours.
SWIFT_PLUGIN := --disable-sandbox --allow-writing-to-package-directory
STRINGS_TOOL := swift package $(SWIFT_PLUGIN) strings

# The interface text in languages other than Simplified Chinese and English (those two are in the code): the core's
# String Catalog, Resources/Localizable.xcstrings, keyed by the English text. `make strings` adds the code's new texts
# to it (the Strings plugin, Scripts/strings/main.swift) and writes the catalog's names for the keys ("Espace") for the
# footer's keycaps (Scripts/key-names.py); `make strings-check`, part of `make lint`, fails when one is missing, a
# language in it lacks a translation, or the keys' names are behind. A shell runs the same plugin in its own root for
# its own catalog, with this one as the base.
strings:
	$(STRINGS_TOOL)
	python3 Scripts/key-names.py

strings-check:
	$(STRINGS_TOOL) --check
	python3 Scripts/key-names.py --check

# Sources/AllInOneIMECore/Resources/RedactionWords.txt, the English words the key detector knows, from the pinned copy
# of /usr/share/dict/web2 (Webster's Second International, public domain): a resource of the core, which a shell ships
# in the core's resource bundle (README.md).
redaction-words:
	swift Scripts/make-redaction-words.swift

# The core's tests, offline (Scripts/test.sh: no AWS files, no keys), after its build for iOS and in release. Those that
# run the input method's debug build as their child process (`PlugLangCLI.available`: ALLINONEIME_TEST_BINARY) skip
# themselves here, where there is none; with ALLINONEIME_CI_HOSTED=1 (CI's core-test on macOS) the ones GitHub's machine
# is too slow for are skipped too (Scripts/hosted-runner-skips.txt). The macOS shell's `make test-mac` runs both kinds
# against the core it pins, with its binary, on the Mac mini. On Linux (no xcodebuild): Scripts/test.sh.
test: check-ios release
	Scripts/test.sh

# Every target in release, as a shell that depends on the core builds it.
release:
	Scripts/check-core-standalone.sh --release

# The core compiled for iOS, where there is no Process, Carbon or home folder: what keeps it from leaning on the Mac
# (Scripts/check-core-portable.sh checks its imports). Needs Xcode's iOS SDK; built in .build/ios.
check-ios:
	xcodebuild -scheme AllInOneIMECore -destination generic/platform=iOS -derivedDataPath .build/ios -quiet build

clean:
	rm -rf .build
