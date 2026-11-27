#!/bin/sh
# -o noxlabel serves each message byte for byte, without the database.
. "$(dirname "$0")/lib.sh"

config
msg "$M/cur/1.a:2,S" one; msg "$M/new/2.b" two
notmuch new --quiet
mkdir "$T/b/tag:inbox"
mount_fs -o noxlabel
V="$T/mnt/tag:inbox/cur"

f="$V/${P}#1.a:2,S"
echo "--- size: file $(stat -c %s "$M/cur/1.a:2,S"), served $(stat -c %s "$f"); first line: $(head -1 "$f")"
chk "served byte for byte" '[ "$(md5sum < "$f")" = "$(md5sum < "$M/cur/1.a:2,S")" ]'
chk "the size is the file's" '[ "$(stat -c %s "$f")" = "$(stat -c %s "$M/cur/1.a:2,S")" ]'

a=$(md5sum < "$f"); notmuch tag +work id:one@x; b=$(md5sum < "$f")
chk "content unchanged by a tag change" '[ "$a" = "$b" ]'

# mbsync, or another MUA, renames a file and notmuch new has not run yet.
mv "$M/new/2.b" "$M/cur/2.b:2,S"
g="$V/${P}#2.b:2,S"
chk "a file the database has not caught up with has no NULs" \
    '[ "$(head -c 1100 "$g" | tr -d "\000" | wc -c)" = "$(head -c 1100 "$g" | wc -c)" ] &&
     [ "$(md5sum < "$g")" = "$(md5sum < "$M/cur/2.b:2,S")" ]'

# notmuch new and notmuch tag hold the write lock while they run.
python3 "$TESTS/lock.py" "$T/m" "$T/locked" 4 & lp=$!
while [ ! -e "$T/locked" ]; do sleep 0.1; done
s=$(date +%s.%N); cat "$f" > /dev/null; e=$(date +%s.%N)
w=$(awk "BEGIN { printf \"%.2f\", $e - $s }")
echo "--- read while the database is locked took ${w}s"
chk "reading does not wait for the database lock" 'awk "BEGIN { exit !($w < 1) }"'
wait $lp

umount_fs
finish
