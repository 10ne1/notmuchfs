#!/bin/sh
# -o poke: a database change raises an inotify event in each query's cur/,
# so that a client watching it (an IMAP server in IDLE) rescans; about once
# a second at most, and never without a change.
. "$(dirname "$0")/lib.sh"

config 'unread;' 'courierimapuiddb;courierimapkeywords;courierimapsubscribed;maildirfolder;'
msg "$M/cur/1.a:2,S" a; msg "$M/cur/2.b:2,S" b; msg "$M/cur/3.late:2,S" late
notmuch new --quiet
notmuch tag +keepme -- id:a@x or id:b@x
mkdir "$T/b/tag:keepme"
# Beside the query: an alias of it, a dangling alias, an alias to a real
# maildir outside the mount, and a stray file.
ln -s tag:keepme "$T/b/alias"; ln -s tag:nosuch "$T/b/dangling"
mkdir -p "$T/real/cur"; ln -s "$T/real" "$T/b/outside"; echo x > "$T/b/notes"
mount_fs -o noxlabel -o poke
V="$T/mnt/tag:keepme/cur"
now() { date +%s.%N; }
since() { awk -v a="$(now)" -v b="$1" 'BEGIN { printf "%.3f", a - b }'; }
# Watch directory $1 from time $2 into file $3; the watcher's pid is in $wp.
watch() { python3 "$TESTS/watch.py" "$1" "$2" > "$3" & wp=$!; }
pokes() { awk '$2 ~ /CREATE/ && $3 == ".notmuchfs-poke"' "$1" | wc -l; }

# 1. A tag change that adds a message to the query.
T0=$(now)
watch "$V" $T0 "$T/w1"; w1=$wp
watch "$T/mnt/alias/cur" $T0 "$T/wa"; wa=$wp
watch "$T/real/cur" $T0 "$T/wr"; wr=$wp
if have_imapd; then
    imap_view tag:keepme
    ( cd "$T/view" &&
      { echo 'a SELECT INBOX'; echo 'b IDLE'; sleep 8; echo DONE; sleep 1; echo 'z LOGOUT'; } |
      env -i HOME="$T" AUTHENTICATED=x IMAP_IDLE_TIMEOUT=60 \
          IMAP_CAPABILITY="IMAP4rev1 UIDPLUS IDLE" "$IMAPD" . 2>&1 |
      python3 -u -c '
import sys, time
t0 = float(sys.argv[1])
for l in sys.stdin:
    print("%.3f %s" % (time.time() - t0, l.rstrip("\r\n")), flush=True)' $T0 > "$T/idle.log" ) & sp=$!
fi
sleep 3; tag_at=$(since $T0)
notmuch tag +keepme -- id:late@x
if have_imapd; then wait $sp; else sleep 3; fi
first=$(awk -v t=$tag_at '$2 ~ /CREATE/ && $3 == ".notmuchfs-poke" && $1 >= t { printf "%.3f", $1 - t; exit }' "$T/w1")
echo "--- tag at ${tag_at}s; first poke ${first:-never} s after it; pokes: $(pokes "$T/w1")"
chk "a tag change pokes the query's cur/ within 2 s" \
    '[ -n "$first" ] && awk -v e=$first "BEGIN { exit !(e < 2) }"'
if have_imapd; then
    grep -E 'EXISTS|^[0-9.]+ [abz] ' "$T/idle.log" | sed 's/^/    /'
    ex=$(awk -v t=$tag_at '/\* 3 EXISTS/ { printf "%.3f", $1 - t; exit }' "$T/idle.log")
    echo "--- '* 3 EXISTS' ${ex:-never} s after the tag change"
    chk "IMAP IDLE hears the tag change within 2 s" '[ -n "$ex" ] && awk -v e=$ex "BEGIN { exit !(e < 2) }"'
else
    skip "IMAP IDLE hears the tag change within 2 s" "needs $IMAPD"
fi
kill $wa $wr
echo "--- alias cur/ pokes: $(pokes "$T/wa"); real dir outside the mount: $(pokes "$T/wr"); stderr: $(grep -c . "$T/err") lines"
sed 's/^/    /' "$T/err" | head -4
chk "an alias's watcher is poked too" '[ $(pokes "$T/wa") -ge 1 ]'
chk "nothing is made outside the mount" '[ $(pokes "$T/wr") = 0 ] && ! ls -A "$T/real/cur" | grep -q .'
chk "no warnings from the aliases or the stray file" '! [ -s "$T/err" ]'

# 2. Pokes don't feed themselves: no change, no poke.
kill $w1; sleep 2; T0=$(now); watch "$V" $T0 "$T/w2"; sleep 4; kill $wp
echo "--- pokes in 4 s with no change: $(pokes "$T/w2")"
chk "no poke without a change" '[ $(pokes "$T/w2") = 0 ]'

# 3. A burst of tag changes, back to back for 5 s: about one poke a second.
T0=$(now); watch "$V" $T0 "$T/w3"; sleep 0.3
n=0; t=$(date +%s)
while [ $(($(date +%s) - t)) -lt 5 ]; do
    notmuch tag +x -- id:a@x; notmuch tag -x -- id:a@x; n=$((n + 2))
done
sleep 1.5; kill $wp
p=$(pokes "$T/w3")
gap=$(awk '$2 ~ /CREATE/ && $3 == ".notmuchfs-poke" { if (p != "") { d = $1 - p; if (min == "" || d < min) min = d }; p = $1 } END { printf "%.3f", min }' "$T/w3")
echo "--- $n tag changes in 5 s: $p pokes, shortest gap between two ${gap}s"
chk "a burst pokes about once a second (4..8 in 5 s)" '[ $p -ge 4 ] && [ $p -le 8 ]'

umount_fs
finish
