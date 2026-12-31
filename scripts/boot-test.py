#!/usr/bin/env python3
"""Boot an installed disk in QEMU and check that its desktop works.

usage: boot-test.py DISK OUTDIR [--timeout SECONDS] [--update-to DIGEST]

A check runs inside the guest and reports on the serial port. Every image must
reach its display manager, show a greeter on the screen and get a network. An
image that contains Plasma must also use SDDM, contain no GNOME Shell, and keep
a Plasma session of a test user running. Screenshots and logs go to OUTDIR.
That session must have this image's KDE setup (docs/aurora.md).

With --update-to, the disk holds an older image. It is booted once to run
`bootc upgrade` and restart, which changes the disk, and then booted again for
the checks above. The image that runs then must be DIGEST. The log of the first
boot goes to OUTDIR/update. --timeout applies to each boot.

Nothing is installed in the image for this: systemd reads the check from the
VM's SMBIOS credentials, so the image under test is the one that ships.
"""
from __future__ import annotations

import argparse
import importlib.util
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("e2e_install", Path(__file__).with_name("e2e-install.py"))
e2e = importlib.util.module_from_spec(spec)
# dataclasses and annotations look the module up here
sys.modules["e2e_install"] = e2e
spec.loader.exec_module(e2e)

PREFIX = "boot-test:"

GUEST = r'''#!/usr/bin/python3
import json, os, subprocess, tempfile, time

USER = "boottest"
# Both are set only by boot-test.py --update-to.
UPDATE_TO = os.environ.get("BOOT_TEST_UPDATE_TO", "")
UPDATING = os.environ.get("BOOT_TEST_STEP") == "update"
ESP_TYPE = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
# What a new user must get (docs/aurora.md).
THEME = "io.github.danathar.dakotakde.desktop"
PANEL = ("launchers=preferred://browser,applications:io.github.kolunmi.Bazaar.desktop,"
         "applications:org.kde.konsole.desktop,preferred://filemanager")


def say(text):
    print("boot-test: " + text, flush=True)


def out(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout.strip()


def ok(*cmd):
    return subprocess.run(cmd, capture_output=True).returncode == 0


def wait(seconds, condition):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if condition():
            return True
        time.sleep(1)
    return False


def seat_users():
    rows = [line.split() for line in out("loginctl", "list-sessions", "--no-legend").splitlines()]
    return [r[2] for r in rows if len(r) > 3 and r[3] == "seat0"]


def running(name):
    return ok("pgrep", "-u", USER, "-x", name)


def check(name, good):
    say(("ok " if good else "FAILED ") + name)
    return good


def setting(name, text):
    """Whether a settings file of the test user has the text. Plasma saves late."""
    path = os.path.expanduser("~" + USER) + "/.config/" + name
    return wait(60, lambda: text in out("cat", path))


def check_setup():
    """The KDE setup of a new user, the extra programs and the commands."""
    results = [
        check("the desktop theme is this image's", setting("kdedefaults/package", THEME)),
        check("the panel has this image's programs", setting("plasma-org.kde.plasma.desktop-appletsrc", PANEL)),
        # Konsole is not among Plasma's own favourites.
        check("the start menu has this image's favourites",
              setting("kactivitymanagerd-statsrc", "org.kde.konsole.desktop")),
    ]
    for name in ("kate", "ksystemlog", "fish", "plasma-browser-integration-host"):
        results.append(check(name + " is in the image", ok("sh", "-c", "command -v " + name)))
    commands = out("ujust", "--list")
    results.append(check("ujust lists this image's commands", "dakota-cli" in commands))
    results.append(check("ujust lists no command for Bluefin only", "bluefin-cli" not in commands))
    # Licence texts name Aurora on purpose.
    names = out("grep", "-rIlE", "getaurora|get-aurora-dev", "--exclude-dir=licenses", "/etc", "/usr/share")
    if names:
        say("files that name Aurora: " + " ".join(names.split()))
    results.append(check("no file presents Aurora as this image", not names))
    return results


def booted_digest():
    status = json.loads(out("bootc", "status", "--format=json", "--format-version=1"))
    return status["status"]["booted"]["image"]["imageDigest"]


def boot_space():
    rows = [line.split() for line in out("lsblk", "-rno", "PATH,PARTTYPE").splitlines()]
    esp = next((r[0] for r in rows if len(r) > 1 and r[1] == ESP_TYPE), "")
    if not esp:
        return "not found"
    where = tempfile.mkdtemp()
    # Read-only fails if the system has it mounted writable already.
    if not (ok("mount", "-o", "ro", esp, where) or ok("mount", esp, where)):
        return "could not be mounted"
    fs = os.statvfs(where)
    ok("umount", where)
    os.rmdir(where)
    return "%d of %d MiB free" % (fs.f_bavail * fs.f_frsize >> 20, fs.f_blocks * fs.f_frsize >> 20)


def update():
    digest = booted_digest()
    say("installed image is " + digest)
    results = [check("the installed image is not the update yet", digest != UPDATE_TO)]
    results.append(check("network is up", wait(120, lambda: ok("nm-online", "-q", "-t", "1"))))
    # The automatic update must not run at the same time.
    ok("systemctl", "stop", "uupd.timer", "uupd.service")
    say("boot partition before the update: " + boot_space())
    done = subprocess.run(("bootc", "upgrade"), capture_output=True, text=True)
    print(done.stdout + done.stderr, flush=True)
    results.append(check("bootc upgrade finishes", done.returncode == 0))
    say("boot partition after the update: " + boot_space())
    return all(results)


def main():
    results = []
    if UPDATE_TO:
        digest = booted_digest()
        say("running image is " + digest)
        results.append(check("the running image is the update", digest == UPDATE_TO))
        # bootc puts the update in place during shutdown, after the figures of
        # the first boot were taken.
        say("boot partition after the restart: " + boot_space())
    dm = "display-manager.service"
    results.append(check("display manager is active", wait(120, lambda: ok("systemctl", "is-active", "-q", dm))))
    results.append(check("greeter is on the screen", wait(90, lambda: bool(seat_users()))))
    results.append(check("network is up", wait(60, lambda: ok("nm-online", "-q", "-t", "1"))))
    time.sleep(8)
    say("SHOT greeter")
    time.sleep(4)

    if os.path.exists("/usr/bin/plasmashell"):
        results.append(check("login screen is SDDM", out("systemctl", "show", "-P", "Id", dm) == "sddm.service"))
        results.append(check("GNOME Shell is not in the image", not os.path.exists("/usr/bin/gnome-shell")))
        ok("useradd", "-m", USER)
        os.makedirs("/etc/sddm.conf.d", exist_ok=True)
        with open("/etc/sddm.conf.d/zz-boot-test.conf", "w") as conf:
            conf.write("[Autologin]\nUser=" + USER + "\nSession=plasma.desktop\n")
        ok("systemctl", "restart", "sddm.service")
        both = lambda: running("plasmashell") and running("kwin_wayland")
        results.append(check("Plasma session starts", wait(180, both)))
        time.sleep(30)
        results.append(check("Plasma session keeps running", both()))
        say("SHOT plasma")
        time.sleep(4)
        # The update test boots published images, which can be older than this check.
        if not UPDATE_TO:
            results += check_setup()
        if not all(results):
            say("journal of the session follows")
            print(out("journalctl", "-b", "--no-pager", "-n", "150", "-u", "sddm.service", "_UID=" + out("id", "-u", USER)), flush=True)

    say("failed units: " + (" ".join(l.split()[0] for l in out(
        "systemctl", "list-units", "--failed", "--no-legend", "--plain").splitlines()) or "none"))
    return all(results)


try:
    good = update() if UPDATING else main()
except Exception as exc:
    say("FAILED check crashed: " + repr(exc))
    good = False
say("PASS" if good else "FAIL")
if UPDATING and good:
    ok("systemctl", "reboot")
'''

# Type=exec, so graphical.target does not wait for the check.
UNIT = """[Unit]
Description=Check the booted image and report on the serial port
After=display-manager.service

[Service]
Type=exec
StandardOutput=file:/dev/ttyS0
StandardError=file:/dev/ttyS0
LoadCredential=boot-test-guest
ExecStart=/usr/bin/python3 %d/boot-test-guest
"""

EMERGENCY = f"""[Unit]
Description=Report emergency mode on the serial port
DefaultDependencies=no

[Service]
Type=oneshot
StandardOutput=file:/dev/ttyS0
ExecStart=/usr/bin/echo {PREFIX} FAILED the system went to emergency mode
ExecStart=/usr/bin/echo {PREFIX} FAIL
"""


def boot(disk: Path, out: Path, work: Path, firmware: tuple[str, Path], converter: str, timeout: int,
         update_to: str = "", updating: bool = False) -> str:
    """Boot the disk and return the verdict: PASS, FAIL or why there is none."""
    out.mkdir(parents=True, exist_ok=True)
    serial = out / "serial.log"
    serial.write_text("")
    unit = UNIT
    if update_to:
        unit += f"Environment=BOOT_TEST_UPDATE_TO={update_to}\n"
    if updating:
        unit += "Environment=BOOT_TEST_STEP=update\n"
    # Only the update may change the disk.
    snapshot = "" if updating else "snapshot=on,"
    cmd = e2e.qemu_base_cmd(*firmware, serial, [
        "-drive", f"if=none,id=disk,format=raw,{snapshot}file={disk}",
        "-device", "virtio-blk-pci,drive=disk,bootindex=1",
    ], {
        "systemd.extra-unit.boot-test.service": unit,
        "systemd.extra-unit.boot-test-emergency.service": EMERGENCY,
        "systemd.unit-dropin.graphical.target": "[Unit]\nWants=boot-test.service\n",
        "systemd.unit-dropin.emergency.target": "[Unit]\nWants=boot-test-emergency.service\n",
        "boot-test-guest": GUEST,
    })
    cmd[cmd.index("-nic") + 1] = "user,model=virtio-net-pci"

    verdict = ""
    seen = 0
    with (out / "qemu.log").open("w") as log:
        proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=log)
        try:
            deadline = time.monotonic() + timeout
            while not verdict and time.monotonic() < deadline:
                ended = proc.poll() is not None
                text = serial.read_text(errors="replace")
                lines = text[: text.rfind("\n") + 1].splitlines()
                for line in lines[seen:]:
                    line = e2e.marker_line(line, PREFIX)
                    if not line.startswith(PREFIX):
                        continue
                    print(line, flush=True)
                    word = line[len(PREFIX):].strip()
                    if word.startswith("SHOT "):
                        e2e.capture_screenshot(proc, out / f"{word[5:]}.png", work, converter)
                    elif word in ("PASS", "FAIL"):
                        verdict = word
                        break
                seen = len(lines)
                if ended and not verdict:
                    verdict = f"QEMU exited with status {proc.returncode}"
                time.sleep(0.2)
            if not verdict:
                verdict = f"no result within {timeout} seconds"
                e2e.capture_screenshot(proc, out / "timeout.png", work, converter)
            if updating and verdict == "PASS":
                # bootc puts the update in place while the system shuts down.
                # QEMU runs with -no-reboot, so it exits when the guest restarts.
                try:
                    if proc.wait(timeout=timeout) != 0:
                        verdict = f"QEMU exited with status {proc.returncode}"
                except subprocess.TimeoutExpired:
                    verdict = f"no restart within {timeout} seconds"
        finally:
            e2e.stop_qemu(proc)

    if verdict != "PASS":
        print(serial.read_text(errors="replace")[-6000:], file=sys.stderr)
    return verdict


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("disk", type=Path)
    parser.add_argument("outdir", type=Path)
    parser.add_argument("--timeout", type=int, default=900)
    parser.add_argument("--update-to", metavar="DIGEST", default="")
    args = parser.parse_args()

    disk = args.disk.resolve()
    out = args.outdir.resolve()
    code, vars_file = e2e.find_firmware()
    converter = e2e.find_converter()

    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        # Both boots of an update use the same firmware settings, as a computer does.
        variables = work / "vars.fd"
        shutil.copyfile(vars_file, variables)
        vm = (work, (code, variables), converter, args.timeout)
        if args.update_to:
            verdict = boot(disk, out / "update", *vm, args.update_to, updating=True)
            if verdict != "PASS":
                print(f"ERROR: update: {verdict}", file=sys.stderr)
                return 1
        verdict = boot(disk, out, *vm, args.update_to)

    if verdict == "PASS":
        return 0
    print(f"ERROR: boot test: {verdict}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
