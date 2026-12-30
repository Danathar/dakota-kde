#!/usr/bin/env python3
"""Boot an installed disk in QEMU and check that its desktop works.

usage: boot-test.py DISK OUTDIR [--timeout SECONDS]

A check runs inside the guest and reports on the serial port. Every image must
reach its display manager, show a greeter on the screen and get a network. An
image that contains Plasma must also use SDDM, contain no GNOME Shell, and keep
a Plasma session of a test user running. Screenshots and logs go to OUTDIR.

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
import os, subprocess, time

USER = "boottest"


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


def main():
    results = []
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
        if not all(results):
            say("journal of the session follows")
            print(out("journalctl", "-b", "--no-pager", "-n", "150", "-u", "sddm.service", "_UID=" + out("id", "-u", USER)), flush=True)

    say("failed units: " + (" ".join(l.split()[0] for l in out(
        "systemctl", "list-units", "--failed", "--no-legend", "--plain").splitlines()) or "none"))
    return all(results)


try:
    good = main()
except Exception as exc:
    say("FAILED check crashed: " + repr(exc))
    good = False
say("PASS" if good else "FAIL")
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


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("disk", type=Path)
    parser.add_argument("outdir", type=Path)
    parser.add_argument("--timeout", type=int, default=900)
    args = parser.parse_args()

    out = args.outdir.resolve()
    out.mkdir(parents=True, exist_ok=True)
    serial = out / "serial.log"
    serial.write_text("")
    code, vars_file = e2e.find_firmware()
    converter = e2e.find_converter()

    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        variables = work / "vars.fd"
        shutil.copyfile(vars_file, variables)
        cmd = e2e.qemu_base_cmd(code, variables, serial, [
            "-drive", f"if=none,id=disk,format=raw,snapshot=on,file={args.disk.resolve()}",
            "-device", "virtio-blk-pci,drive=disk,bootindex=1",
        ], {
            "systemd.extra-unit.boot-test.service": UNIT,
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
                deadline = time.monotonic() + args.timeout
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
                    verdict = f"no result within {args.timeout} seconds"
                    e2e.capture_screenshot(proc, out / "timeout.png", work, converter)
            finally:
                e2e.stop_qemu(proc)

    if verdict == "PASS":
        return 0
    print(serial.read_text(errors="replace")[-6000:], file=sys.stderr)
    print(f"ERROR: boot test: {verdict}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
