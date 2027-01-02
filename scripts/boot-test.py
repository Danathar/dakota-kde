#!/usr/bin/env python3
"""Boot an installed disk in QEMU and check that its desktop works.

usage: boot-test.py DISK OUTDIR [--timeout SECONDS] [--update-to DIGEST] [--zfs]

A check runs inside the guest and reports on the serial port. Every image must
reach its display manager, show a greeter on the screen and get a network. An
image that contains Plasma must also use SDDM, contain no GNOME Shell, have a
file manager that runs, have a released Plasma and not a development version, and
keep a Plasma session of a test user running with the administrator password
prompt in it. That session must have this image's KDE setup (docs/aurora.md).
Screenshots and logs go to OUTDIR.

With --update-to, the disk holds an older image. It is booted once to run
`bootc upgrade` and restart, which changes the disk, and then booted again for
the checks above. The image that runs then must be DIGEST. The log of the first
boot goes to OUTDIR/update. --timeout applies to each boot.

With --zfs, two more boots follow, with an empty second disk. The first makes a
ZFS pool on that disk, writes data and restarts, which changes the disk under
test too. The second must have imported and mounted the pool by itself, with the
data intact. Their logs go to OUTDIR/zfs-create and OUTDIR/zfs-check.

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
import json, os, re, subprocess, tempfile, time

USER = "boottest"
# Set only by boot-test.py --update-to and --zfs.
UPDATE_TO = os.environ.get("BOOT_TEST_UPDATE_TO", "")
STEP = os.environ.get("BOOT_TEST_STEP", "")
UPDATING = STEP == "update"
ESP_TYPE = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
# What a new user must get (docs/aurora.md).
THEME = "io.github.danathar.dakotakde.desktop"
PANEL = ("launchers=preferred://browser,applications:io.github.kolunmi.Bazaar.desktop,"
         "applications:org.kde.konsole.desktop,preferred://filemanager")
POOL = "boottest"
ZFS_DISK = "/dev/disk/by-id/virtio-zfs-scratch"
ZFS_DATA = bytes(range(256)) * 32768
# A feature that `zpool upgrade` would turn on.
ZFS_FEATURE = "feature@zstd_compress"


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


def plasma_version(program):
    """Three numbers, such as 6.8.4. Empty if the program does not say."""
    # As the user, like the file manager below.
    text = out("su", "-c", "QT_QPA_PLATFORM=offscreen /usr/bin/" + program + " --version", USER)
    found = re.search(r"\b(\d+)\.(\d+)\.(\d+)\b", text)
    return tuple(int(number) for number in found.groups()) if found else ()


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
    # It lets a browser from Flathub start programs outside its sandbox.
    found = out("find", "/usr", "-name", "browserintegrationflatpakintegrator.so")
    results.append(check("the module that opens the browser sandbox is not in the image", not found))
    # Firefox from Flathub can start the host through a proxy, with an argument.
    wrapper = "/usr/libexec/plasma-browser-integration-host-no-args"
    manifests = ("/usr/lib/mozilla/native-messaging-hosts", "/etc/chromium/native-messaging-hosts")
    results.append(check("browsers start the integration host without arguments",
                         ok("test", "-x", wrapper) and all(
                             f'"path": "{wrapper}"' in out("cat", folder + "/org.kde.plasma.browser_integration.json")
                             for folder in manifests)))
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


def zfs_create():
    say("kernel is " + os.uname().release)
    results = [check("ZFS module loads", ok("modprobe", "zfs"))]
    # The commands and the module each print their version.
    versions = out("zfs", "version").splitlines()
    say("ZFS is " + " ".join(versions))
    results.append(check("ZFS commands and module are the same version", len(versions) == 2
                         and versions[1] == versions[0].replace("zfs-", "zfs-kmod-", 1)))
    # -d: an old pool, without the features that newer releases have.
    results.append(check("ZFS pool is created", ok(
        "zpool", "create", "-d", "-m", "/var/mnt/" + POOL, POOL, ZFS_DISK)))
    results.append(check("ZFS file system is created", ok(
        "zfs", "create", "-o", "mountpoint=/var/lib/" + POOL, POOL + "/data")))
    if all(results):
        for folder in ("/var/mnt/", "/var/lib/"):
            with open(folder + POOL + "/data.bin", "wb") as data:
                data.write(ZFS_DATA)
        # Where ZFS mounts a pool by default. / is read-only, so the image has
        # to mount it under /var/mnt instead.
        results.append(check("ZFS pool gets the default mount point", ok(
            "zfs", "set", "-u", "mountpoint=/" + POOL, POOL)))
        results.append(check("ZFS pool is written", ok("zpool", "sync", POOL)))
    return all(results)


def zfs_data_in(folder):
    try:
        with open(folder + "/data.bin", "rb") as data:
            return data.read() == ZFS_DATA
    except OSError:
        return False


def zfs_check():
    results = [check("ZFS pool is imported after a restart",
                     out("zpool", "list", "-H", "-o", "health", POOL) == "ONLINE")]
    results.append(check("ZFS pool with the default mount point is mounted with its data",
                         zfs_data_in("/var/mnt/" + POOL)))
    results.append(check("ZFS file system with its own mount point is mounted with its data",
                         zfs_data_in("/var/lib/" + POOL)))
    results.append(check("ZFS pool passes a scrub", ok("zpool", "scrub", "-w", POOL)
                         and "is healthy" in out("zpool", "status", "-x", POOL)))
    results.append(check("ZFS pool was not upgraded",
                         out("zpool", "get", "-H", "-o", "value", ZFS_FEATURE, POOL) == "disabled"))
    if not all(results):
        say("journal of the ZFS services follows")
        print(out("zfs", "list", "-o", "name,mountpoint,canmount,mounted"), flush=True)
        print(out("journalctl", "-b", "--no-pager", "-u", "zfs*", "-u", "systemd-modules-load.service"), flush=True)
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
        # Running it, not only finding it, also catches a missing library.
        # su, because the image's util-linux is built without runuser.
        # The update test boots published images, which can be older than this check.
        if not UPDATE_TO:
            results.append(check("file manager runs", ok(
                "su", "-c", "QT_QPA_PLATFORM=offscreen /usr/bin/dolphin --version", USER)))
            shell, window_manager = plasma_version("plasmashell"), plasma_version("kwin_wayland")
            say("Plasma is %s, KWin is %s" % (shell, window_manager))
            # KDE gives development versions, betas and candidates 80 or more.
            results.append(check("Plasma is a released version", bool(shell) and shell[2] < 80))
            results.append(check("Plasma and KWin are from one release", bool(shell) and shell == window_manager))
        os.makedirs("/etc/sddm.conf.d", exist_ok=True)
        with open("/etc/sddm.conf.d/zz-boot-test.conf", "w") as conf:
            conf.write("[Autologin]\nUser=" + USER + "\nSession=plasma.desktop\n")
        ok("systemctl", "restart", "sddm.service")
        both = lambda: running("plasmashell") and running("kwin_wayland")
        results.append(check("Plasma session starts", wait(180, both)))
        # -f, because the process name is longer than pgrep -x can match.
        agent = lambda: out("pgrep", "-u", USER, "-f", "polkit-kde-authentication-agent-1")
        found = not UPDATE_TO and check("administrator password prompt is running", wait(60, agent))
        if not UPDATE_TO:
            results.append(found)
        first = agent() if found else ""
        time.sleep(30)
        results.append(check("Plasma session keeps running", both()))
        # A new process ID means it quit and was started again.
        if found:
            results.append(check("administrator password prompt keeps running", first and agent() == first))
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
    good = {"update": update, "zfs-create": zfs_create, "zfs-check": zfs_check}.get(STEP, main)()
except Exception as exc:
    say("FAILED check crashed: " + repr(exc))
    good = False
say("PASS" if good else "FAIL")
if STEP in ("update", "zfs-create") and good:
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
         update_to: str = "", step: str = "", scratch: Path | None = None) -> str:
    """Boot the disk and return the verdict: PASS, FAIL or why there is none."""
    out.mkdir(parents=True, exist_ok=True)
    serial = out / "serial.log"
    serial.write_text("")
    unit = UNIT
    if update_to:
        unit += f"Environment=BOOT_TEST_UPDATE_TO={update_to}\n"
    if step:
        unit += f"Environment=BOOT_TEST_STEP={step}\n"
    # Only these steps may change the disk. They end with a restart.
    restarts = step in ("update", "zfs-create")
    snapshot = "" if restarts else "snapshot=on,"
    cmd = e2e.qemu_base_cmd(*firmware, serial, [
        "-drive", f"if=none,id=disk,format=raw,{snapshot}file={disk}",
        "-device", "virtio-blk-pci,drive=disk,bootindex=1",
        *(["-drive", f"if=none,id=scratch,format=raw,file={scratch}",
           "-device", "virtio-blk-pci,drive=scratch,serial=zfs-scratch"] if scratch else []),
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
            if restarts and verdict == "PASS":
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
    parser.add_argument("--zfs", action="store_true")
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
            verdict = boot(disk, out / "update", *vm, args.update_to, step="update")
            if verdict != "PASS":
                print(f"ERROR: update: {verdict}", file=sys.stderr)
                return 1
        verdict = boot(disk, out, *vm, args.update_to)
        if verdict == "PASS" and args.zfs:
            scratch = work / "zfs.raw"
            with scratch.open("wb") as empty:
                empty.truncate(1024**3)
            for step in ("zfs-create", "zfs-check"):
                verdict = boot(disk, out / step, *vm, step=step, scratch=scratch)
                if verdict != "PASS":
                    print(f"ERROR: {step}: {verdict}", file=sys.stderr)
                    return 1

    if verdict == "PASS":
        return 0
    print(f"ERROR: boot test: {verdict}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
