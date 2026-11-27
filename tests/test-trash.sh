#!/bin/sh
# -o trash=: deleting a message through a view moves it to the account's
# Trash, unless the client already copied it there, and keeps its tags.
. "$(dirname "$0")/lib.sh"

mkdir -p "$M/.Trash/cur" "$M/.Trash/new" "$M/.Trash/tmp"; touch "$M/.Trash/maildirfolder"
config 'unread;' 'courierimapuiddb;courierimapkeywords;courierimapsubscribed;maildirfolder;'
msg "$M/cur/1.copy:2,S" copy; msg "$M/cur/2.unlink:2,S" unlink
msg "$M/cur/3.k9:2,S" k9; msg "$M/cur/4.bare:2,S" bare
notmuch new --quiet
notmuch tag +keepme -- '*'
mkdir "$T/b/tag:keepme"
mount_fs -o noxlabel -o trash=.Trash
V="$T/mnt/tag:keepme/cur"
vname() { ls "$V" | grep "#$1:"; }
copies() { grep -rl --exclude-dir=.notmuch "^Message-ID: <$1@x>" "$T/m" | grep -v courierimap; }
in_trash_once() { [ "$(copies $1 | grep -c .)" = 1 ] && copies $1 | grep -q "^$M/.Trash/"; }
tags_kept() { notmuch search --output=tags "id:$1@x" | grep -qx keepme; }

# A client copies the message to the Trash, as an IMAP COPY does (verbatim,
# through tmp/), then deletes it.
n=$(vname 1.copy)
cat "$V/$n" > "$M/.Trash/tmp/100.client"; mv "$M/.Trash/tmp/100.client" "$M/.Trash/cur/100.client:2,S"
rm "$V/$n"
echo "--- copy copies: $(copies copy | sed "s|$M||" | tr '\n' ' ')"
chk "a delete after a copy to the Trash leaves one copy, in .Trash" 'in_trash_once copy'
# A plain delete.
rm "$V/$(vname 2.unlink)"
echo "--- unlink copies: $(copies unlink | sed "s|$M||" | tr '\n' ' ')"
chk "a plain delete leaves one copy, in .Trash" 'in_trash_once unlink'

if have_imapd; then
    imap_view tag:keepme; ln -s "$M/.Trash" "$T/view/.Trash"
    IMAP_ENV="IMAP_MOVE_EXPUNGE_TO_TRASH=1 IMAP_TRASHFOLDERNAME=Trash"
    uidof() {
        imap 'SELECT INBOX' "UID SEARCH HEADER Message-ID <$1@x>" |
            sed -n 's/^\* SEARCH \([0-9]*\).*/\1/p' | tail -1
    }
    # K-9: COPY to Trash, \Deleted, EXPUNGE.
    u=$(uidof k9)
    echo "--- K-9 delete of UID $u: $(imap 'SELECT INBOX' "UID COPY $u INBOX.Trash" \
        "UID STORE $u +FLAGS.SILENT (\\Deleted)" "UID EXPUNGE $u" | grep '^t[234] ' | tr '\n' ' ')"
    echo "--- k9 copies: $(copies k9 | sed "s|$M||" | tr '\n' ' ')"
    chk "K-9's delete leaves one copy, in .Trash" 'in_trash_once k9'
    # A bare expunge: courier's own move to the Trash fails with EXDEV.
    u=$(uidof bare)
    echo "--- bare expunge of UID $u: $(imap 'SELECT INBOX' "UID STORE $u +FLAGS.SILENT (\\Deleted)" \
        "UID EXPUNGE $u" | grep '^t[23] ' | tr '\n' ' ')"
    echo "--- bare copies: $(copies bare | sed "s|$M||" | tr '\n' ' ')"
    chk "a bare expunge leaves one copy, in .Trash" 'in_trash_once bare'
else
    skip "K-9's delete leaves one copy, in .Trash" "needs $IMAPD"
    skip "a bare expunge leaves one copy, in .Trash" "needs $IMAPD"
fi

notmuch new --quiet
echo "--- tags after notmuch new: $(for m in copy unlink k9 bare; do
    echo "$m [$(notmuch search --output=tags id:$m@x | tr '\n' ' ')]"; done | tr '\n' ' ')"
chk "a delete after a copy keeps the message's tags" 'tags_kept copy'
chk "a plain delete keeps the message's tags" 'tags_kept unlink'
if have_imapd; then
    chk "K-9's delete keeps the message's tags" 'tags_kept k9'
    chk "a bare expunge keeps the message's tags" 'tags_kept bare'
fi

umount_fs
finish
