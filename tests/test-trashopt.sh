#!/bin/sh
# -o trash= needs -o noxlabel.
. "$(dirname "$0")/lib.sh"

config
notmuch new --quiet
# Start notmuchfs as a daemon with options "$@"; report how it went.
try() {
    "$BIN" "$T/mnt" -o backing_dir="$T/b" -o mail_dir="$T/m" "$@" > "$T/out" 2>&1
    rc=$?
    mountpoint -q "$T/mnt" && m=mounted || m="not mounted"
    fusermount3 -u "$T/mnt" 2>/dev/null
    echo "--- $*: rc=$rc, $m, says [$(head -1 "$T/out")]"
}
try -o trash=.Trash
chk "trash without noxlabel refuses to start" \
    '[ $rc != 0 ] && [ "$m" = "not mounted" ] && grep -q noxlabel "$T/out"'
try -o trash=.Trash -o noxlabel
chk "trash with noxlabel mounts" '[ $rc = 0 ] && [ "$m" = mounted ]'
try -o noxlabel
chk "noxlabel alone mounts" '[ $rc = 0 ] && [ "$m" = mounted ]'
chk "--help describes trash=" '"$BIN" --help 2>&1 | grep -q "trash=FOLDER"'
finish
