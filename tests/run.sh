#!/bin/sh
# Run the notmuchfs tests: "make check", or by hand:
#   sh tests/run.sh [NOTMUCHFS] [TEST...]
# NOTMUCHFS is the binary to test (default: ./notmuchfs), TEST a test's name
# (e.g. "trash" for tests/test-trash.sh; default: all of them). V=1 prints
# every test's output, not only that of the ones that fail.
#
# This file is part of notmuchfs
#
# Notmuchfs is free software, released under the GNU General Public
# License version 3 (or later).
#
# The tests need notmuch, fusermount3 (FUSE 3), python3 and /dev/fuse. Those
# that drive an IMAP server need courierimapd (courier-imap), and one needs
# mbsync (isync) too; without them, those checks are skipped.

TESTS=$(cd "$(dirname "$0")" && pwd)
BIN=${1:-./notmuchfs}
[ $# -gt 0 ] && shift
case $BIN in /*) ;; *) BIN=$(pwd)/$BIN ;; esac
[ -x "$BIN" ] || { echo "no notmuchfs binary at $BIN (run make first)"; exit 1; }

missing=
for tool in notmuch fusermount3 mountpoint python3 md5sum; do
    command -v $tool > /dev/null 2>&1 || missing="$missing $tool"
done
[ -c /dev/fuse ] || missing="$missing /dev/fuse"
[ -z "$missing" ] || { echo "the tests need:$missing"; exit 1; }

if [ $# -gt 0 ]; then
    list=; for t in "$@"; do list="$list $TESTS/test-$t.sh"; done
else
    list=$(ls "$TESTS"/test-*.sh)
fi

pass=0 fail=0 skipped=0 failed= LOG=$(mktemp)
for t in $list; do
    name=$(basename "$t" .sh); name=${name#test-}
    start=$(date +%s)
    sh "$t" "$BIN" > "$LOG" 2>&1 < /dev/null; rc=$?
    secs=$(($(date +%s) - start))
    oks=$(grep -c '^ok:' "$LOG") skips=$(grep -c '^skip:' "$LOG")
    case $rc in
        0)  pass=$((pass + 1)); s=PASS ;;
        77) skipped=$((skipped + 1)); s=SKIP ;;
        *)  fail=$((fail + 1)); s=FAIL; failed="$failed $name" ;;
    esac
    printf '%-4s %-14s %3d ok' $s "$name" $oks
    [ $skips -gt 0 ] && printf ', %d skipped' $skips
    [ $s = SKIP ] && printf ' (%s)' "$(sed -n 's/^skip: //p' "$LOG" | head -1)"
    printf ' [%ds]\n' $secs
    if [ $s = FAIL ] || [ -n "${V:-}" ]; then sed 's/^/    /' "$LOG"; fi
    [ $s = PASS ] && [ -z "${V:-}" ] && grep '^skip:' "$LOG" | sed 's/^/    /'
done
rm -f "$LOG"
echo "$pass passed, $fail failed, $skipped skipped"
[ $fail = 0 ] || { echo "failed:$failed"; exit 1; }
