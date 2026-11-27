#!/bin/sh
# Virtual names stay stable when a message moves from new/ to cur/, so an
# IMAP server on a view keeps its UIDs.
. "$(dirname "$0")/lib.sh"

config 'unread;inbox;' 'courierimapuiddb;courierimapkeywords;'
msg "$M/new/1.a" one; msg "$M/cur/2.b:2,S" two; msg "$M/new/3.c" three
notmuch new --quiet
mkdir "$T/b/tag:inbox"
mount_fs
V="$T/mnt/tag:inbox"
have_imapd && imap_view tag:inbox

echo "--- names: $(ls "$V/cur" | sed "s|$P|<maildir>|" | tr '\n' ' ')"
chk "no cur/ or new/ in names" '! ls "$V/cur" | grep -q "#cur#\|#new#"'

before_k=$(keys "$V/cur")
have_imapd && before=$(imap_uids)
# What notmuch's flag sync, mbsync or another MUA does when mail is read.
notmuch tag -unread id:one@x
chk "notmuch moved 1.a to cur/" 'test -e "$M/cur/1.a:2,S"'
chk "names keep what IMAP UIDs are keyed on across new/ -> cur/" \
    '[ "$before_k" = "$(keys "$V/cur")" ]'
if have_imapd; then
    after=$(imap_uids)
    echo "--- UIDs before: $before after: $after"
    chk "IMAP UIDs survive new/ -> cur/" '[ -n "$before" ] && [ "$before" = "$after" ]'
else
    skip "IMAP UIDs survive new/ -> cur/" "needs $IMAPD"
fi

# A client marks a message still in new/ as read, through the mount.
mv "$V/cur/${P}#3.c" "$V/cur/${P}#3.c:2,S"
chk "rename from new/ lands in cur/" 'test -e "$M/cur/3.c:2,S" && ! test -e "$M/new/3.c"'

# A client still holding an old-style name (one with its cur/ in it).
mv "$V/cur/${P}#cur#2.b:2,S" "$V/cur/${P}#cur#2.b:2,RS" 2> "$T/mverr"
chk "old-style name can still be renamed $(cat "$T/mverr")" 'test -e "$M/cur/2.b:2,RS"'

# A name with no '#' must not be looked up as /cur<name>. Only root can put
# a file there, so only root can check.
name=$(basename "$T")
if [ "$(id -u)" = 0 ] && touch "/cur$name" 2>/dev/null; then
    chk "a plain name in cur/ is not found at /cur<name>" '! stat "$V/cur/$name" >/dev/null 2>&1'
    rm -f "/cur$name"
else
    skip "a plain name in cur/ is not found at /cur<name>" "needs root"
fi

umount_fs
finish
