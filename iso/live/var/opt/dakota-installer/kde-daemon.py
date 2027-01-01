#!/usr/bin/python3
"""Dakota's install daemon (daemon.py) for an image without GNOME.

Dakota makes the first account in GNOME Initial Setup, which GDM starts while
the install runs. KDE Plasma with SDDM has neither, so here the installer asks
for the account first (SetAccount) and the daemon makes it during the install.
Everything about the disk stays Dakota's.
"""
import os

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

import account
import daemon
import strength

AUTOLOGIN = '/etc/sddm.conf.d/zz-dakota-live.conf'


def strip_autologin():
    """Stop SDDM from logging the live user in on the installed system.

    SDDM has read the file already, so the live session still comes back if
    it ends before the restart.
    """
    try:
        os.unlink(AUTOLOGIN)
    except FileNotFoundError:
        pass


class Installer(daemon.Installer):
    _account = None  # in memory only, and only until it is made

    @dbus.service.method(daemon.BUS, in_signature='sss', out_signature='',
                         sender_keyword='sender')
    def SetAccount(self, full_name, username, password, sender=None):
        """The account of the installed system: full name, username, password."""
        self._authorize(sender)
        if self._state != 'idle':
            raise daemon.Refused('An installation is already running.')
        wanted = account.Account(str(full_name), str(username), str(password))
        problem = account.problem(wanted) or strength.refusal(wanted.password)
        if problem:
            raise daemon.Refused(problem)
        self._account = wanted

    @dbus.service.method(daemon.BUS, in_signature='ssa{sv}', out_signature='',
                         sender_keyword='sender')
    def Install(self, device, ident, options, sender=None):
        """As in daemon.py, once there is an account to make."""
        self._authorize(sender)
        if self._account is None:
            # Nobody could log in to the installed system.
            raise daemon.Refused('No account was given for the new system.')
        super().Install(device, ident, options, sender=sender)

    @dbus.service.method(daemon.BUS, in_signature='', out_signature='',
                         sender_keyword='sender')
    def HandOver(self, sender=None):
        """There is no account setup to hand the screen to."""
        self._authorize(sender)
        raise daemon.Refused('The installer makes the account itself.')

    def _move(self, *arguments):
        # Before the session moves to the disk, so that a failure shows at
        # once and not after everything was copied.
        self._progress('Creating your account', 0.14)
        account.create(self._account)
        self._account = None
        super()._move(*arguments)

    def _failed(self, error, can_retry):
        self._account = None
        super()._failed(error, can_retry)


if __name__ == '__main__':
    daemon.strip_autologin = strip_autologin
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    dbus.mainloop.glib.threads_init()
    system_bus = dbus.SystemBus()
    main_loop = GLib.MainLoop()
    name = dbus.service.BusName(daemon.BUS, system_bus)
    Installer(system_bus, main_loop)
    main_loop.run()
