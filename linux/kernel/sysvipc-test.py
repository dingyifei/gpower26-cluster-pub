#!/usr/bin/env python3
"""System V IPC check for the vegas kernel (fragment.config CONFIG_SYSVIPC=y, sysvipc-kabi.patch).

Run on the phone's Debian:  ssh root@<phone> python3 - < linux/kernel/sysvipc-test.py
Uses only libc through ctypes (no packages). Each part creates a private IPC object, uses it across a fork,
and removes it again. Exit 0 = all of shm, sem and msg work; with SYSVIPC off the first call fails with ENOSYS.
"""
import ctypes
import ctypes.util
import os
import sys

libc = ctypes.CDLL(ctypes.util.find_library("c") or "libc.so.6", use_errno=True)
IPC_PRIVATE, IPC_CREAT, IPC_RMID = 0, 0o1000, 0
C = ctypes
for fn, res, args in (("shmget", C.c_int, [C.c_int, C.c_size_t, C.c_int]),
                      ("shmat", C.c_void_p, [C.c_int, C.c_void_p, C.c_int]),
                      ("shmdt", C.c_int, [C.c_void_p]),
                      ("shmctl", C.c_int, [C.c_int, C.c_int, C.c_void_p]),
                      ("semget", C.c_int, [C.c_int, C.c_int, C.c_int]),
                      ("semop", C.c_int, [C.c_int, C.c_void_p, C.c_size_t]),
                      ("msgget", C.c_int, [C.c_int, C.c_int]),
                      ("msgsnd", C.c_int, [C.c_int, C.c_void_p, C.c_size_t, C.c_int]),
                      ("msgrcv", C.c_ssize_t, [C.c_int, C.c_void_p, C.c_size_t, C.c_long, C.c_int]),
                      ("msgctl", C.c_int, [C.c_int, C.c_int, C.c_void_p])):
    getattr(libc, fn).restype, getattr(libc, fn).argtypes = res, args
fails = 0


def check(name, ok, detail=""):
    global fails
    print(f"{'PASS' if ok else 'FAIL'} {name}{': ' + detail if detail else ''}")
    fails += not ok


def err():
    e = ctypes.get_errno()
    return f"errno {e} ({os.strerror(e)})"


# --- shared memory: the child writes, the parent reads the same page ---
shmid = libc.shmget(IPC_PRIVATE, 4096, IPC_CREAT | 0o600)
check("shmget", shmid >= 0, f"id {shmid}" if shmid >= 0 else err())
if shmid >= 0:
    addr = libc.shmat(shmid, None, 0)
    ok = addr not in (None, ctypes.c_void_p(-1).value)
    check("shmat", ok, hex(addr) if ok else err())
    if ok:
        buf = (ctypes.c_char * 64).from_address(addr)
        msg = b"vegas sysv shm %d" % os.getpid()
        pid = os.fork()
        if pid == 0:
            buf.value = msg
            os._exit(0)
        os.waitpid(pid, 0)
        check("shm shared across fork", buf.value == msg, repr(buf.value))
        libc.shmdt(ctypes.c_void_p(addr))
    r = libc.shmctl(shmid, IPC_RMID, None)
    check("shmctl IPC_RMID", r == 0, "" if r == 0 else err())


# --- semaphore: the child posts, the parent waits for it ---
class Sembuf(ctypes.Structure):
    _fields_ = [("sem_num", ctypes.c_ushort), ("sem_op", ctypes.c_short), ("sem_flg", ctypes.c_short)]


semid = libc.semget(IPC_PRIVATE, 1, IPC_CREAT | 0o600)
check("semget", semid >= 0, f"id {semid}" if semid >= 0 else err())
if semid >= 0:
    pid = os.fork()
    if pid == 0:
        libc.semop(semid, ctypes.byref(Sembuf(0, 1, 0)), 1)
        os._exit(0)
    r = libc.semop(semid, ctypes.byref(Sembuf(0, -1, 0)), 1)   # blocks until the child's +1
    os.waitpid(pid, 0)
    check("semop across fork", r == 0, "" if r == 0 else err())
    check("semctl IPC_RMID", libc.semctl(semid, 0, IPC_RMID) == 0)


# --- message queue: the child sends, the parent receives ---
MTEXT = 32


class Msg(ctypes.Structure):
    _fields_ = [("mtype", ctypes.c_long), ("mtext", ctypes.c_char * MTEXT)]


qid = libc.msgget(IPC_PRIVATE, IPC_CREAT | 0o600)
check("msgget", qid >= 0, f"id {qid}" if qid >= 0 else err())
if qid >= 0:
    pid = os.fork()
    if pid == 0:
        m = Msg(1, b"vegas sysv msg")
        libc.msgsnd(qid, ctypes.byref(m), MTEXT, 0)
        os._exit(0)
    m = Msg()
    n = libc.msgrcv(qid, ctypes.byref(m), MTEXT, 0, 0)
    os.waitpid(pid, 0)
    check("msgsnd/msgrcv across fork", n > 0 and m.mtext == b"vegas sysv msg", repr(m.mtext))
    check("msgctl IPC_RMID", libc.msgctl(qid, IPC_RMID, None) == 0)

for f in ("shmmax", "shmall", "sem", "msgmax"):
    try:
        print(f"/proc/sys/kernel/{f} = {open('/proc/sys/kernel/' + f).read().split()}")
    except OSError as e:
        print(f"/proc/sys/kernel/{f}: {e}")
print("sysvipc-test:", "OK" if fails == 0 else f"{fails} failure(s)")
sys.exit(1 if fails else 0)
