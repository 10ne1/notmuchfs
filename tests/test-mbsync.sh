#!/bin/sh
# -o trash= with mbsync: a message deleted through a view is uploaded to the
# server's Trash, whether or not its mbsync UID is free there.
# The server is courierimapd on a maildir in $T/far.
. "$(dirname "$0")/lib.sh"

need mbsync
have_imapd || skip_all "needs $IMAPD"
config 'inbox;' '.uidvalidity;.mbsyncstate;.mbsyncstate.journal;.mbsyncstate.new;.mbsyncstate.lock;maildirfolder;'

# beyond: Trash's highest UID (1) is below that of the deleted message (4).
# collides: the deleted message's UID (4) is another one's in the Trash.
for case in beyond collides; do
    rm -rf "$T/far" "$T/m" "$T/b"; mkdir -p "$M" "$T/b/tag:inbox"
    F=$T/far/Maildir
    for d in "$F" "$F/.Trash"; do mkdir -p "$d/cur" "$d/new" "$d/tmp"; done
    touch "$F/.Trash/maildirfolder"
    for i in 1 2 3 4 5; do msg "$F/cur/$i.far:2,S" i$i; done
    nt=1; [ $case = collides ] && nt=5
    i=1; while [ $i -le $nt ]; do msg "$F/.Trash/cur/$i.fart:2,S" t$i; i=$((i + 1)); done
    cat > "$T/mbsyncrc" <<RC
IMAPStore far
Tunnel "env -i HOME=$T/far AUTHENTICATED=x $IMAPD $F"
PathDelimiter .
Path INBOX.

MaildirStore near
Inbox $M
SubFolders Maildir++

Channel c
Far :far:
Near :near:
Patterns INBOX Trash
Create Near
Expunge Both
SyncState *
RC
    sync() { mbsync -c "$T/mbsyncrc" -a 2>&1 | grep -v '^Processed\|^C: \|^B: \|^M: \|^S: ' | sed 's/^/    mbsync: /'; }
    sync
    notmuch new --quiet
    mount_fs -o noxlabel -o trash=.Trash
    V="$T/mnt/tag:inbox/cur"
    victim=$(ls "$V" | grep "$(basename "$(grep -l 'Subject: i4' "$M"/cur/*)")")
    echo "--- $case: near INBOX [$(ls "$M/cur" | tr '\n' ' ')] Trash [$(ls "$M/.Trash/cur" | tr '\n' ' ')]"
    [ -n "$victim" ] || die "$case: setup, no i4 in the view"
    rm "$V/$victim"
    echo "--- $case: trashed i4 -> Trash [$(ls "$M/.Trash/cur" | tr '\n' ' ')]"
    umount_fs
    sync
    far_t=$(grep -l 'Subject: i4' "$F"/.Trash/cur/* "$F"/.Trash/new/* 2>/dev/null | wc -l)
    far_i=$(cat "$F"/cur/* "$F"/new/* 2>/dev/null | grep -c '^Subject: i4')
    echo "--- $case: far Trash [$(cat "$F"/.Trash/cur/* "$F"/.Trash/new/* 2>/dev/null | sed -n 's/^Subject: //p' | sort | tr '\n' ' ')]; i4 far INBOX $far_i, far Trash $far_t"
    chk "$case: mbsync uploads i4 to the far Trash" '[ $far_t = 1 ]'
    chk "$case: the far Trash keeps all of t1..t$nt" \
        '[ $(cat "$F"/.Trash/cur/* "$F"/.Trash/new/* 2>/dev/null | grep -c "^Subject: t") = $nt ]'
    chk "$case: the far side still has i4" '[ $((far_i + far_t)) -ge 1 ]'
    s2=$(sync); [ -n "$s2" ] && echo "$s2"
    chk "$case: the next mbsync has no errors" '! echo "$s2" | grep -qi error'
done
finish
