#!/bin/sh
# rename2() flags through a view are honoured or refused, never ignored.
. "$(dirname "$0")/lib.sh"

config
for m in a b c d; do msg "$M/cur/1.$m:2,S" $m; done
notmuch new --quiet; notmuch tag +keepme -- '*'
mkdir "$T/b/tag:keepme"
mount_fs -o noxlabel
V="$T/mnt/tag:keepme/cur"
vname() { ls "$V" | grep "1\.$1:"; }
# renameat2(from, to, flags): prints 0 or the errno's name.
r2() {
    python3 -c '
import ctypes, errno, sys
libc = ctypes.CDLL(None, use_errno=True)
r = libc.renameat2(-100, sys.argv[1].encode(), -100, sys.argv[2].encode(), int(sys.argv[3]))
print(0 if r == 0 else errno.errorcode[ctypes.get_errno()])' "$@"
}
subjects() { for f in "$M"/cur/*; do sed -n 's/^Subject: //p' "$f"; done | sort | tr '\n' ' '; }
files() { notmuch search --output=files "id:$1@x" | sed "s|$M/cur/||" | tr '\n' ' '; }

# RENAME_EXCHANGE (2) of a and b.
r=$(r2 "$V/$(vname a)" "$V/$(vname b)" 2)
echo "--- EXCHANGE a b: $r; on disk [$(subjects)]; db a -> [$(files a)] b -> [$(files b)]"
chk "EXCHANGE leaves both messages on disk" '[ "$(subjects)" = "a b c d " ]'
chk "EXCHANGE leaves the database pointing at two files" \
    '[ -n "$(files a)" ] && [ -n "$(files b)" ] && [ "$(files a)" != "$(files b)" ]'

# RENAME_NOREPLACE (1): onto an existing name, then to a free one.
r=$(r2 "$V/$(vname c)" "$V/$(vname d)" 1)
echo "--- NOREPLACE c onto d: $r"
chk "NOREPLACE onto an existing name is refused, nothing lost" \
    '[ "$r" = EEXIST ] && [ "$(subjects)" = "a b c d " ]'
c=$(vname c); r=$(r2 "$V/$c" "$V/${c%S}FS" 1)
echo "--- NOREPLACE c to a free name (+F): $r; real [$(ls "$M/cur" | grep '1\.c')]"

# mv, which may use renameat2(RENAME_NOREPLACE), for a flag change.
d=$(vname d); mv "$V/$d" "$V/${d%S}RS"
echo "--- mv d +R: real [$(ls "$M/cur" | grep '1\.d')] ($(mv --version | head -1))"
chk "mv through the view renames the file" 'ls "$M/cur" | grep -q "1\.d:2,RS$"'

umount_fs
finish
