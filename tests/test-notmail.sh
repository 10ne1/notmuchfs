#!/bin/sh
# Renaming, through a view, a file notmuch cannot index (a stray file a tool
# left) renames it, and notmuchfs carries on.
. "$(dirname "$0")/lib.sh"

config
msg "$M/cur/1.a:2,S" one
notmuch new --quiet
printf 'junk\n' > "$M/cur/9.junk:2,"
mkdir "$T/b/tag:inbox"
mount_fs -o noxlabel
V="$T/mnt/tag:inbox/cur"
python3 -c 'import os, sys; os.rename(sys.argv[1], sys.argv[2])' \
    "$V/${P}#9.junk:2," "$V/${P}#9.junk:2,S" 2>&1 | tail -1
chk "the file was renamed" 'test -e "$M/cur/9.junk:2,S"'
chk "the mount is still up" 'ls "$V" > /dev/null 2>&1 && [ "$(ls "$V" | wc -l)" = 1 ]'
umount_fs
finish
