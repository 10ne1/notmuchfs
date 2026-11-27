# Hold the notmuch database's write lock, as 'notmuch new' or 'notmuch tag'
# does while it runs.
# Usage: python3 lock.py DB_DIR READY SECONDS [FROM TO]
# Takes the lock on DB_DIR/.notmuch/xapian/flintlock, creates the file READY,
# holds the lock for SECONDS, then, given FROM and TO, renames FROM to TO (as
# 'notmuch tag' renames a file to sync its flags) and holds it 0.5 s more.
#
# This file is part of notmuchfs
#
# Notmuchfs is free software, released under the GNU General Public
# License version 3 (or later).

import fcntl
import os
import sys
import time

lock = open(os.path.join(sys.argv[1], '.notmuch', 'xapian', 'flintlock'), 'a')
fcntl.lockf(lock, fcntl.LOCK_EX)
open(sys.argv[2], 'w').close()
time.sleep(float(sys.argv[3]))
if len(sys.argv) > 5:
    try:
        os.rename(sys.argv[4], sys.argv[5])
    except OSError as e:
        print('--- lock holder: rename failed:', e.strerror, flush=True)
    time.sleep(0.5)
