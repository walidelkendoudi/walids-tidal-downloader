#!/usr/bin/env python3

import fcntl
import os
import stat
import sys
import uuid
from pathlib import Path



def recover_abandoned_staging(root):
    versions = root / "versions"

    if not versions.is_dir():
        return

    recovery = root / "interrupted-installations"

    for entry in sorted(versions.glob(".staging.*")):
        info = entry.lstat()

        if not stat.S_ISDIR(info.st_mode):
            continue

        if info.st_uid != os.getuid():
            continue

        recovery.mkdir(mode=0o700, exist_ok=True)

        destination = recovery / (
            entry.name.lstrip(".") + "-" + uuid.uuid4().hex
        )

        entry.rename(destination)

        print(
            f"=== Recovered abandoned staging: {destination.name} ===",
            flush=True,
        )


def main():
    if len(sys.argv) < 3:
        print("ERROR: Missing installer arguments", file=sys.stderr)
        return 64

    engine = sys.argv[1]
    command = sys.argv[2:]

    if engine not in ("ffmpeg", "tiddl"):
        print("ERROR: Invalid engine", file=sys.stderr)
        return 64

    os.umask(0o077)

    root = (
        Path.home()
        / "Library/Application Support"
        / "WalidsMusicDownloader"
        / engine
    )

    root.mkdir(parents=True, exist_ok=True)

    lock_path = root / "installer.lock"

    fd = os.open(
        lock_path,
        os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW,
        0o600,
    )

    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise RuntimeError("Invalid installer lock file")

        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print(
                f"ERROR: {engine} installation already running",
                file=sys.stderr,
            )
            return 75

        recover_abandoned_staging(root)

        os.set_inheritable(fd, True)
        os.environ["WALIDS_INSTALLER_LOCK_FD"] = str(fd)

        print(
            f"=== Exclusive {engine} installer lock acquired ===",
            flush=True,
        )

        os.execv(command[0], command)

    finally:
        os.close(fd)


if __name__ == "__main__":
    sys.exit(main())
