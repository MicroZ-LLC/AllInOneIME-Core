#!/bin/sh
# python3 reads the results (decided-behaviour cases: today's script needs no python3, so these fail before the
# fix). Without python3 on PATH, or when it fails, nothing is proven: the retry isn't accepted, and the message says
# python3 is needed. The PATH below has every command of the system folders but python3 (macOS has /usr/bin/python3).
set -eu
. "$(dirname "$0")/harness.sh"

mkdir "$work/nopy"
for dir in /usr/bin /bin /usr/sbin /sbin; do
    for tool in "$dir"/*; do
        name=${tool##*/}
        case $name in python*) continue ;; esac
        if [ -x "$tool" ] && [ ! -e "$work/nopy/$name" ]; then ln -s "$tool" "$work/nopy/$name"; fi
    done
done
retry_setup python-missing 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "python: no python3 on PATH, a perfect retry: not accepted" rejected 1 PATH="$work/bin:$work/nopy"
grep -q 'python3' "$FAKE/out" \
    || { echo "✘ python: no python3, and the message doesn't say python3 is needed:"; sed 's/^/    /' "$FAKE/out"; failures=$((failures + 1)); }

mkdir "$work/crashpy"
printf '#!/bin/sh\nkill -SEGV $$\n' > "$work/crashpy/python3"; chmod +x "$work/crashpy/python3"
retry_setup python-crash 'Mod.Suite|a()'
xml 'pass:Mod.Suite|a()' > "$FAKE/run2.xml"; echo 0 > "$FAKE/run2.rc"
retry_verdict "python: python3 crashes (no output), a perfect retry: not accepted" rejected 1 PATH="$work/crashpy:$work/bin:$PATH"

finish
