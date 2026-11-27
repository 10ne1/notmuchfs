# Shared setup for the notmuchfs tests, sourced by each tests/test-*.sh.
#
# This file is part of notmuchfs
#
# Notmuchfs is free software, released under the GNU General Public
# License version 3 (or later).
#
# Each test runs as "test-foo.sh /abs/path/to/notmuchfs" in a private
# directory, $T, holding everything it touches: the mail store and its
# notmuch database ($T/m), the backing directory ($T/b), the mount point
# ($T/mnt) and HOME. Nothing outside $T is read or written, so the tests
# never see the user's own mail or notmuch configuration.
#
# A test prints one line per check, "ok: ..." or "BAD: ...", or "skip: ..."
# for a check that needs a tool that isn't installed. Lines starting with
# "---" are measurements, for whoever reads the log. The test exits 0 if every
# check passed, 1 if one failed or the test did not run to its end, and 77 if
# it was skipped as a whole.

set -u

BIN=${1:?usage: $0 /path/to/notmuchfs}
TESTS=$(cd "$(dirname "$0")" && pwd)

T=$(mktemp -d "${TMPDIR:-/tmp}/notmuchfs-test.XXXXXX") || exit 1
M=$T/m/Maildir
mkdir -p "$T/b" "$T/mnt" "$M/cur" "$M/new" "$M/tmp"

# Keep the user's notmuch configuration and database out of reach.
export HOME=$T NOTMUCH_CONFIG=$T/nmcfg XDG_CONFIG_HOME=$T/.config \
       XDG_DATA_HOME=$T/.local/share
unset NOTMUCH_PROFILE NOTMUCH_DATABASE MAILDIR 2>/dev/null

# An ASan build (make check-asan) logs each report here; cleanup fails the
# test if there are any.
export ASAN_OPTIONS=${ASAN_OPTIONS:-detect_leaks=1:log_path=$T/sanitizer}
export UBSAN_OPTIONS=${UBSAN_OPTIONS:-print_stacktrace=1:log_path=$T/sanitizer}

IMAPD=${IMAPD:-/usr/lib/courier/courierimapd}

FAILED=0
FINISHED=0
FSPID=

chk() {
    if eval "$2"; then
        echo "ok: $1"
    else
        echo "BAD: $1"; FAILED=1
    fi
}

skip() { echo "skip: $1 ($2)"; }

# Fail the test now.
die() { echo "BAD: $1"; FAILED=1; exit 1; }

# Skip the whole test.
skip_all() { echo "skip: $1"; FINISHED=77; exit 77; }

need() {
    for tool in "$@"; do
        command -v "$tool" >/dev/null 2>&1 || skip_all "needs $tool"
    done
}

have_imapd() { [ -x "$IMAPD" ]; }

# The notmuch configuration. $1: the tags of new mail, $2: names
# 'notmuch new' ignores.
config() {
    printf '[database]\npath=%s/m\n[new]\ntags=%s\nignore=%s\n[maildir]\nsynchronize_flags=true\n' \
        "$T" "${1:-unread;inbox;}" "${2:-}" > "$NOTMUCH_CONFIG"
}

# A message. $1: its file, $2: its Message-ID (without "@x") and Subject.
msg() {
    printf 'From: a@x\nTo: b@x\nSubject: %s\nMessage-ID: <%s@x>\n\nbody %s\n' \
        "$2" "$2" "$2" > "$1"
}

# A real path as its virtual name: every / is a #. The cur/ or new/ the file
# is in is not part of the name.
P=$(echo "$M" | tr / '#')

# Mount notmuchfs on $T/mnt in the foreground, in the background, with mount
# options "$@" added to backing_dir and mail_dir. Its stderr goes to $T/err.
mount_fs() {
    "$BIN" "$T/mnt" -f -o backing_dir="$T/b" -o mail_dir="$T/m" "$@" \
        2>> "$T/err" &
    FSPID=$!
    i=0
    while ! mountpoint -q "$T/mnt"; do
        i=$((i + 1))
        if [ $i -gt 50 ] || ! kill -0 $FSPID 2>/dev/null; then
            cat "$T/err"; FSPID=; die "mount"
        fi
        sleep 0.1
    done
}

# Unmount, and check that notmuchfs exits cleanly, with no failed assertion.
umount_fs() {
    fusermount3 -u "$T/mnt" || die "unmount"
    if [ -n "$FSPID" ]; then
        wait $FSPID; rc=$?; FSPID=
        chk "notmuchfs exits cleanly (exit $rc)" '[ $rc = 0 ]'
    fi
    chk "no assertion failed" '! grep -qa Assertion "$T/err" 2>/dev/null'
}

# The names an IMAP server keys message UIDs on, in directory $1: each file
# name up to its ':' (where the maildir flags start).
keys() { ls "$1" | sed 's/:.*//' | tr '\n' ' '; }

# Lay a view out for courierimapd, as an IMAP server on notmuchfs is set up:
# a real directory with tmp/ (the mount's own is fake), and cur/ and new/
# linked into the mount. $1: the query.
imap_view() {
    mkdir -p "$T/view/tmp"
    ln -s "$T/mnt/$1/cur" "$T/view/cur"; ln -s "$T/mnt/$1/new" "$T/view/new"
}

# Send IMAP commands "$@" to courierimapd on the view, then log out; print
# its replies. $IMAP_ENV: more environment for courierimapd.
imap() {
    ( cd "$T/view" &&
      { n=0; for c in "$@"; do n=$((n + 1)); echo "t$n $c"; done
        echo 'z LOGOUT'; } |
      env -i HOME="$T" AUTHENTICATED=x ${IMAP_ENV:-} "$IMAPD" . 2>&1 |
      tr -d '\r' )
}

# Each message in the view's INBOX as "subject=UID".
imap_uids() {
    imap 'SELECT INBOX' 'FETCH 1:* (UID BODY.PEEK[HEADER.FIELDS (SUBJECT)])' |
        awk '/^\* [0-9]+ FETCH \(UID/ { u = $5 } /^Subject:/ { print $2 "=" u }' |
        tr '\n' ' '
}

# The pids of every process still running in $T: a notmuchfs that
# daemonised, or a helper a test left behind.
procs_in_t() {
    for d in /proc/[0-9]*; do
        tr '\0' ' ' < $d/cmdline 2>/dev/null | grep -qF "$T/" &&
            [ "${d#/proc/}" != $$ ] && echo "${d#/proc/}"
    done
}

cleanup() {
    rc=$?
    trap - EXIT INT TERM
    mountpoint -q "$T/mnt" 2>/dev/null && fusermount3 -u -z "$T/mnt"
    [ -n "$FSPID" ] && wait $FSPID 2>/dev/null
    i=0
    while [ -n "$(procs_in_t)" ] && [ $i -lt 30 ]; do
        [ $i = 10 ] && kill $(procs_in_t) 2>/dev/null
        i=$((i + 1)); sleep 0.1
    done
    kill -9 $(procs_in_t) 2>/dev/null
    for f in "$T"/sanitizer.*; do
        [ -e "$f" ] || continue
        echo "BAD: sanitizer report $f:"; sed 's/^/    /' "$f"; FAILED=1
    done
    rm -rf --one-file-system "$T"
    if [ $FINISHED = 77 ]; then exit 77; fi
    if [ $FINISHED = 0 ] && [ $FAILED = 0 ]; then
        echo "BAD: the test stopped early (exit $rc)"; FAILED=1
    fi
    exit $FAILED
}
trap cleanup EXIT
trap 'exit 1' INT TERM

# Call at the end of a test, so that one that stops early fails.
finish() { FINISHED=1; exit $FAILED; }
