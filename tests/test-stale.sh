#!/bin/sh
# A client renames a message from a name it read before someone else renamed
# the file: both flag changes are kept.
. "$(dirname "$0")/lib.sh"

config
msg "$M/cur/1.a:2,S" one; msg "$M/cur/2.b:2,S" two; msg "$M/cur/3.c:2,S" three
notmuch new --quiet
mkdir "$T/b/tag:inbox"
mount_fs -o noxlabel
V="$T/mnt/tag:inbox/cur"
files() { notmuch search --output=files "id:$1@x" | sed "s|$M/||" | tr '\n' ' '; }

# 1. mbsync flags one on the server's word (F), then the client, which
#    listed it as :2,S, marks it answered (R). The client looked the name up
#    just before (the kernel caches that for a second), as an IMAP server
#    does right before it renames.
stat "$V/${P}#1.a:2,S" > /dev/null; mv "$M/cur/1.a:2,S" "$M/cur/1.a:2,FS"
mv "$V/${P}#1.a:2,S" "$V/${P}#1.a:2,RS"
echo "--- real: $(ls "$M/cur" | grep 1.a | tr '\n' ' ') db: $(files one)"
chk "the client's R and mbsync's F are both kept" 'test -e "$M/cur/1.a:2,FRS"'
chk "the database has only the file's name" '[ "$(files one)" = "cur/1.a:2,FRS " ]'

# 2. The same, after notmuch new recorded mbsync's name.
stat "$V/${P}#2.b:2,S" > /dev/null; mv "$M/cur/2.b:2,S" "$M/cur/2.b:2,FS"
notmuch new --quiet
mv "$V/${P}#2.b:2,S" "$V/${P}#2.b:2,RS"
echo "--- real: $(ls "$M/cur" | grep 2.b | tr '\n' ' ') db: $(files two)"
chk "after notmuch new too" 'test -e "$M/cur/2.b:2,FRS" && [ "$(files two)" = "cur/2.b:2,FRS " ]'

# 3. notmuch tag holds the write lock and renames from the name it read; the
#    client renames meanwhile.
python3 "$TESTS/lock.py" "$T/m" "$T/locked" 1 "$M/cur/3.c:2,S" "$M/cur/3.c:2,FS" & lp=$!
while [ ! -e "$T/locked" ]; do sleep 0.1; done
mv "$V/${P}#3.c:2,S" "$V/${P}#3.c:2,RS"
wait $lp
echo "--- real: $(ls "$M/cur" | grep 3.c | tr '\n' ' ')"
chk "a rename during notmuch tag keeps both flags" 'test -e "$M/cur/3.c:2,FRS"'

umount_fs
finish
