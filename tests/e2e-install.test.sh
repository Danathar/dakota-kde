#!/usr/bin/env bash
# Tests scripts/e2e-install.py and scripts/boot-test.py, which shares its QEMU
# code, with a fake QEMU (no VM needed). boot-test.py decides whether an image
# can merge and be published, so each way a boot can go wrong must fail it.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

: > "$tmp/test.iso"
: > "$tmp/code.fd"
: > "$tmp/vars.fd"

cat > "$tmp/qemu-fake" <<'Q'
#!/usr/bin/env bash
set -euo pipefail
serial=""
is_install=0
has_snapshot=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    -serial)
      serial="${2#file:}"
      shift 2
      ;;
    -device)
      case "$2" in
        *bootindex=2*) is_install=1 ;;
      esac
      shift 2
      ;;
    -drive)
      case "$2" in
        *snapshot=on*) has_snapshot=1 ;;
      esac
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

write_ppm() {
  printf 'P6\n1 1\n255\n\377\0\0' > "$1"
}

if [ "$is_install" -eq 1 ]; then
  case "${FAKE_MODE:-ok}" in
    install-dead)
      exit 1
      ;;
    install-emergency)
      printf 'e2e-install: emergency mode\n' >> "$serial"
      while read -r cmd arg; do
        [ "$cmd" = "quit" ] && exit 0
      done
      exit 0
      ;;
    missing-stage)
      printf 'e2e-install: STAGE live-welcome\n' >> "$serial"
      read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
      printf 'e2e-install: PASS\ne2e-install: end\n' >> "$serial"
      exit 0
      ;;
    noisy)
      # console noise glued to the first marker, and a marker written in two parts
      printf '[  OK  ] Started foo.e2e-install: STAGE live-welcome\n' >> "$serial"
      read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
      printf 'e2e-install: STAGE account-' >> "$serial"
      sleep 1
      printf 'setup\n' >> "$serial"
      read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
      printf 'e2e-install: STAGE install-finished\n' >> "$serial"
      read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
      printf 'e2e-install: PASS\ne2e-install: end\n' >> "$serial"
      exit 0
      ;;
  esac
  for stage in live-welcome account-setup install-finished; do
    printf 'e2e-install: STAGE %s\n' "$stage" >> "$serial"
    if read -r cmd arg && [ "$cmd" = "screendump" ]; then
      write_ppm "$arg"
    fi
  done
  printf 'e2e-install: PASS\ne2e-install: end\n' >> "$serial"
  exit 0
fi

if [ "$has_snapshot" -ne 1 ]; then
  echo "expected snapshot=on for disk boot" >&2
  exit 2
fi

case "${FAKE_MODE:-ok}" in
  boot-emergency)
    printf 'e2e-boot: emergency mode\n' >> "$serial"
    while read -r cmd arg; do
      [ "$cmd" = "quit" ] && exit 0
    done
    exit 0
    ;;
esac

shot() {
  printf 'e2e-boot: STAGE %s\n' "$1" >> "$serial"
  read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
}
shot login-screen
[ "${FAKE_MODE:-ok}" = no-desktop-shot ] || shot logged-in
printf 'e2e-boot: failed units\n' >> "$serial"
if [ "${FAKE_MODE:-ok}" = boot-failed-units ]; then
  printf 'foo.service loaded failed failed Foo\nbar.service loaded failed failed Bar\n' >> "$serial"
fi
printf 'e2e-boot: end\n' >> "$serial"
if [ "${FAKE_MODE:-ok}" = no-login ]; then
  printf 'e2e-boot: FAIL the login screen refuses the password\n' >> "$serial"
else
  printf 'e2e-boot: PASS\n' >> "$serial"
fi
while read -r cmd arg; do
  case "$cmd" in
    screendump) write_ppm "$arg" ;;
    quit) exit 0 ;;
  esac
done
Q
chmod +x "$tmp/qemu-fake"

run_e2e() {
  local mode="$1" out="$2"
  FAKE_MODE="$mode" \
    QEMU="$tmp/qemu-fake" \
    OVMF_CODE="$tmp/code.fd" \
    OVMF_VARS="$tmp/vars.fd" \
    python3 "$root/scripts/e2e-install.py" "$tmp/test.iso" "$out" --timeout 10 --boot-timeout 10
}

run_e2e ok "$tmp/out-ok"
for shot in step-01-live-welcome.png step-02-account-setup.png step-03-install-finished.png step-04-disk-boot.png step-05-logged-in.png; do
  [ -s "$tmp/out-ok/$shot" ] || { echo "FAIL: missing $shot"; exit 1; }
done
[ -f "$tmp/out-ok/install-serial.log" ] || { echo "FAIL: missing install-serial.log"; exit 1; }
[ -f "$tmp/out-ok/disk-serial.log" ] || { echo "FAIL: missing disk-serial.log"; exit 1; }

run_e2e noisy "$tmp/out-noisy"
for shot in step-01-live-welcome.png step-02-account-setup.png step-03-install-finished.png step-04-disk-boot.png step-05-logged-in.png; do
  [ -s "$tmp/out-noisy/$shot" ] || { echo "FAIL: noisy: missing $shot"; exit 1; }
done

# failed units on the installed disk are reported as warnings, not as a failure
run_e2e boot-failed-units "$tmp/out-failed-units" 2> "$tmp/failed-units.err" \
  || { cat "$tmp/failed-units.err"; echo "FAIL: boot-failed-units: run must succeed"; exit 1; }
printf '::warning::installed disk: %s failed during boot\n' foo.service bar.service > "$tmp/warnings.want"
grep '^::warning::' "$tmp/failed-units.err" > "$tmp/warnings.got" || true
diff -u "$tmp/warnings.want" "$tmp/warnings.got" \
  || { echo "FAIL: boot-failed-units: wrong warnings"; exit 1; }

for bad in install-dead install-emergency boot-emergency missing-stage no-login no-desktop-shot; do
  if run_e2e "$bad" "$tmp/out-$bad" 2>/dev/null; then
    echo "FAIL: mode $bad must fail"; exit 1
  fi
done

run_e2e no-login "$tmp/out-reason" 2> "$tmp/reason.err" || true
grep -qxF "ERROR: disk boot failed: the login screen refuses the password" "$tmp/reason.err" \
  || { cat "$tmp/reason.err"; echo "FAIL: no-login: the reason is not reported"; exit 1; }

# The part of e2e-install.py that runs on the installed disk, with the system it
# looks at replaced: each thing that keeps a person from logging in must fail.
python3 - "$root/scripts/e2e-install.py" <<'PY'
import builtins
import contextlib
import grp
import importlib.util
import io
import os
import pwd
import subprocess
import sys
import time
from types import SimpleNamespace
from unittest import mock

spec = importlib.util.spec_from_file_location("e2e_install", sys.argv[1])
e2e = importlib.util.module_from_spec(spec)
sys.modules["e2e_install"] = e2e
spec.loader.exec_module(e2e)
compile(e2e.GUEST_SCRIPT, "the live session's script", "exec")

# Only the PAM call itself is replaced; the login screen's test runs in a VM.
start = e2e.BOOT_GUEST_SCRIPT.index("def password_accepted(")
end = e2e.BOOT_GUEST_SCRIPT.index("def check():")
script = e2e.BOOT_GUEST_SCRIPT[:start] + e2e.BOOT_GUEST_SCRIPT[end:]
compile(e2e.BOOT_GUEST_SCRIPT, "the installed disk's script", "exec")


def verdict(users=(e2e.TEST_USER,), admins=(e2e.TEST_USER,), accepts=(e2e.TEST_PASSWORD,),
            seat="sddm", dm="sddm.service", left=(), desktop=True):
    clock = [0.0]

    def run(cmd, **_):
        out, code = "", 0
        if cmd[0] == "loginctl":
            out = f"1 990 {seat} seat0 tty1\n"
        elif cmd[:2] == ("systemctl", "show"):
            out = dm + "\n"
        elif cmd[0] == "pgrep":
            code = 0 if desktop else 1
        return subprocess.CompletedProcess(cmd, code, out, "")

    def sleep(seconds):
        clock[0] += seconds

    printed = io.StringIO()
    with mock.patch.object(subprocess, "run", run), \
            mock.patch.object(time, "sleep", sleep), \
            mock.patch.object(time, "monotonic", lambda: clock[0]), \
            mock.patch.object(os.path, "lexists", lambda path: path in left), \
            mock.patch.object(pwd, "getpwall", lambda: [SimpleNamespace(pw_name=user) for user in users]), \
            mock.patch.object(grp, "getgrnam", lambda name: SimpleNamespace(gr_mem=list(admins))), \
            mock.patch.object(builtins, "open", mock.mock_open()), \
            contextlib.redirect_stdout(printed):
        exec(script, {"__name__": "__main__", "password_accepted": lambda password: password in accepts})
    return printed.getvalue().splitlines()[-1]


if verdict() != "e2e-boot: PASS":
    sys.exit(f"FAIL: a disk with a working login must pass: {verdict()}")
for name, system in {
    "no account": {"users": ()},
    "live user left": {"users": ("live", e2e.TEST_USER)},
    "live file left": {"left": ("/etc/sudoers.d/zz-dakota-live",)},
    "not an administrator": {"admins": ()},
    "password refused": {"accepts": ()},
    "any password accepted": {"accepts": (e2e.TEST_PASSWORD, "not " + e2e.TEST_PASSWORD)},
    "somebody already logged in": {"seat": "live"},
    "another login screen": {"dm": "gdm.service"},
    "no desktop": {"desktop": False},
}.items():
    if not verdict(**system).startswith("e2e-boot: FAIL "):
        sys.exit(f"FAIL: a disk with this problem passes: {name}")
PY

# boot-test.py: the verdict comes from the serial port, or from QEMU stopping or
# the time running out before there is one.
cat > "$tmp/qemu-boot" <<'Q'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$@" > "$QEMU_ARGV"
# Only the boot that installs an update may write to the disk.
updating=true
case "$*" in *snapshot=on*) updating=false ;; esac
if "$updating"; then cp "$QEMU_ARGV" "$QEMU_ARGV.update"; fi
# The boots that test ZFS have a second disk.
zfs=false
case "$*" in *serial=zfs-scratch*) zfs=true ;; esac
while [ "$1" != -serial ]; do shift; done
serial="${2#file:}"
say() { printf 'boot-test: %s\n' "$@" >> "$serial"; }
wait_for_quit() {
  while read -r cmd arg; do
    case "$cmd" in
      screendump) printf 'P6\n1 1\n255\n\377\0\0' > "$arg" ;;
      quit) exit 0 ;;
    esac
  done
}
case "$BOOT_MODE:$updating" in
  update-fails:true) say FAIL; wait_for_quit ;;
  update-hangs:true) say PASS; wait_for_quit ;;
  update-crashes:true) say PASS; exit 1 ;;
  update-*:true) say 'ok bootc upgrade finishes' PASS; exit 0 ;;
  zfs-broken:true) say 'FAILED ZFS module loads' FAIL; wait_for_quit ;;
  zfs-hangs:true) say PASS; wait_for_quit ;;
  zfs-*:true) say 'ok ZFS pool is created' PASS; exit 0 ;;
esac
case "$BOOT_MODE" in
  update-lost) say 'FAILED the running image is the update' FAIL ;;
  update-*) say 'ok the running image is the update' PASS ;;
  zfs-lost) if "$zfs"; then say 'FAILED ZFS pool is imported after a restart' FAIL; else say PASS; fi ;;
  zfs-no-desktop) say 'FAILED network is up' FAIL ;;
  zfs-*) say PASS ;;
  pass) say 'ok network is up' 'SHOT greeter' PASS ;;
  fail) say 'FAILED network is up' 'SHOT greeter' FAIL ;;
  # The first verdict counts, whatever the console prints after it.
  fail-then-pass) say FAIL PASS ;;
  exits) say 'ok network is up'; exit 0 ;;
  silent) ;;
  # More words after PASS, another program's PASS, and an unfinished line are
  # no verdict.
  almost) say 'PASS is not certain'; printf 'other-app: PASS\nboot-test: PASS' >> "$serial" ;;
esac
wait_for_quit
Q
chmod +x "$tmp/qemu-boot"
: > "$tmp/disk.raw"

boot_test() {
  BOOT_MODE="$1" QEMU_ARGV="$tmp/argv" QEMU="$tmp/qemu-boot" \
    OVMF_CODE="$tmp/code.fd" OVMF_VARS="$tmp/vars.fd" \
    python3 "$root/scripts/boot-test.py" "$tmp/disk.raw" "$tmp/boot-$1" --timeout "${2:-20}" "${@:3}" \
    > "$tmp/boot.log" 2>&1
}

boot_test pass || { cat "$tmp/boot.log"; echo "FAIL: boot-test: a good boot must pass"; exit 1; }
[ -s "$tmp/boot-pass/greeter.png" ] || { echo "FAIL: boot-test: missing greeter.png"; exit 1; }
# The disk under test must not change, and the network check needs a network.
grep -q "snapshot=on,file=$tmp/disk.raw$" "$tmp/argv" || { echo "FAIL: boot-test: the disk is writable"; exit 1; }
grep -qx 'user,model=virtio-net-pci' "$tmp/argv" || { echo "FAIL: boot-test: the VM has no network"; exit 1; }

boot_must_fail() { # mode, reason, timeout
  if boot_test "$1" "${3:-20}"; then echo "FAIL: boot-test: mode $1 must fail"; exit 1; fi
  grep -qxF "ERROR: boot test: $2" "$tmp/boot.log" \
    || { cat "$tmp/boot.log"; echo "FAIL: boot-test: mode $1 must report: $2"; exit 1; }
}
boot_must_fail fail FAIL
boot_must_fail fail-then-pass FAIL
boot_must_fail exits "QEMU exited with status 0"
boot_must_fail silent "no result within 1 seconds" 1
boot_must_fail almost "no result within 1 seconds" 1

# --update-to: a boot that updates the disk and restarts, then the usual boot.
digest="sha256:$(printf '%064d' 1)"
boot_test update-ok 20 --update-to "$digest" \
  || { cat "$tmp/boot.log"; echo "FAIL: boot-test: a good update must pass"; exit 1; }
[ -s "$tmp/boot-update-ok/update/serial.log" ] || { echo "FAIL: boot-test: no log of the update"; exit 1; }
grep -q "snapshot=on,file=$tmp/disk.raw$" "$tmp/argv" \
  || { echo "FAIL: boot-test: the boot after the update can write to the disk"; exit 1; }
unit_of() { # the check's unit, from a QEMU command line
  sed -n 's/.*systemd\.extra-unit\.boot-test\.service=//p' "$1" | base64 -d
}
for argv in "$tmp/argv.update" "$tmp/argv"; do
  unit_of "$argv" | grep -x "Environment=BOOT_TEST_UPDATE_TO=$digest" > /dev/null \
    || { echo "FAIL: boot-test: the guest is not told which image to expect"; exit 1; }
done
unit_of "$tmp/argv.update" | grep -x 'Environment=BOOT_TEST_STEP=update' > /dev/null \
  || { echo "FAIL: boot-test: the first boot does not update"; exit 1; }
if unit_of "$tmp/argv" | grep BOOT_TEST_STEP > /dev/null; then
  echo "FAIL: boot-test: the second boot updates again"; exit 1
fi

update_must_fail() { # mode, error, timeout
  if boot_test "$1" "${3:-20}" --update-to "$digest"; then echo "FAIL: boot-test: mode $1 must fail"; exit 1; fi
  grep -qxF "ERROR: $2" "$tmp/boot.log" \
    || { cat "$tmp/boot.log"; echo "FAIL: boot-test: mode $1 must report: $2"; exit 1; }
}
update_must_fail update-fails "update: FAIL"
update_must_fail update-hangs "update: no restart within 2 seconds" 2
update_must_fail update-crashes "update: QEMU exited with status 1"
update_must_fail update-lost "boot test: FAIL"

# --zfs: the usual boot, one that makes a pool on a second disk and restarts,
# and one that finds the pool again.
boot_test zfs-ok 20 --zfs || { cat "$tmp/boot.log"; echo "FAIL: boot-test: working ZFS must pass"; exit 1; }
for log in serial.log zfs-create/serial.log zfs-check/serial.log; do
  [ -s "$tmp/boot-zfs-ok/$log" ] || { echo "FAIL: boot-test: no $log with --zfs"; exit 1; }
done
for boot in "$tmp/argv.update zfs-create" "$tmp/argv zfs-check"; do
  read -r argv step <<< "$boot"
  unit_of "$argv" | grep -x "Environment=BOOT_TEST_STEP=$step" > /dev/null \
    || { echo "FAIL: boot-test: the guest is not told to run $step"; exit 1; }
done
scratch_of() { grep '^if=none,id=scratch,' "$1"; }
[ "$(scratch_of "$tmp/argv.update")" = "$(scratch_of "$tmp/argv")" ] \
  || { echo "FAIL: boot-test: the pool's disk is not the same after the restart"; exit 1; }
boot_test pass
if scratch_of "$tmp/argv" > /dev/null; then echo "FAIL: boot-test: tests ZFS without --zfs"; exit 1; fi

zfs_must_fail() { # mode, error, timeout
  if boot_test "$1" "${3:-20}" --zfs; then echo "FAIL: boot-test: mode $1 must fail"; exit 1; fi
  grep -qxF "ERROR: $2" "$tmp/boot.log" \
    || { cat "$tmp/boot.log"; echo "FAIL: boot-test: mode $1 must report: $2"; exit 1; }
}
zfs_must_fail zfs-no-desktop "boot test: FAIL"
zfs_must_fail zfs-broken "zfs-create: FAIL"
zfs_must_fail zfs-hangs "zfs-create: no restart within 2 seconds" 2
zfs_must_fail zfs-lost "zfs-check: FAIL"
grep -qE '^ +run: scripts/boot-test\.py --zfs ' "$root/.github/workflows/build.yml" \
  || { echo "FAIL: the Image gate does not test ZFS"; exit 1; }

# The part of boot-test.py that runs in the guest, with the system it looks at
# replaced: every check that goes wrong must turn the verdict into FAIL.
python3 - "$root/scripts/boot-test.py" <<'PY'
import builtins
import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import time
from unittest import mock

spec = importlib.util.spec_from_file_location("boot_test", sys.argv[1])
boot_test = importlib.util.module_from_spec(spec)
spec.loader.exec_module(boot_test)

PLASMA, GNOME = "/usr/bin/plasmashell", "/usr/bin/gnome-shell"
OLD, NEW = "sha256:old", "sha256:new"
real_exists = os.path.exists
ran = []


SETUP = {
    "package": "io.github.danathar.dakotakde.desktop",
    "plasma-org.kde.plasma.desktop-appletsrc":
        "launchers=preferred://browser,applications:io.github.kolunmi.Bazaar.desktop,"
        "applications:org.kde.konsole.desktop,preferred://filemanager\n",
    "kactivitymanagerd-statsrc": "ordering=preferred://browser,org.kde.konsole.desktop\n",
    "ujust": " - dakota-cli\n",
    "grep": "",
    "find": "",
    "org.kde.plasma.browser_integration.json": '"path": "/usr/libexec/plasma-browser-integration-host-no-args",\n',
}


def versions(shell, window_manager):
    """What Plasma and KWin print when they are asked for their version."""
    ask = "su -c QT_QPA_PLATFORM=offscreen /usr/bin/%s --version boottest"
    return {ask % "plasmashell": shell + "\n", ask % "kwin_wayland": window_manager + "\n"}


VERSIONS = versions("plasmashell 6.8.4", "kwin 6.8.4")


def guest(files=(), broken=(), dm="sddm.service", seat="seat0", dies_after=None,
          restarts=False, image=OLD, env=None, outputs=None, data=b"", setup=None):
    """Run the guest's check and return what it prints."""
    clock = [0.0]
    ran.clear()

    def run(cmd, **_):
        name, out = cmd[0], {**VERSIONS, **(outputs or {})}.get(" ".join(cmd), "")
        ran.append(" ".join(cmd))
        failed = name in broken or cmd[-1] in broken or " ".join(cmd) in broken
        if name == "pgrep":
            out = "100\n"
            if dies_after and cmd[-1] == dies_after[0] and clock[0] >= dies_after[1]:
                failed, out = True, ""
            if restarts and "polkit" in cmd[-1]:
                out = f"{int(clock[0])}\n"
            if failed:
                out = ""
        if name == "loginctl":
            out = f"1 1000 user {seat} tty1\n"
        elif cmd[:2] == ("systemctl", "show"):
            out = dm + "\n"
        elif cmd[:2] == ("bootc", "status"):
            out = json.dumps({"status": {"booted": {"image": {"imageDigest": image}}}})
        elif name in ("cat", "ujust", "grep", "find"):
            out = {**SETUP, **(setup or {})}[os.path.basename(cmd[-1]) if name == "cat" else name]
        elif name == "lsblk":
            out = "/dev/vda\n/dev/vda1 c12a7328-f81f-11d2-ba4b-00a0c93ec93b\n"
        return subprocess.CompletedProcess(cmd, int(failed), out, "")

    def sleep(seconds):
        clock[0] += seconds

    printed = io.StringIO()
    with mock.patch.dict(os.environ, env or {}), \
            mock.patch.object(subprocess, "run", run), \
            mock.patch.object(time, "sleep", sleep), \
            mock.patch.object(time, "monotonic", lambda: clock[0]), \
            mock.patch.object(os, "makedirs"), \
            mock.patch.object(os.path, "exists", lambda p: p in files if p in (PLASMA, GNOME) else real_exists(p)), \
            mock.patch.object(builtins, "open", mock.mock_open(read_data=data)), \
            contextlib.redirect_stdout(printed):
        exec(boot_test.GUEST, {"__name__": "__main__"})
    return printed.getvalue().splitlines()


def expect(verdict, failed=None, **system):
    lines = guest(**system)
    wrong = [line for line in lines if line.startswith("boot-test: FAILED ")]
    want = [f"boot-test: FAILED {failed}"] if failed else []
    if lines[-1] != f"boot-test: {verdict}" or wrong != want:
        sys.exit(f"FAIL: guest check with {system}: want {verdict}, {want}; got:\n" + "\n".join(lines))


expect("PASS")
expect("FAIL", "display manager is active", broken={"display-manager.service"})
expect("FAIL", "greeter is on the screen", seat="-")
expect("FAIL", "network is up", broken={"nm-online"})
expect("PASS", files={PLASMA})
expect("FAIL", "login screen is SDDM", files={PLASMA}, dm="gdm.service")
expect("FAIL", "GNOME Shell is not in the image", files={PLASMA, GNOME})
expect("FAIL", "file manager runs", files={PLASMA}, broken={"su"})
# 6.6.80 is a development version, 6.8.90 a beta.
for version in ("6.6.80", "6.8.90"):
    expect("FAIL", "Plasma is a released version", files={PLASMA},
           outputs=versions("plasmashell " + version, "kwin " + version))
for window_manager in ("kwin 6.8.3", ""):
    expect("FAIL", "Plasma and KWin are from one release", files={PLASMA},
           outputs=versions("plasmashell 6.8.4", window_manager))
expect("FAIL", "administrator password prompt is running", files={PLASMA},
       broken={"polkit-kde-authentication-agent-1"})
# The session starts once the greeter was seen, and is looked at again 30 s later.
expect("FAIL", "Plasma session keeps running", files={PLASMA}, dies_after=("kwin_wayland", 20))
# The prompt is found at first, then quits, or quits and is started again.
expect("FAIL", "administrator password prompt keeps running", files={PLASMA},
       dies_after=("polkit-kde-authentication-agent-1", 20))
expect("FAIL", "administrator password prompt keeps running", files={PLASMA}, restarts=True)
# The update test boots published images, which may have neither of the two.
expect("PASS", files={PLASMA}, image=NEW, env={"BOOT_TEST_UPDATE_TO": NEW},
       broken={"su", "polkit-kde-authentication-agent-1"})
for part in ("plasmashell", "kwin_wayland"):
    lines = guest(files={PLASMA}, broken={part})
    if "boot-test: FAILED Plasma session starts" not in lines or lines[-1] != "boot-test: FAIL":
        sys.exit(f"FAIL: guest check passes without {part}:\n" + "\n".join(lines))

# The KDE setup of a new user, the extra programs and the commands.
for failed, wrong in {
    "the desktop theme is this image's": {"package": "org.kde.breeze.desktop"},
    "the panel has this image's programs": {
        "plasma-org.kde.plasma.desktop-appletsrc": "launchers=applications:org.kde.discover.desktop\n"},
    "the start menu has this image's favourites": {"kactivitymanagerd-statsrc": "ordering=preferred://browser\n"},
    "ujust lists this image's commands": {"ujust": " - update\n"},
    "ujust lists no command for Bluefin only": {"ujust": " - dakota-cli\n - bluefin-cli\n"},
    "no file presents Aurora as this image": {"grep": "/usr/share/x\n"},
    "the module that opens the browser sandbox is not in the image": {
        "find": "/usr/lib/qt6/plugins/kf6/kded/browserintegrationflatpakintegrator.so\n"},
    "browsers start the integration host without arguments": {
        "org.kde.plasma.browser_integration.json": '"path": "/usr/bin/plasma-browser-integration-host",\n'},
}.items():
    expect("FAIL", failed, files={PLASMA}, setup=wrong)
expect("FAIL", "browsers start the integration host without arguments", files={PLASMA},
       broken={"test -x /usr/libexec/plasma-browser-integration-host-no-args"})
for name in ("kate", "ksystemlog", "fish", "plasma-browser-integration-host"):
    expect("FAIL", f"{name} is in the image", files={PLASMA}, broken={"command -v " + name})

# An update: it must finish, restart the guest, and be what runs afterwards.
updating = {"BOOT_TEST_UPDATE_TO": NEW, "BOOT_TEST_STEP": "update"}
expect("PASS", env=updating)
if "bootc upgrade" not in ran or ran[-1] != "systemctl reboot":
    sys.exit("FAIL: the guest does not update and restart: " + "; ".join(ran))
lines = guest(env=updating)
for when in ("before", "after"):
    if not any(line.startswith(f"boot-test: boot partition {when} the update: ") and line.endswith(" MiB free") for line in lines):
        sys.exit(f"FAIL: no free space of the boot partition {when} the update:\n" + "\n".join(lines))
for failed, system in {
    "the installed image is not the update yet": {"image": NEW},
    "network is up": {"broken": {"nm-online"}},
    "bootc upgrade finishes": {"broken": {"upgrade"}},
}.items():
    expect("FAIL", failed, env=updating, **system)
    if "systemctl reboot" in ran:
        sys.exit(f"FAIL: the guest restarts after a failed check: {failed}")
expect("PASS", env={"BOOT_TEST_UPDATE_TO": NEW}, image=NEW)
lines = guest(env={"BOOT_TEST_UPDATE_TO": NEW}, image=NEW)
if not any(line.startswith("boot-test: boot partition after the restart: ") and line.endswith(" MiB free") for line in lines):
    sys.exit("FAIL: no free space of the boot partition after the restart:\n" + "\n".join(lines))
expect("FAIL", "the running image is the update", env={"BOOT_TEST_UPDATE_TO": NEW}, image=OLD)
if "bootc upgrade" in ran:
    sys.exit("FAIL: the boot after the update updates again")

# ZFS: a pool is made and the guest restarts, then the pool must be back as it was.
zfs = {
    "env": {"BOOT_TEST_STEP": "zfs-create"},
    "outputs": {"zfs version": "zfs-2.4.5-1\nzfs-kmod-2.4.5-1\n"},
}
expect("PASS", **zfs)
if not any(c.startswith("zpool create ") for c in ran) or ran[-1] != "systemctl reboot":
    sys.exit("FAIL: the guest does not make a pool and restart: " + "; ".join(ran))
for failed, system in {
    "ZFS module loads": {"broken": {"modprobe"}},
    "ZFS commands and module are the same version": {"outputs": {"zfs version": "zfs-2.4.5-1\nzfs-kmod-2.4.4-1\n"}},
    "ZFS pool is created": {"broken": {"/dev/disk/by-id/virtio-zfs-scratch"}},
    "ZFS file system is created": {"broken": {"boottest/data"}},
    "ZFS pool is written": {"broken": {"zpool sync boottest"}},
}.items():
    expect("FAIL", failed, **{**zfs, **system})
    if "systemctl reboot" in ran:
        sys.exit(f"FAIL: the guest restarts after a failed check: {failed}")

HEALTH = "zpool list -H -o health boottest"
STATUS = "zpool status -x boottest"
FEATURE = "zpool get -H -o value feature@zstd_compress boottest"
good = {HEALTH: "ONLINE\n", STATUS: "pool 'boottest' is healthy\n", FEATURE: "disabled\n"}
zfs = {"env": {"BOOT_TEST_STEP": "zfs-check"}, "outputs": good, "data": bytes(range(256)) * 32768}
expect("PASS", **zfs)
for failed, system in {
    "ZFS pool is imported after a restart": {"outputs": {**good, HEALTH: ""}},
    "ZFS pool passes a scrub": {"outputs": {**good, STATUS: "state: DEGRADED\n"}},
    "ZFS pool was not upgraded": {"outputs": {**good, FEATURE: "enabled\n"}},
}.items():
    expect("FAIL", failed, **{**zfs, **system})
lines = guest(**{**zfs, "data": b"other"})
if sum("is mounted with its data" in line for line in lines if "FAILED" in line) != 2 or lines[-1] != "boot-test: FAIL":
    sys.exit("FAIL: the guest accepts changed data:\n" + "\n".join(lines))

with mock.patch.object(boot_test, "GUEST", boot_test.GUEST.replace("    results = []\n", "    raise OSError\n")):
    if guest()[-1] != "boot-test: FAIL":
        sys.exit("FAIL: a guest check that crashes must fail")
PY

# The "Image gate" job of build.yml, the check that a merge needs: it passes for
# a good boot, or for a change that is known not to touch the image.
gate="$(sed -n '/^  gate:$/,/^  [a-z_]*:$/{/^        run: |$/,/^$/p}' "$root/.github/workflows/build.yml" | tail -n +2)"
[ -n "$gate" ] || { echo "FAIL: build.yml has no Image gate script"; exit 1; }
image_gate() { READY=true IMAGE="$1" RESULT="$2" bash -e -c "$gate" > /dev/null; }
image_gate true success || { echo "FAIL: the Image gate refuses a good boot"; exit 1; }
image_gate false skipped || { echo "FAIL: the Image gate refuses a change outside the image"; exit 1; }
for result in failure cancelled skipped ''; do
  for image in true ''; do
    if image_gate "$image" "$result"; then
      echo "FAIL: the Image gate passes with image='$image', build and boot='$result'"; exit 1
    fi
  done
done

echo ok
