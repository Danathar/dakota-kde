#!/usr/bin/env python3
"""Build Dakota's live ISO with a KDE live session.

usage: build-kde.py IMAGE_LAYOUT OUTPUT_DIR [IMAGE_REFERENCE]

`just iso` runs this in the sandbox of dakota.bst:iso/tools.bst. The ISO is
built by Dakota's own build.py. This only changes the live session that
build.py puts on it, for an image that logs in with SDDM: the files in live/
go on top, and the installer starts through the KDE versions of its two
programs (live/var/opt/dakota-installer). An image without SDDM gets Dakota's
live session as it is.

Everything here fails the build when Dakota's files no longer look as
expected, so a new Dakota commit cannot give an ISO without an installer.
"""
from __future__ import annotations

import shutil
import sys
from pathlib import Path

TOOLS = "/usr/libexec/dakota-live-iso"
LIVE = Path(__file__).resolve().parent / "live"
# Both go away as a whole when the installed system first starts.
REMOVED_WHOLE = ("/var/home/live/", "/var/opt/dakota-installer/")
# SDDM's note of who logged in last. It would still name the live user.
SDDM_STATE = "/var/lib/sddm/state.conf"
DESKTOP_ENTRY = "org.projectbluefin.Installer.desktop"


def replace(build, path: Path, old: str, new: str) -> None:
    """Replace `old` in one of Dakota's files, which has to contain it."""
    if not path.is_file() or old not in path.read_text():
        raise build.BuildFailed(f"Dakota's {path.name} no longer contains {old!r}; adapt iso/build-kde.py")
    build.rewrite(path, lambda text: text.replace(old, new))


def live_files() -> list[Path]:
    """The files in live/, relative to it."""
    return sorted(path.relative_to(LIVE) for path in LIVE.rglob("*")
                  if path.is_file() and "__pycache__" not in path.parts)


def add_files(etc: Path, var: Path) -> None:
    """Copy live/ over the live session. The modes are set here, because a
    checkout's modes depend on the umask of whoever made it."""
    for name in live_files():
        source = LIVE / name
        target = {"etc": etc, "var": var}[name.parts[0]].joinpath(*name.parts[1:])
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        target.chmod(0o755 if source.stat().st_mode & 0o100 else 0o644)


def added_paths() -> list[str]:
    """What live/ adds outside the directories that are removed as a whole,
    as paths on the running system."""
    return [path for path in (f"/{name}" for name in live_files()) if not path.startswith(REMOVED_WHOLE)]


def kde_session(build, etc: Path, var: Path) -> None:
    """Make Dakota's live session, already in `etc` and `var`, a KDE one."""
    add_files(etc, var)
    for entry in (etc / "xdg/autostart" / DESKTOP_ENTRY, var / "usrlocal/share/applications" / DESKTOP_ENTRY):
        replace(build, entry, "OnlyShowIn=GNOME;", "OnlyShowIn=KDE;")
        replace(build, entry, "/var/opt/dakota-installer/installer.py", "/var/opt/dakota-installer/kde-installer.py")
    replace(build, etc / "systemd/system/dakota-installer.service",
            "/var/opt/dakota-installer/daemon.py", "/var/opt/dakota-installer/kde-daemon.py")
    # cleanup.py works through this list on the installed system's first boot.
    cleanup = var / "opt/dakota-installer/cleanup-paths"
    build.rewrite(cleanup, lambda text: text.rstrip("\n") + "\n" + "\n".join([*added_paths(), SDDM_STATE]) + "\n")


def with_kde_session(build) -> None:
    """Have build.py set up a KDE live session for an image with SDDM."""
    dakota_session = build.live_session

    def live_session(etc: Path, var: Path, tree: Path) -> None:
        has_gdm = (etc / "gdm").exists()
        dakota_session(etc, var, tree)
        if not (etc / "sddm.conf.d").is_dir():
            print("the image has no SDDM: keeping Dakota's live session")
            return
        if not has_gdm:
            # Dakota's automatic login. Nothing reads it here.
            shutil.rmtree(etc / "gdm")
        kde_session(build, etc, var)
        print("the live session is KDE Plasma")

    build.live_session = live_session


def main(argv: list[str]) -> int:
    sys.path.insert(0, TOOLS)
    import build
    with_kde_session(build)
    return build.main(argv)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
