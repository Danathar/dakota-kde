#!/usr/bin/env bash
# iso/ turns Dakota's live session into a KDE one: automatic login through
# SDDM, an installer that opens in Plasma, and a first account for the installed
# system. The tests use stand-ins for Dakota's files, D-Bus and the disk.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
export PYTHONDONTWRITEBYTECODE=1

grep -qF 'python3 /kde/build-kde.py /image /out' "$root/iso.justfile" \
  || { echo "FAIL: just iso does not build the KDE live session" >&2; exit 1; }

python3 - "$root/iso" <<'PY'
import importlib.util
import os
import sys
import tempfile
import types
from pathlib import Path
from unittest import mock

iso = Path(sys.argv[1])
programs = iso / "live/var/opt/dakota-installer"


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check(what, good):
    if not good:
        sys.exit(f"FAIL: {what}")


# -- the live session ----------------------------------------------------
class BuildFailed(Exception):
    pass


ENTRY = "Exec=/var/opt/dakota-installer/installer.py\nOnlyShowIn=GNOME;\n"
SERVICE = "ExecStart=/usr/bin/python3 /var/opt/dakota-installer/daemon.py\n"


def dakota(entry=ENTRY):
    """What build-kde.py uses of Dakota's build.py."""
    def live_session(etc, var, tree):
        for path, text in {
            etc / "gdm/custom.conf": "[daemon]\nAutomaticLogin=live\n",
            etc / "xdg/autostart/org.projectbluefin.Installer.desktop": entry,
            var / "usrlocal/share/applications/org.projectbluefin.Installer.desktop": entry,
            etc / "systemd/system/dakota-installer.service": SERVICE,
            var / "opt/dakota-installer/cleanup-paths": "/etc/sudoers.d/zz-dakota-live\n/var/home/live\n",
        }.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
    return types.SimpleNamespace(BuildFailed=BuildFailed, live_session=live_session,
                                 rewrite=lambda path, change: path.write_text(change(path.read_text())))


def session(build, sddm=True):
    base = Path(tempfile.mkdtemp())
    etc, var = base / "etc", base / "var"
    (etc / "sddm.conf.d" if sddm else etc).mkdir(parents=True)
    var.mkdir()
    load("build_kde", iso / "build-kde.py").with_kde_session(build)
    build.live_session(etc, var, None)
    return etc, var


etc, var = session(dakota())
login = (etc / "sddm.conf.d/zz-dakota-live.conf").read_text().splitlines()
check("SDDM logs the live user in to Plasma, every time",
      {"[Autologin]", "User=live", "Session=plasma.desktop", "Relogin=true"} <= set(login))
check("GDM's settings are gone", not (etc / "gdm").exists())
for entry in (etc / "xdg/autostart", var / "usrlocal/share/applications"):
    text = (entry / "org.projectbluefin.Installer.desktop").read_text()
    check(f"the installer opens in Plasma: {text}",
          text == "Exec=/var/opt/dakota-installer/kde-installer.py\nOnlyShowIn=KDE;\n")
service = (etc / "systemd/system/dakota-installer.service").read_text()
check("the KDE daemon runs", service.endswith(" /var/opt/dakota-installer/kde-daemon.py\n"))
for name in ("kde-installer.py", "kde-daemon.py"):
    check(f"{name} can be started", os.access(var / "opt/dakota-installer" / name, os.X_OK))
cleanup = (var / "opt/dakota-installer/cleanup-paths").read_text().splitlines()
check(f"the first boot removes what the live session added: {cleanup}", cleanup == [
    "/etc/sudoers.d/zz-dakota-live", "/var/home/live",
    "/etc/sddm.conf.d/zz-dakota-live.conf", "/var/lib/sddm/state.conf"])

etc, var = session(dakota(), sddm=False)
check("an image without SDDM keeps Dakota's session",
      (etc / "gdm/custom.conf").exists() and not (etc / "sddm.conf.d").exists()
      and not (var / "opt/dakota-installer/kde-daemon.py").exists())

try:
    session(dakota(entry="Exec=/somewhere/else\n"))
except BuildFailed:
    pass
else:
    sys.exit("FAIL: a changed installer in Dakota must stop the build")

# -- the account ---------------------------------------------------------
sys.path.insert(0, str(programs))
import account
from account import Account

for name, want in {"Ada Lovelace": "ada", "Élodie Dupont": "elodie", "  ": "", "3Jane": "jane", "李": ""}.items():
    check(f"suggestion for {name!r}: {account.suggest(name)!r}", account.suggest(name) == want)
good = Account("Ada Lovelace", "ada-l_1", "a password")
with mock.patch.object(account, "taken", lambda name: name == "sddm"):
    check("a good account is accepted", account.problem(good) == "")
    for wrong in (dict(full_name=" "), dict(full_name="Ada:0"), dict(full_name="Ada\nroot"), dict(username=""),
                  dict(username="Ada"), dict(username="1ada"), dict(username="ada\n"), dict(username="a" * 33),
                  dict(username="-r"), dict(username="sddm"), dict(password=""), dict(password="a\nb"),
                  dict(password="x" * 201)):
        check(f"refused: {wrong}", account.problem(good._replace(**wrong)))
check("root is taken", account.taken("root") and not account.taken("nobody-has-this-name"))

commands = []
with mock.patch.object(account, "run", lambda command, text="": commands.append((command, text)) or "$6$salt$hash\n"):
    account.create(good)
check("the password goes to openssl on standard input only",
      commands[0][1] == "a password\n" and not any("a password" in part for command, _ in commands for part in command))
useradd = commands[1][0]
check(f"the account is made: {useradd}", useradd[0] == "useradd" and useradd[-2:] == ["--", "ada-l_1"]
      and {"--create-home", "--groups=wheel", "--comment=Ada Lovelace", "--password=$6$salt$hash"} <= set(useradd))


def error_of(call, *arguments):
    try:
        call(*arguments)
    except RuntimeError as error:
        return str(error)
    return None


# Without an account nobody can log in to the installed system, so a command
# that fails must stop the install. The error goes to the journal, which must
# not get the password or its hash.
check("a command gets its input and returns its output", account.run(["cat"], "text\n") == "text\n")
failing = ["sh", "-c", "cat >&2; exit 1", "sh", "--password=$6$salt$hash"]
check("a failed command is an error that names the program and the reason",
      error_of(account.run, failing, "no space left\n") == "sh: no space left")
check("a failed command that says nothing is an error too",
      error_of(account.run, ["false", "--password=$6$salt$hash"]) == "false: failed")
for output in ("", "$1$salt$hash\n"):
    commands = []
    with mock.patch.object(account, "run", lambda command, text="": commands.append(command[0]) or output):
        check(f"no account with the password hash {output!r}",
              error_of(account.create, good) == "openssl: no password hash" and commands == ["openssl"])

# -- the daemon ----------------------------------------------------------
done = []


class Refused(Exception):
    pass


class DakotaInstaller:
    _state = "idle"

    def _authorize(self, sender):
        if sender == "stranger":
            raise PermissionError

    def Install(self, device, ident, options, sender=None):
        done.append(("install", device))

    def _progress(self, step, fraction):
        pass

    def _move(self, *arguments):
        done.append(("move", *arguments))

    def _failed(self, error, can_retry):
        done.append(("failed", can_retry))


def stub(name, **contents):
    sys.modules[name] = types.ModuleType(name)
    vars(sys.modules[name]).update(contents)
    return sys.modules[name]


service = stub("dbus.service", method=lambda *a, **k: lambda function: function)
glib = stub("dbus.mainloop.glib")
stub("dbus", service=service, mainloop=stub("dbus.mainloop", glib=glib))
stub("gi")
stub("gi.repository", GLib=None)
stub("daemon", BUS="org.gnome.Installer1", Refused=Refused, Installer=DakotaInstaller)
stub("strength", refusal=lambda password: "Too weak." if password == "weak" else "")
kde = load("kde_daemon", programs / "kde-daemon.py")


def refused(call, *arguments, error=Refused):
    try:
        call(*arguments)
    except error:
        return True
    return False


installer = kde.Installer()
check("no install without an account", refused(installer.Install, "sda", "id", {}) and not done)
check("a stranger cannot set the account", refused(installer.SetAccount, "Ada", "ada", "secret", "stranger",
                                                   error=PermissionError))
check("a weak password is refused", refused(installer.SetAccount, "Ada", "ada-l_1", "weak"))
check("a bad username is refused", refused(installer.SetAccount, "Ada", "Ada", "secret"))
check("a refused account does not count", refused(installer.Install, "sda", "id", {}) and not done)
installer.SetAccount("Ada", "ada-l_1", "secret")
installer.Install("sda", "id", {})
with mock.patch.object(account, "create", lambda wanted: done.append(("account", wanted))):
    installer._move("esp", "root")
check(f"the account is made before the session moves: {done}",
      done == [("install", "sda"), ("account", Account("Ada", "ada-l_1", "secret")), ("move", "esp", "root")])
check("the password is forgotten", installer._account is None)
installer.SetAccount("Ada", "ada-l_1", "secret")
done.clear()
with mock.patch.object(account, "create", mock.Mock(side_effect=RuntimeError("useradd: failed"))):
    check("the session does not move without an account",
          error_of(installer._move, "esp", "root") == "useradd: failed" and not done)
installer._failed(RuntimeError(), True)
check("a failed install forgets the password", installer._account is None and done[-1] == ("failed", True))
installer._state = "installing"
check("the account cannot change during an install", refused(installer.SetAccount, "Ada", "ada-l_1", "secret"))

with tempfile.TemporaryDirectory() as tmp:
    login = Path(tmp) / "login.conf"
    login.touch()
    with mock.patch.object(kde, "AUTOLOGIN", str(login)):
        kde.strip_autologin()
        kde.strip_autologin()
    check("the installed system does not log the live user in", not login.exists())
check("the daemon and the live session name the same file",
      (iso / "live" / kde.AUTOLOGIN.lstrip("/")).is_file())

# The window needs GTK and a screen; the install test opens it in a VM.
compile((programs / "kde-installer.py").read_text(), "kde-installer.py", "exec")
PY

echo ok
