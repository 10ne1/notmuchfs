#!/bin/sh
# Listing a view answers readdirplus with each message's attributes, the same
# ones getattr() gives, so 'ls -l' or an IMAP server's scan costs no lookup
# per message; and listing again and again does not grow notmuchfs.
. "$(dirname "$0")/lib.sh"

config
i=0; while [ $i -lt 500 ]; do msg "$M/cur/$i.m:2,S" m$i; i=$((i + 1)); done
notmuch new --quiet; notmuch tag +k -- '*'
mkdir "$T/b/tag:k"
V="$T/mnt/tag:k/cur"
ops() { grep -c "opcode: $1 " "$T/err"; }
req() { echo $(( $(ops LOOKUP) + $(ops GETATTR) )); }
stats() ( cd "$V" && xargs -d '\n' stat -c '%n %s %Y %h %f %i' < "$T/names" )
rss() { awk '/^VmRSS/ { print $2 }' /proc/$FSPID/status; }

for opts in "" "-o noxlabel"; do
    w=${opts:-xlabel}; w=${w#-o }
    : > "$T/err"
    mount_fs -d $opts
    # 1. What ls -l of 500 costs.
    l0=$(ops LOOKUP); ls -l "$V" > /dev/null; l1=$(ops LOOKUP)
    echo "--- $w: ls -l of 500: $((l1 - l0)) LOOKUP, $(ops READDIRPLUS) READDIRPLUS, $(ops READDIR) READDIR"
    chk "$w: ls -l of 500 messages needs no LOOKUP per message (< 50)" '[ $((l1 - l0)) -lt 50 ]'
    # Reading the first 50 messages after a listing, as an IMAP FETCH does.
    sleep 2
    if have_imapd; then
        rm -rf "$T/view"; imap_view tag:k
        imap 'SELECT INBOX' 'FETCH 1:50 BODY.PEEK[]' > /dev/null
        sleep 2; l0=$(ops LOOKUP)
        imap 'SELECT INBOX' 'FETCH 1:50 BODY.PEEK[]' > "$T/fetch.log"; l1=$(ops LOOKUP)
        n=$(grep -c 'FETCH (BODY\[\]' "$T/fetch.log")
        echo "--- $w: IMAP FETCH 1:50 BODY[]: $((l1 - l0)) LOOKUP, $n bodies, $(grep '^t2 ' "$T/fetch.log")"
        chk "$w: an IMAP FETCH of 50 returns 50 bodies" '[ $n = 50 ]'
    else
        ls "$V" > /dev/null; l0=$(ops LOOKUP)
        n=$(ls "$V" | head -50 | while read -r f; do cat "$V/$f"; done | grep -c '^Subject: m')
        l1=$(ops LOOKUP)
        echo "--- $w: reading 50 after a listing: $((l1 - l0)) LOOKUP, $n messages"
        chk "$w: reading 50 messages after a listing returns 50" '[ $n = 50 ]'
    fi
    # 2. The attributes a listing leaves in the kernel's cache are getattr()'s:
    # stat each name within the 1 s attr_timeout of a listing (no request
    # should reach notmuchfs), then again past it (each one a LOOKUP or
    # GETATTR). The names come from a file, so that no listing refreshes the
    # cache.
    sleep 2; ls "$V" > "$T/names"; ls -l "$V" > /dev/null
    q0=$(req); stats > "$T/cached"; q1=$(req)
    sleep 2
    stats > "$T/fresh"; q2=$(req)
    nd=$(awk 'NR == FNR { a[FNR] = $0; next } a[FNR] != $0 { n++ } END { print n + 0 }' "$T/cached" "$T/fresh")
    echo "--- $w: stat after a listing: $((q1 - q0)) requests; past attr_timeout: $((q2 - q1)) requests; $nd of $(wc -l < "$T/fresh") differ"
    chk "$w: a listing's attributes equal getattr()'s" '[ $nd = 0 ] && [ $(wc -l < "$T/fresh") = 500 ]'
    chk "$w: and the second stat really asked notmuchfs" '[ $((q2 - q1)) -ge 500 ]'
    # 3. Memory over many listings, as IDLE rescans do.
    i=0; while [ $i -lt 50 ]; do ls -l "$V" > /dev/null; i=$((i + 1)); done; r0=$(rss)
    i=0; while [ $i -lt 300 ]; do ls -l "$V" > /dev/null; i=$((i + 1)); done; r1=$(rss)
    echo "--- $w: RSS after 50 listings ${r0} kB, after 300 more ${r1} kB"
    if [ -n "${NOTMUCHFS_SANITIZED:-}" ]; then
        skip "$w: memory stays flat over 300 listings" "a sanitizer's quarantine grows it"
    else
        chk "$w: memory stays flat over 300 listings (< 1 MB growth)" '[ $((r1 - r0)) -lt 1024 ]'
    fi
    umount_fs
done
finish
