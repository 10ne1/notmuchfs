#!/bin/sh
# -o poke keeps poking after 'notmuch compact' replaces the database.
. "$(dirname "$0")/lib.sh"

config 'unread;'
i=0; while [ $i -lt 300 ]; do msg "$M/cur/$i.m:2,S" m$i; i=$((i + 1)); done
notmuch new --quiet; notmuch tag +keepme -- id:m1@x
mkdir "$T/b/tag:keepme"
mount_fs -o noxlabel -o poke
pokes() { awk '$2 ~ /CREATE/ && $3 == ".notmuchfs-poke"' "$1" | wc -l; }
T0=$(date +%s.%N)
python3 "$TESTS/watch.py" "$T/mnt/tag:keepme/cur" $T0 > "$T/w" &
python3 "$TESTS/watch.py" "$T/m/.notmuch" $T0 > "$T/db" &
sleep 0.3
# Tag a message, then count the pokes that follow within 1.5 s.
tagpoke() {
    : > "$T/w"; notmuch tag +y$1 -- id:m1@x; sleep 1.5; p=$(pokes "$T/w")
    echo "--- $2: $p poke(s) after a tag change"
}
watches() {
    for f in /proc/$FSPID/fdinfo/*; do grep -c '^inotify wd' $f; done 2>/dev/null |
        awk '{ n += $1 } END { print n + 0 }'
}
tagpoke 0 "before any compact"
chk "a tag change pokes" '[ $p -ge 1 ]'
notmuch compact --quiet 2>&1 | grep -v '^$'; sleep 1.5
echo "--- .notmuch during compact: $(awk '{ print $2, $3 }' "$T/db" | grep -v xapian.compact/ | tr '\n' ,)"
tagpoke 1 "after compact"
chk "a tag change pokes after notmuch compact" '[ $p -ge 1 ]'
notmuch compact --quiet; sleep 1.5
tagpoke 2 "after a second compact"
chk "and after a second one" '[ $p -ge 1 ]'
notmuch compact --quiet --backup="$T/m/.notmuch/bak"; sleep 1.5
tagpoke 3 "after compact --backup"
chk "and after compact --backup" '[ $p -ge 1 ]'
echo "--- inotify watches held: $(watches); stderr: $(head -3 "$T/err" | tr '\n' ' ')"
chk "no errors" '! grep -q ERROR "$T/err"'
umount_fs
finish
