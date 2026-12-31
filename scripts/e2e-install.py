#!/usr/bin/env python3
"""Boot a live ISO in QEMU, install to a virtual disk, and boot the disk.

usage: e2e-install.py ISO OUTDIR [--timeout SECONDS] [--boot-timeout SECONDS] [--disk PATH]

Phase 1 boots the live ISO with an empty target disk, checks that the live
session opens the installer window and its account form, captures screenshots
(step-01-live-welcome.png, step-02-account-setup.png,
step-03-install-finished.png), and runs the installer over D-Bus, with an
account to make, until it powers off. Phase 2 boots the installed disk on its
own. It must show the SDDM login screen (step-04-disk-boot.png), hold nothing
of the live session, take the account's password for a login, and start a
Plasma session for the account (step-05-logged-in.png).

Environment:
  QEMU          QEMU binary (default: qemu-system-x86_64)
  QEMU_MEMORY   Guest RAM (default: 6G)
  QEMU_ARGS     Extra QEMU arguments
  OVMF_CODE     Path to UEFI code firmware (auto-detected if unset)
  OVMF_VARS     Path to UEFI vars template (auto-detected if unset)
"""
from __future__ import annotations

import argparse
import base64
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

DISK_SIZE = 40 * 1024**3  # sparse; the install writes ~14 GB
POLL_INTERVAL = 0.2

INSTALL_PREFIX = "e2e-install:"
INSTALL_EMERGENCY = f"{INSTALL_PREFIX} emergency mode"
INSTALL_PASS = f"{INSTALL_PREFIX} PASS"
INSTALL_FAIL = f"{INSTALL_PREFIX} FAIL"
INSTALL_END = f"{INSTALL_PREFIX} end"
INSTALL_STAGES = [
    ("live-welcome", "step-01-live-welcome.png"),
    ("account-setup", "step-02-account-setup.png"),
    ("install-finished", "step-03-install-finished.png"),
]

BOOT_PREFIX = "e2e-boot:"
BOOT_EMERGENCY = f"{BOOT_PREFIX} emergency mode"
BOOT_FAILED_UNITS = f"{BOOT_PREFIX} failed units"
BOOT_END = f"{BOOT_PREFIX} end"
BOOT_PASS = f"{BOOT_PREFIX} PASS"
BOOT_FAIL = f"{BOOT_PREFIX} FAIL"
BOOT_STAGES = [
    ("login-screen", "step-04-disk-boot.png"),
    ("logged-in", "step-05-logged-in.png"),
]

# The account the test makes on its throwaway disk.
TEST_FULL_NAME = "Test Person"
TEST_USER = "tester"
TEST_PASSWORD = "Violet-Kettle-93-Harbour"

FIRMWARE_PATHS = [
    ("/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_VARS_4M.fd"),
    ("/usr/share/OVMF/OVMF_CODE.fd", "/usr/share/OVMF/OVMF_VARS.fd"),
    ("/usr/share/edk2/ovmf/OVMF_CODE.fd", "/usr/share/edk2/ovmf/OVMF_VARS.fd"),
    ("/usr/share/qemu/edk2-x86_64-code.fd", "/usr/share/qemu/edk2-i386-vars.fd"),
]

GUEST_SCRIPT = """#!/usr/bin/python3
from __future__ import annotations

import os
import subprocess
import sys
import time

PREFIX = "e2e-install:"
BUS = "org.gnome.Installer1"
OBJECT = "/org/gnome/Installer"
LIVE_USER = "live"
SEAT = "seat0"
APP = "/var/opt/dakota-installer/kde-installer.py"
APP_ID = "org.projectbluefin.Installer"
CLEANUP_MARKER = "/etc/dakota-live-cleanup-pending"


class Failed(Exception):
    pass


def say(text: str) -> None:
    print(f"{PREFIX} {text}", flush=True)


def output(*cmd: str) -> str:
    return subprocess.run(cmd, capture_output=True, text=True).stdout


def sessions() -> list[tuple[str, str, str]]:
    rows = []
    for line in output("loginctl", "list-sessions", "--no-legend").splitlines():
        fields = line.split()
        if len(fields) >= 4:
            rows.append((fields[0], fields[2], fields[3]))
    return rows


def on_seat(rows: list[tuple[str, str, str]], user: str) -> bool:
    return any(u == user and seat == SEAT for _, u, seat in rows)


def wait(seconds: float, condition, every: float = 0.5):
    deadline = time.monotonic() + seconds
    while True:
        value = condition()
        if value or time.monotonic() >= deadline:
            return value
        time.sleep(every)


def installer():
    import dbus
    try:
        proxy = dbus.SystemBus().get_object(BUS, OBJECT)
        iface = dbus.Interface(proxy, dbus_interface=BUS)
        iface.GetStatus()
        return iface
    except dbus.DBusException:
        return None


def as_live(*cmd: str) -> subprocess.CompletedProcess:
    # In the live user's service manager, as the desktop starts programs.
    return subprocess.run(["systemd-run", "--quiet", "--user", f"--machine={LIVE_USER}@", "--collect", *cmd],
                          capture_output=True, text=True)


def app_runs() -> bool:
    return subprocess.run(["pgrep", "-u", LIVE_USER, "-f", APP], capture_output=True).returncode == 0


def check_app() -> None:
    if not app_runs():
        raise Failed("the installer window is not open")
    log = output("journalctl", "-b", "--no-pager", "-o", "cat", f"_UID={os.stat('/var/home/live').st_uid}")
    if "Traceback" in log:
        print(log[log.index("Traceback"):][:3000], flush=True)
        raise Failed("the installer window reported an error")


def run_install() -> None:
    import dbus
    if not wait(300, lambda: on_seat(sessions(), LIVE_USER)):
        raise Failed("the live session did not start")
    daemon = wait(60, installer)
    if not daemon:
        raise Failed("the install daemon did not answer")
    if not wait(120, app_runs):
        raise Failed("the live session did not open the installer")

    time.sleep(15)
    check_app()
    say("STAGE live-welcome")
    time.sleep(3)

    # The form that asks for the first account. Nothing types into it: the
    # install below gives the daemon what the form would.
    form = as_live("--wait", "--pipe", "busctl", "--user", "call", APP_ID, "/org/projectbluefin/Installer",
                   "org.gtk.Actions", "Activate", "sava{sv}", "account-form", "0", "0")
    if form.returncode != 0:
        raise Failed(f"the account form did not open: {form.stderr.strip()}")
    time.sleep(5)
    check_app()
    say("STAGE account-setup")
    time.sleep(3)
    subprocess.run(["pkill", "-u", LIVE_USER, "-f", APP])

    offered = [disk for disk in daemon.GetDisks() if not disk[6]]
    if not offered:
        raise Failed("the installer offers no disk to install on")
    name, ident = str(offered[0][0]), str(offered[0][1])
    options = dbus.Dictionary({"encrypt": dbus.Boolean(False), "secure-boot": dbus.Boolean(False)}, signature="sv")
    try:
        daemon.Install(name, ident, options)
    except dbus.DBusException:
        pass
    else:
        raise Failed("the installer installs without an account to log in with")
    daemon.SetAccount("@FULL_NAME@", "@USER@", "@PASSWORD@")
    daemon.Install(name, ident, options)
    say(f"installing on {name}")

    def state() -> str:
        return str(daemon.GetStatus()[0])

    wait(300, lambda: state() != "preparing", every=1)
    if state() not in ("installing", "finished"):
        raise Failed(f"the install did not start: {state()} ({daemon.GetStatus()[5]})")
    # Opened again, the window shows the running install and then its result.
    as_live(APP)

    step = ""
    deadline = time.monotonic() + 1800
    while state() == "installing":
        if time.monotonic() >= deadline:
            raise Failed(f"the install did not finish within 30 minutes (at: {step})")
        current = str(daemon.GetStatus()[1])
        if current != step:
            step = current
            say(f"progress {step}")
        time.sleep(5)

    if state() != "finished":
        raise Failed(f"install ended as {state()}: {daemon.GetStatus()[5]}")
    if not os.path.exists(CLEANUP_MARKER):
        raise Failed("install did not schedule live session cleanup")

    time.sleep(8)
    check_app()
    say("STAGE install-finished")
    time.sleep(5)
    say("PASS")


def main() -> int:
    try:
        run_install()
    except Failed as exc:
        say(f"FAIL {exc}")
    except Exception as exc:
        say(f"FAIL {type(exc).__name__}: {exc}")
    finally:
        say("end")
        subprocess.run(["sync"])
        subprocess.run(["systemctl", "poweroff"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
""".replace("@FULL_NAME@", TEST_FULL_NAME).replace("@USER@", TEST_USER).replace("@PASSWORD@", TEST_PASSWORD)

INSTALL_UNIT = """[Unit]
Description=Install from the live ISO and report milestones on the serial port
After=display-manager.service dakota-installer.service

[Service]
Type=oneshot
TimeoutStartSec=infinity
StandardOutput=file:/dev/ttyS0
StandardError=file:/dev/ttyS0
LoadCredential=e2e-install-guest
ExecStart=/usr/bin/python3 %d/e2e-install-guest
"""

INSTALL_EMERGENCY_UNIT = f"""[Unit]
Description=Report emergency mode on the serial port
DefaultDependencies=no

[Service]
Type=oneshot
StandardOutput=file:/dev/ttyS0
ExecStart=/usr/bin/echo {INSTALL_EMERGENCY}
"""

BOOT_GUEST_SCRIPT = r"""#!/usr/bin/python3
import ctypes
import grp
import os
import pwd
import subprocess
import time

USER, PASSWORD = "@USER@", "@PASSWORD@"
# What the live session had, and an installed system must not.
LEFTOVERS = (
    "/etc/sddm.conf.d/zz-dakota-live.conf",
    "/etc/sudoers.d/zz-dakota-live",
    "/etc/polkit-1/rules.d/49-dakota-live.rules",
    "/etc/xdg/autostart/org.projectbluefin.Installer.desktop",
    "/var/opt/dakota-installer",
    "/var/home/live",
)


class Failed(Exception):
    pass


def say(text):
    print("e2e-boot: " + text, flush=True)


def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


def wait(seconds, condition):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if condition():
            return True
        time.sleep(1)
    return False


def seat_users():
    rows = [line.split() for line in run("loginctl", "list-sessions", "--no-legend").stdout.splitlines()]
    return [r[2] for r in rows if len(r) > 3 and r[3] == "seat0"]


def running(name):
    return run("pgrep", "-u", USER, "-x", name).returncode == 0


def password_accepted(password):
    # Ask PAM as SDDM does when somebody types the password.
    libc, pam = ctypes.CDLL(None), ctypes.CDLL("libpam.so.0")

    class Message(ctypes.Structure):
        _fields_ = [("style", ctypes.c_int), ("text", ctypes.c_char_p)]

    class Response(ctypes.Structure):
        _fields_ = [("text", ctypes.c_void_p), ("code", ctypes.c_int)]

    ask = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.POINTER(Message)),
                           ctypes.POINTER(ctypes.POINTER(Response)), ctypes.c_void_p)

    class Conversation(ctypes.Structure):
        _fields_ = [("ask", ask), ("data", ctypes.c_void_p)]

    # PAM frees the answers, so they have to come from malloc.
    libc.calloc.restype = libc.strdup.restype = ctypes.c_void_p
    libc.calloc.argtypes = [ctypes.c_size_t, ctypes.c_size_t]
    libc.strdup.argtypes = [ctypes.c_char_p]

    @ask
    def answer(count, messages, responses, _):
        answers = ctypes.cast(libc.calloc(count, ctypes.sizeof(Response)), ctypes.POINTER(Response))
        for i in range(count):
            if messages[i].contents.style == 1:  # PAM_PROMPT_ECHO_OFF
                answers[i].text = libc.strdup(password.encode())
        responses[0] = answers
        return 0

    handle = ctypes.c_void_p()
    conversation = Conversation(answer, None)
    pam.pam_start.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(Conversation),
                              ctypes.POINTER(ctypes.c_void_p)]
    for call in (pam.pam_authenticate, pam.pam_acct_mgmt, pam.pam_end):
        call.argtypes = [ctypes.c_void_p, ctypes.c_int]
    if pam.pam_start(b"sddm", USER.encode(), ctypes.byref(conversation), ctypes.byref(handle)) != 0:
        raise Failed("PAM did not start")
    try:
        return pam.pam_authenticate(handle, 0) == 0 and pam.pam_acct_mgmt(handle, 0) == 0
    finally:
        pam.pam_end(handle, 0)


def check():
    dm = "display-manager.service"
    if not wait(120, lambda: run("systemctl", "is-active", "-q", dm).returncode == 0):
        raise Failed("the display manager is not running")
    if run("systemctl", "show", "-P", "Id", dm).stdout.strip() != "sddm.service":
        raise Failed("the login screen is not SDDM")
    if not wait(90, seat_users):
        raise Failed("the login screen did not appear")
    if set(seat_users()) != {"sddm"}:
        raise Failed("the screen is not at the login screen but with " + ", ".join(seat_users()))
    time.sleep(8)
    say("STAGE login-screen")
    time.sleep(4)

    left = [path for path in LEFTOVERS if os.path.lexists(path)]
    left += ["the account live"] * any(user.pw_name == "live" for user in pwd.getpwall())
    if left:
        raise Failed("left over from the live session: " + ", ".join(left))
    if USER not in [user.pw_name for user in pwd.getpwall()]:
        raise Failed("the account from the installer does not exist")
    if USER not in grp.getgrnam("wheel").gr_mem:
        raise Failed("the account is not an administrator")
    if password_accepted("not " + PASSWORD):
        raise Failed("the login screen accepts a wrong password")
    if not password_accepted(PASSWORD):
        raise Failed("the login screen refuses the password given to the installer")

    # SDDM cannot be typed into from here, so it logs the account in itself.
    with open("/etc/sddm.conf.d/zz-e2e.conf", "w") as conf:
        conf.write("[Autologin]\nUser=" + USER + "\nSession=plasma.desktop\n")
    run("systemctl", "restart", "sddm.service")
    desktop = lambda: running("plasmashell") and running("kwin_wayland")
    if not wait(180, desktop):
        raise Failed("the desktop did not start for the account")
    time.sleep(20)
    if not desktop():
        raise Failed("the desktop did not keep running")
    say("STAGE logged-in")
    time.sleep(4)


try:
    check()
    problem = ""
except Failed as exc:
    problem = str(exc)
except Exception as exc:
    problem = "the check crashed: " + repr(exc)
say("failed units")
print(run("systemctl", "list-units", "--failed", "--no-legend", "--plain").stdout, end="", flush=True)
say("end")
say("FAIL " + problem if problem else "PASS")
""".replace("@USER@", TEST_USER).replace("@PASSWORD@", TEST_PASSWORD)

# Type=exec, so graphical.target does not wait for the check.
BOOT_CHECK_UNIT = """[Unit]
Description=Report installed disk boot result on the serial port
After=display-manager.service

[Service]
Type=exec
StandardOutput=file:/dev/ttyS0
StandardError=file:/dev/ttyS0
LoadCredential=e2e-boot-guest
ExecStart=/usr/bin/python3 %d/e2e-boot-guest
"""

BOOT_EMERGENCY_UNIT = f"""[Unit]
Description=Report emergency mode on the serial port
DefaultDependencies=no

[Service]
Type=oneshot
StandardOutput=file:/dev/ttyS0
ExecStart=/usr/bin/echo {BOOT_EMERGENCY}
"""


def find_firmware() -> tuple[str, str]:
    """Locate OVMF code and vars firmware files."""
    env_code = os.environ.get("OVMF_CODE")
    env_vars = os.environ.get("OVMF_VARS")
    if env_code and env_vars:
        if Path(env_code).is_file() and Path(env_vars).is_file():
            return env_code, env_vars
        raise SystemExit(f"OVMF firmware not found at OVMF_CODE={env_code}, OVMF_VARS={env_vars}")
    for code, variables in FIRMWARE_PATHS:
        if Path(code).is_file() and Path(variables).is_file():
            return code, variables
    raise SystemExit("no OVMF/edk2 firmware found; install ovmf or edk2-ovmf")


def find_converter() -> str:
    """Locate ImageMagick convert/magick binary."""
    for cmd in ("magick", "convert"):
        found = shutil.which(cmd)
        if found:
            return found
    raise SystemExit("ImageMagick (magick or convert) is required")


def smbios_credentials(items: dict[str, str]) -> list[str]:
    """Encode systemd credentials as QEMU SMBIOS type-11 arguments."""
    args: list[str] = []
    for name, text in items.items():
        encoded = base64.b64encode(text.encode()).decode()
        args += ["-smbios", f"type=11,value=io.systemd.credential.binary:{name}={encoded}"]
    return args


def qemu_base_cmd(code: str, variables: Path, serial: Path, drives: list[str], creds: dict[str, str]) -> list[str]:
    """Build common QEMU command line for UEFI headless boot with monitor stdio."""
    qemu = os.environ.get("QEMU", "qemu-system-x86_64")
    if shutil.which(qemu) is None:
        raise SystemExit(f"QEMU binary not found: {qemu}")
    memory = os.environ.get("QEMU_MEMORY", "6G")
    if os.access("/dev/kvm", os.W_OK):
        accel = ["-machine", "q35,accel=kvm", "-cpu", "host"]
    else:
        accel = ["-machine", "q35", "-cpu", "max"]
    extra = shlex.split(os.environ.get("QEMU_ARGS", ""))
    return [
        qemu,
        *accel,
        "-smp", "4",
        "-m", memory,
        "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={code}",
        "-drive", f"if=pflash,format=raw,unit=1,file={variables}",
        *drives,
        *smbios_credentials(creds),
        "-nic", "none",
        "-display", "none",
        "-vga", "virtio",
        "-serial", f"file:{serial}",
        "-monitor", "stdio",
        "-no-reboot",
        *extra,
    ]


def capture_screenshot(proc: subprocess.Popen[bytes], png_path: Path, work: Path, converter: str) -> None:
    """Ask QEMU monitor for a screendump and convert it to PNG."""
    if proc.poll() is not None or proc.stdin is None:
        raise RuntimeError(f"cannot capture {png_path.name}: QEMU is not running")
    ppm_path = work / f"{png_path.stem}.ppm"
    ppm_path.unlink(missing_ok=True)
    proc.stdin.write(f"screendump {ppm_path}\n".encode())
    proc.stdin.flush()

    deadline = time.monotonic() + 10
    last_size = -1
    while time.monotonic() < deadline:
        if ppm_path.is_file():
            size = ppm_path.stat().st_size
            if size > 0 and size == last_size:
                break
            last_size = size
        time.sleep(0.05)

    if not ppm_path.is_file() or ppm_path.stat().st_size == 0:
        raise RuntimeError(f"QEMU produced no screenshot for {png_path.name}")

    subprocess.run([converter, str(ppm_path), str(png_path)], check=True)
    ppm_path.unlink(missing_ok=True)
    if not png_path.is_file() or png_path.stat().st_size == 0:
        raise RuntimeError(f"failed to convert screenshot {png_path.name}")
    print(f"==> {png_path.name}", flush=True)


def marker_line(line: str, prefix: str) -> str:
    """Drop console noise glued in front of a marker such as 'e2e-install:'."""
    line = line.strip()
    at = line.find(prefix)
    return line[at:] if at > 0 else line


def stop_qemu(proc: subprocess.Popen[bytes]) -> None:
    """Gracefully stop QEMU through its monitor, then terminate if needed."""
    if proc.poll() is None and proc.stdin is not None:
        try:
            proc.stdin.write(b"quit\n")
            proc.stdin.flush()
            proc.wait(timeout=20)
            return
        except (BrokenPipeError, OSError, subprocess.TimeoutExpired):
            pass
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=15)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5)


def install_and_capture(
    iso: Path,
    disk: Path,
    out: Path,
    work: Path,
    code: str,
    vars_template: Path,
    converter: str,
    timeout: int,
) -> None:
    """Boot the live ISO, capture installer screenshots, and install onto disk."""
    variables = work / "install-vars.fd"
    shutil.copyfile(vars_template, variables)
    serial = out / "install-serial.log"
    serial.write_text("")
    qemu_log = out / "install-qemu.log"

    drives = [
        "-drive", f"if=none,id=iso,format=raw,readonly=on,file={iso}",
        "-device", "virtio-blk-pci,drive=iso,bootindex=1",
        "-drive", f"if=none,id=target,format=raw,file={disk}",
        "-device", "virtio-blk-pci,drive=target,serial=e2e-install-target,bootindex=2",
    ]
    creds = {
        "systemd.extra-unit.e2e-install.service": INSTALL_UNIT,
        "systemd.extra-unit.e2e-emergency.service": INSTALL_EMERGENCY_UNIT,
        "systemd.unit-dropin.graphical.target": "[Unit]\nWants=e2e-install.service\n",
        "systemd.unit-dropin.emergency.target": "[Unit]\nWants=e2e-emergency.service\n",
        "e2e-install-guest": GUEST_SCRIPT,
    }
    cmd = qemu_base_cmd(code, variables, serial, drives, creds)

    stage_files = dict(INSTALL_STAGES)
    captured: set[str] = set()
    seen_lines = 0
    outcome: tuple[bool, str] | None = None

    def consume_serial() -> None:
        nonlocal seen_lines, outcome
        text = serial.read_text(errors="replace")
        complete = text[: text.rfind("\n") + 1]  # a half-written last line waits
        lines = [marker_line(ln, INSTALL_PREFIX) for ln in complete.splitlines()]
        for line in lines[seen_lines:]:
            if line == INSTALL_EMERGENCY:
                outcome = (False, "live ISO dropped to emergency mode")
                break
            if line.startswith(f"{INSTALL_PREFIX} STAGE "):
                stage = line.split(" STAGE ", 1)[1].strip()
                if stage in stage_files and stage not in captured:
                    capture_screenshot(proc, out / stage_files[stage], work, converter)
                    captured.add(stage)
            elif line.startswith(f"{INSTALL_PREFIX} progress "):
                print(f"    {line}", flush=True)
            elif line == INSTALL_PASS:
                outcome = (True, "")
                break
            elif line.startswith(f"{INSTALL_FAIL} "):
                outcome = (False, line[len(INSTALL_FAIL) + 1:].strip())
                break
        seen_lines = len(lines)

    with qemu_log.open("w") as qlog:
        proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=qlog)
        try:
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                consume_serial()
                if outcome is not None:
                    break
                if proc.poll() is not None:
                    consume_serial()
                    if outcome is None:
                        outcome = (False, f"QEMU exited with status {proc.returncode} during install")
                    break
                time.sleep(POLL_INTERVAL)

            if outcome is None:
                outcome = (False, f"install did not finish within {timeout} seconds")
            elif outcome[0]:
                try:
                    proc.wait(timeout=120)
                except subprocess.TimeoutExpired:
                    outcome = (False, "guest did not power off after install")
        finally:
            stop_qemu(proc)

    if not outcome[0]:
        tail = serial.read_text(errors="replace")[-3000:].strip()
        if tail:
            print(tail, file=sys.stderr)
        raise RuntimeError(f"install phase failed: {outcome[1]}")
    missing = [fname for stage, fname in INSTALL_STAGES if stage not in captured or not (out / fname).is_file()]
    if missing:
        raise RuntimeError(f"missing installer screenshots: {', '.join(missing)}")


def failed_units(console: str) -> list[str]:
    """Extract failed systemd unit names from disk boot serial log."""
    if BOOT_FAILED_UNITS not in console or BOOT_END not in console:
        return []
    listing = console.split(BOOT_FAILED_UNITS, 1)[1].split(BOOT_END, 1)[0]
    return [line.split()[0] for line in listing.splitlines() if line.strip()]


def boot_disk_and_capture(
    disk: Path,
    out: Path,
    work: Path,
    code: str,
    vars_template: Path,
    converter: str,
    timeout: int,
) -> None:
    """Boot the installed disk, and capture its login screen and the desktop of the new account."""
    variables = work / "boot-vars.fd"
    shutil.copyfile(vars_template, variables)
    serial = out / "disk-serial.log"
    serial.write_text("")
    qemu_log = out / "disk-qemu.log"

    drives = [
        "-drive", f"if=none,id=disk,format=raw,snapshot=on,file={disk}",
        "-device", "virtio-blk-pci,drive=disk,bootindex=1",
    ]
    creds = {
        "systemd.extra-unit.e2e-boot-check.service": BOOT_CHECK_UNIT,
        "systemd.extra-unit.e2e-boot-emergency.service": BOOT_EMERGENCY_UNIT,
        "systemd.unit-dropin.graphical.target": "[Unit]\nWants=e2e-boot-check.service\n",
        "systemd.unit-dropin.emergency.target": "[Unit]\nWants=e2e-boot-emergency.service\n",
        "e2e-boot-guest": BOOT_GUEST_SCRIPT,
    }
    cmd = qemu_base_cmd(code, variables, serial, drives, creds)

    shots = dict(BOOT_STAGES)
    captured: set[str] = set()
    outcome: tuple[bool, str] | None = None
    with qemu_log.open("w") as qlog:
        proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=qlog)
        try:
            deadline = time.monotonic() + timeout
            while outcome is None and time.monotonic() < deadline:
                ended = proc.poll() is not None
                text = serial.read_text(errors="replace")
                complete = text[: text.rfind("\n") + 1]  # a half-written last line waits
                for line in (marker_line(ln, BOOT_PREFIX) for ln in complete.splitlines()):
                    stage = line.removeprefix(f"{BOOT_PREFIX} STAGE ")
                    if stage in shots and stage != line and stage not in captured:
                        capture_screenshot(proc, out / shots[stage], work, converter)
                        captured.add(stage)
                    elif line == BOOT_EMERGENCY:
                        outcome = (False, "installed disk dropped to emergency mode")
                    elif line == BOOT_PASS:
                        outcome = (True, "")
                    elif line.startswith(f"{BOOT_FAIL} "):
                        outcome = (False, line[len(BOOT_FAIL) + 1:])
                    if outcome is not None:
                        break
                if outcome is None and ended:
                    outcome = (False, f"QEMU exited with status {proc.returncode} during disk boot")
                time.sleep(POLL_INTERVAL)
            if outcome is None:
                outcome = (False, f"installed disk gave no result within {timeout} seconds")
        finally:
            stop_qemu(proc)

    for unit in failed_units(serial.read_text(errors="replace")):
        print(f"::warning::installed disk: {unit} failed during boot", file=sys.stderr)
    if not outcome[0]:
        tail = serial.read_text(errors="replace")[-3000:].strip()
        if tail:
            print(tail, file=sys.stderr)
        raise RuntimeError(f"disk boot failed: {outcome[1]}")
    missing = [fname for stage, fname in BOOT_STAGES if stage not in captured]
    if missing:
        raise RuntimeError(f"missing disk boot screenshots: {', '.join(missing)}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("iso", type=Path, help="Live ISO path")
    parser.add_argument("outdir", type=Path, help="Output directory for screenshots and serial logs")
    parser.add_argument("--timeout", type=int, default=1800, help="Install timeout in seconds (default: 1800)")
    parser.add_argument("--boot-timeout", type=int, default=600, help="Disk boot timeout in seconds (default: 600)")
    parser.add_argument("--disk", type=Path, help="Path for the installed raw disk (default: temporary file)")
    args = parser.parse_args()

    if not args.iso.is_file():
        print(f"ERROR: no such ISO: {args.iso}", file=sys.stderr)
        return 1

    code, vars_file = find_firmware()
    converter = find_converter()
    out = args.outdir.resolve()
    out.mkdir(parents=True, exist_ok=True)
    temp_root = os.environ.get("RUNNER_TEMP") or None

    with tempfile.TemporaryDirectory(dir=temp_root) as tmp:
        work = Path(tmp)
        disk = args.disk.resolve() if args.disk else (work / "installed.raw")
        disk.parent.mkdir(parents=True, exist_ok=True)
        with disk.open("wb") as fh:
            fh.truncate(DISK_SIZE)

        try:
            install_and_capture(args.iso.resolve(), disk, out, work, code, Path(vars_file), converter, args.timeout)
            boot_disk_and_capture(disk, out, work, code, Path(vars_file), converter, args.boot_timeout)
        except Exception as exc:
            print(f"ERROR: {exc}", file=sys.stderr)
            return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
