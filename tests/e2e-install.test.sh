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

printf 'e2e-boot: failed units\n' >> "$serial"
if [ "${FAKE_MODE:-ok}" = boot-failed-units ]; then
  printf 'foo.service loaded failed failed Foo\nbar.service loaded failed failed Bar\n' >> "$serial"
fi
printf 'e2e-boot: end\ne2e-boot: PASS\n' >> "$serial"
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
for shot in step-01-live-welcome.png step-02-account-setup.png step-03-install-finished.png step-04-disk-boot.png; do
  [ -s "$tmp/out-ok/$shot" ] || { echo "FAIL: missing $shot"; exit 1; }
done
[ -f "$tmp/out-ok/install-serial.log" ] || { echo "FAIL: missing install-serial.log"; exit 1; }
[ -f "$tmp/out-ok/disk-serial.log" ] || { echo "FAIL: missing disk-serial.log"; exit 1; }

run_e2e noisy "$tmp/out-noisy"
for shot in step-01-live-welcome.png step-02-account-setup.png step-03-install-finished.png step-04-disk-boot.png; do
  [ -s "$tmp/out-noisy/$shot" ] || { echo "FAIL: noisy: missing $shot"; exit 1; }
done

# failed units on the installed disk are reported as warnings, not as a failure
run_e2e boot-failed-units "$tmp/out-failed-units" 2> "$tmp/failed-units.err" \
  || { cat "$tmp/failed-units.err"; echo "FAIL: boot-failed-units: run must succeed"; exit 1; }
printf '::warning::installed disk: %s failed during boot\n' foo.service bar.service > "$tmp/warnings.want"
grep '^::warning::' "$tmp/failed-units.err" > "$tmp/warnings.got" || true
diff -u "$tmp/warnings.want" "$tmp/warnings.got" \
  || { echo "FAIL: boot-failed-units: wrong warnings"; exit 1; }

for bad in install-dead install-emergency boot-emergency missing-stage; do
  if run_e2e "$bad" "$tmp/out-$bad" 2>/dev/null; then
    echo "FAIL: mode $bad must fail"; exit 1
  fi
done

# boot-test.py: the verdict comes from the serial port, or from QEMU stopping or
# the time running out before there is one.
cat > "$tmp/qemu-boot" <<'Q'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$@" > "$QEMU_ARGV"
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
case "$BOOT_MODE" in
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
    python3 "$root/scripts/boot-test.py" "$tmp/disk.raw" "$tmp/boot-$1" --timeout "${2:-20}" \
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

# The part of boot-test.py that runs in the guest, with the system it looks at
# replaced: every check that goes wrong must turn the verdict into FAIL.
python3 - "$root/scripts/boot-test.py" <<'PY'
import builtins
import contextlib
import importlib.util
import io
import os
import subprocess
import sys
import time
from unittest import mock

spec = importlib.util.spec_from_file_location("boot_test", sys.argv[1])
boot_test = importlib.util.module_from_spec(spec)
spec.loader.exec_module(boot_test)

PLASMA, GNOME = "/usr/bin/plasmashell", "/usr/bin/gnome-shell"
real_exists = os.path.exists


def guest(files=(), broken=(), dm="sddm.service", seat="seat0", dies_after=None):
    """Run the guest's check and return what it prints."""
    clock = [0.0]

    def run(cmd, **_):
        name, out = cmd[0], ""
        failed = name in broken or cmd[-1] in broken
        if name == "pgrep" and dies_after is not None and clock[0] >= dies_after:
            failed = True
        if name == "loginctl":
            out = f"1 1000 user {seat} tty1\n"
        elif cmd[:2] == ("systemctl", "show"):
            out = dm + "\n"
        return subprocess.CompletedProcess(cmd, int(failed), out, "")

    def sleep(seconds):
        clock[0] += seconds

    printed = io.StringIO()
    with mock.patch.object(subprocess, "run", run), \
            mock.patch.object(time, "sleep", sleep), \
            mock.patch.object(time, "monotonic", lambda: clock[0]), \
            mock.patch.object(os, "makedirs"), \
            mock.patch.object(os.path, "exists", lambda p: p in files if p in (PLASMA, GNOME) else real_exists(p)), \
            mock.patch.object(builtins, "open", mock.mock_open()), \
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
# The session starts once the greeter was seen, and is looked at again 30 s later.
expect("FAIL", "Plasma session keeps running", files={PLASMA}, dies_after=20)
for part in ("plasmashell", "kwin_wayland"):
    lines = guest(files={PLASMA}, broken={part})
    if "boot-test: FAILED Plasma session starts" not in lines or lines[-1] != "boot-test: FAIL":
        sys.exit(f"FAIL: guest check passes without {part}:\n" + "\n".join(lines))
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
