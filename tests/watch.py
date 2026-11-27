# Print each inotify event in a directory, one per line:
#   <seconds since START> <EVENT[|EVENT...]> <name>
# Usage: python3 watch.py DIR START
# where START is an epoch time, as "date +%s.%N" prints it.
#
# This file is part of notmuchfs
#
# Notmuchfs is free software, released under the GNU General Public
# License version 3 (or later).

import ctypes
import os
import struct
import sys
import time

NAMES = {0x2: 'MODIFY', 0x8: 'CLOSE_WRITE', 0x40: 'MOVED_FROM',
         0x80: 'MOVED_TO', 0x100: 'CREATE', 0x200: 'DELETE',
         0x400: 'DELETE_SELF', 0x800: 'MOVE_SELF'}

libc = ctypes.CDLL(None, use_errno=True)
fd = libc.inotify_init1(0)
if fd < 0 or libc.inotify_add_watch(fd, sys.argv[1].encode(), 0xfff) < 0:
    sys.exit('inotify: ' + os.strerror(ctypes.get_errno()))
t0 = float(sys.argv[2])
while True:
    buf = os.read(fd, 65536)
    i = 0
    while i < len(buf):
        wd, mask, cookie, length = struct.unpack_from('iIII', buf, i)
        name = buf[i + 16:i + 16 + length].rstrip(b'\0').decode()
        events = '|'.join(v for k, v in NAMES.items() if mask & k)
        if events:
            print('%.3f %s %s' % (time.time() - t0, events, name), flush=True)
        i += 16 + length
