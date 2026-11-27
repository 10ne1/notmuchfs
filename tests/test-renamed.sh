#!/bin/sh
# Files renamed behind the database's back (by mbsync, or an MUA on the real
# maildir) are still listed, under the same names, before 'notmuch new' has
# caught up and after.
. "$(dirname "$0")/lib.sh"

O=$M/.Other; mkdir -p "$O/cur" "$O/new" "$O/tmp"
config 'unread;inbox;' 'courierimapuiddb;courierimapkeywords;'
msg "$M/cur/1.a:2,S" one; msg "$M/new/2.b" two; msg "$M/cur/3.c:2,S" three
msg "$O/cur/4.d:2,S" four; msg "$O/cur/4.dx:2,S" fourx
notmuch new --quiet
mkdir "$T/b/tag:inbox"
mount_fs -o noxlabel
V="$T/mnt/tag:inbox/cur"
have_imapd && imap_view tag:inbox

before_k=$(keys "$V")
have_imapd && before=$(imap_uids)
# A flag change, and a move from new/ to cur/, that notmuch has not seen.
mv "$M/cur/1.a:2,S" "$M/cur/1.a:2,FS"; mv "$M/new/2.b" "$M/cur/2.b:2,S"
# In a second maildir of the same view, next to a name the first one starts.
mv "$O/cur/4.d:2,S" "$O/cur/4.d:2,RS"
echo "--- listed: $(ls "$V" | sed 's/.*#//' | tr '\n' ' ')"
chk "renamed files are still listed, under their new names" \
    '[ "$(ls "$V" | wc -l)" = 5 ] && ls "$V" | grep -q "#4.d:2,RS$" &&
     ls "$V" | grep -q "#4.dx:2,S$" && ls "$V" | grep -q "#1.a:2,FS$"'
chk "and each one still reads as its message" \
    'grep -q "^Subject: four$" "$V/${P}#.Other#4.d:2,RS" && grep -q "^Subject: one$" "$V/${P}#1.a:2,FS"'
chk "names keep what IMAP UIDs are keyed on, before notmuch new" '[ "$before_k" = "$(keys "$V")" ]'
if have_imapd; then
    after=$(imap_uids)
    echo "--- UIDs before: $before after: $after"
    chk "IMAP UIDs survive the rename before notmuch new" '[ -n "$before" ] && [ "$before" = "$after" ]'
else
    skip "IMAP UIDs survive the rename before notmuch new" "needs $IMAPD"
fi

notmuch new --quiet
chk "and after notmuch new" '[ "$before_k" = "$(keys "$V")" ]'
if have_imapd; then
    final=$(imap_uids)
    echo "--- UIDs after notmuch new: $final"
    chk "IMAP UIDs survive notmuch new too" '[ "$before" = "$final" ]'
else
    skip "IMAP UIDs survive notmuch new too" "needs $IMAPD"
fi

umount_fs
finish
