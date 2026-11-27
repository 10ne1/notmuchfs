#!/bin/sh
# Relative backing_dir= and mail_dir= paths work, in the foreground and as a
# daemon, which runs in another directory.
. "$(dirname "$0")/lib.sh"

config 'inbox;'
mkdir "$T/b/tag:inbox"
msg "$M/cur/1.a:2,S" a
notmuch new --quiet
# Mount from $T with options "$@", list the root and the query, unmount.
try() {
    ( cd "$T" && exec timeout 10 "$BIN" mnt "$@" 2> "$T/err" ) & p=$!
    i=0; while ! mountpoint -q "$T/mnt" && [ $i -lt 30 ]; do i=$((i + 1)); sleep 0.1; done
    root=$(timeout 3 ls "$T/mnt" 2>&1 | tr '\n' ' ')
    q=$(timeout 3 ls "$T/mnt/tag:inbox/cur" 2>&1 | tr '\n' ' ')
    fusermount3 -u "$T/mnt" 2>/dev/null; wait $p; rc=$?
    echo "--- $*: root [$root] query [$q] rc=$rc stderr [$(head -2 "$T/err" | tr '\n' ' ')]"
}
works='[ "$root" = "tag:inbox " ] && echo "$q" | grep -q "#1.a:2,S"'
try -f -o backing_dir=b -o mail_dir="$T/m"
chk "relative backing_dir, foreground" "$works"
try -o backing_dir=b -o mail_dir="$T/m"
chk "relative backing_dir, daemon" "$works"
try -f -o backing_dir="$T/b" -o mail_dir=m
chk "relative mail_dir, foreground" "$works"
try -f -o backing_dir="$T/b" -o mail_dir="$T/m"
chk "absolute paths still work" "$works"
finish
