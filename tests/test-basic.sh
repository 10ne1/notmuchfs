#!/bin/sh
# A query directory serves the messages notmuch finds for it, each with an
# X-Label header of its tags and otherwise as it is on disk.
. "$(dirname "$0")/lib.sh"

config
msg "$M/cur/1.a:2,S" one; msg "$M/cur/2.b:2,S" two; msg "$M/new/3.c" three
msg "$M/cur/4.d:2,RS" four
notmuch new --quiet
notmuch tag +work -- id:one@x or id:three@x
notmuch tag +work +urgent -- id:four@x
notmuch tag +work +spam -- id:two@x
mount_fs

Q="tag:work and not tag:spam"
mkdir "$T/mnt/$Q"
chk "mkdir makes a query with cur/, new/ and tmp/" \
    'test -d "$T/mnt/$Q/cur" && test -d "$T/mnt/$Q/new" && test -d "$T/mnt/$Q/tmp"'
chk "the query is kept in the backing directory" 'test -d "$T/b/$Q"'
V="$T/mnt/$Q/cur"

# Compare Message-IDs rather than files: a message can have several files.
for f in "$V"/*; do
    sed -n 's/^Message-ID: <\(.*\)>$/\1/p' "$f" | head -1
done | sort > "$T/served"
notmuch search --output=messages "$Q" | sed 's/^id://' | sort > "$T/found"
echo "--- served: $(tr '\n' ' ' < "$T/served")"
chk "the query serves the messages notmuch finds" \
    '[ "$(cat "$T/served")" = "$(cat "$T/found")" ] && [ $(wc -l < "$T/found") = 3 ]'

labels=ok content=ok
for f in "$V"/*; do
    id=$(sed -n 's/^Message-ID: <\(.*\)>$/\1/p' "$f" | head -1)
    tags=$(notmuch search --output=tags "id:$id" | tr '\n' , | sed 's/,$//')
    label=$(head -1 "$f" | sed 's/^X-Label: //; s/[[:space:]]*$//')
    echo "--- $id: tags [$tags] X-Label [$label]"
    [ "$tags" = "$label" ] || labels=bad
    [ "$(tail -n +2 "$f" | md5sum)" = \
      "$(notmuch show --format=raw "id:$id" | md5sum)" ] || content=bad
done
chk "each message's X-Label holds its tags" '[ $labels = ok ]'
chk "below the X-Label, each message is as it is on disk" '[ $content = ok ]'

f=$(ls "$V" | grep '#4.d:')
size=$(stat -c %s "$V/$f")
chk "a message's size is the bytes a read returns" \
    '[ "$size" = "$(wc -c < "$V/$f")" ]'

rmdir "$T/mnt/$Q"
chk "rmdir removes the query" '! test -e "$T/b/$Q"'
umount_fs
finish
