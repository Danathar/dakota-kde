"""The first account of the installed system.

The live session becomes the installed system, so an account made in it is
there after the restart. The installer's page and its daemon both ask here
what an account may look like, so the page cannot pass one the daemon refuses.
"""
from __future__ import annotations

import grp
import pwd
import re
import subprocess
import unicodedata
from typing import NamedTuple

USERNAME = re.compile(r"[a-z_][a-z0-9_-]{0,31}")
# openssl reads at most 256 bytes and drops the rest.
PASSWORD_BYTES = 200


class Account(NamedTuple):
    full_name: str
    username: str
    password: str


def suggest(full_name: str) -> str:
    """A username for `full_name`: the first name in plain letters, or ''."""
    first = (full_name.split() or [""])[0]
    plain = unicodedata.normalize("NFKD", first).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9_-]", "", plain).lstrip("0123456789-")[:32]


def taken(username: str) -> bool:
    """Whether the system already has a user or a group of that name."""
    for lookup in (pwd.getpwnam, grp.getgrnam):
        try:
            lookup(username)
            return True
        except KeyError:
            pass
    return False


def problem(account: Account) -> str:
    """Why the account cannot be made, or ''. Password strength is not
    judged here: strength.py does that."""
    if not account.full_name.strip():
        return "Enter your name."
    if any(char in ":," or unicodedata.category(char) == "Cc" for char in account.full_name):
        return "Your name cannot contain a colon or a comma."
    if not USERNAME.fullmatch(account.username):
        return ("A username starts with a lowercase letter and has only lowercase letters, "
                "digits, - and _, 32 at most.")
    if taken(account.username):
        return f"The system already uses the name {account.username}. Choose another username."
    if not account.password:
        return "Enter a password."
    if len(account.password.encode()) > PASSWORD_BYTES:
        return "The password is too long."
    if any(unicodedata.category(char) == "Cc" for char in account.password):
        return "The password contains a character that cannot be typed at the login screen."
    return ""


def run(command: list[str], text: str = "") -> str:
    """Run a command. An error names the program only: the arguments of
    useradd hold the password's hash, which must not reach the journal."""
    done = subprocess.run(command, input=text, capture_output=True, text=True)
    if done.returncode != 0:
        raise RuntimeError(f"{command[0]}: {done.stderr.strip() or 'failed'}")
    return done.stdout


def create(account: Account) -> None:
    """Make the account, as an administrator."""
    hashed = run(["openssl", "passwd", "-6", "-stdin"], account.password + "\n").strip()
    if not hashed.startswith("$6$"):
        raise RuntimeError("openssl: no password hash")
    run(["useradd", "--create-home", "--groups=wheel", f"--comment={account.full_name.strip()}",
         f"--password={hashed}", "--", account.username])
