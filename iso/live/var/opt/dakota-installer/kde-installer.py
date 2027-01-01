#!/usr/bin/python3
"""Dakota's installer window (installer.py) for an image without GNOME.

It asks for the first account before the install, because no account setup
runs during it (see kde-daemon.py), and stays open until the end.
"""
import sys

import gi
gi.require_version('Gtk', '4.0')
gi.require_version('Adw', '1')
from gi.repository import Adw, Gio, GLib, Gtk
import dbus.mainloop.glib

import account
import installer  # also makes _() available
import strength


class Installer(installer.Installer):
    account = None

    def install(self, name, ident):
        self._installer.SetAccount(*self.account)
        super().install(name, ident)


class AccountDialog(Adw.AlertDialog):
    """Asks for the account. Calls done(account) when the user goes on."""
    __gtype_name__ = 'AccountDialog'

    def __init__(self, before, done):
        super().__init__(
            heading=_("Create Your Account"),
            body=_("You log in with it after the restart. It can change the whole system."))
        self._done = done
        self._suggested = ''
        self._name = Adw.EntryRow(title=_("Your Name"))
        self._username = Adw.EntryRow(title=_("Username"))
        self._password = Adw.PasswordEntryRow(title=_("Password"))
        self._confirm = Adw.PasswordEntryRow(title=_("Confirm Password"))
        group = Adw.PreferencesGroup()
        for row in (self._name, self._username, self._password, self._confirm):
            group.add(row)
        self._hint = Gtk.Label(wrap=True, xalign=0, width_chars=40, max_width_chars=40)
        self._hint.add_css_class('dim-label')
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.append(group)
        box.append(self._hint)
        self.set_extra_child(box)
        self.add_response('cancel', _("Cancel"))
        self.add_response('install', _("Erase Disk and Install"))
        self.set_response_appearance('install', Adw.ResponseAppearance.DESTRUCTIVE)
        self.set_close_response('cancel')
        if before is not None:
            self._name.set_text(before.full_name)
            self._username.set_text(before.username)
        self._name.connect('changed', self._name_changed)
        for row in (self._username, self._password, self._confirm):
            row.connect('changed', self._check)
        self.connect('response', self._answered)
        self._check()

    def _account(self):
        return account.Account(self._name.get_text(), self._username.get_text(), self._password.get_text())

    def _name_changed(self, *args):
        # Follow the name until the user types a username of their own.
        if self._username.get_text() == self._suggested:
            self._suggested = account.suggest(self._name.get_text())
            self._username.set_text(self._suggested)
        self._check()

    def _check(self, *args):
        wanted = self._account()
        problem = account.problem(wanted) or strength.refusal(wanted.password)
        if not problem and self._confirm.get_text() != wanted.password:
            problem = _("Type the same password twice.")
        self._hint.set_label(problem)
        self.set_response_enabled('install', not problem)

    def _answered(self, dialog, response):
        if response == 'install':
            self._done(self._account())


class InstallerApp(installer.InstallerApp):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self._row = None
        self._before = None
        # An action, so that the end-to-end test can open the form.
        action = Gio.SimpleAction.new('account-form', None)
        action.connect('activate', self._ask_account)
        self.add_action(action)

    def start_install(self, row):
        """The user has confirmed the disk."""
        self._row = row
        self._ask_account()

    def _ask_account(self, *args):
        AccountDialog(self._before, self._account_given).present(self.win)

    def _account_given(self, wanted):
        # Offered again when the disk could not be prepared.
        self._before = wanted._replace(password='')
        if self._row is None:
            return
        self.installer.account = wanted
        self._status_content = None
        super().start_install(self._row)
        self.installer.account = None
        if self._status_content is not None:
            self._status_content.StatusPage.set_description(
                _("This takes a few minutes. Keep the install media in until it is done."))

    def _maybe_hand_over(self):
        """Nothing to hand over to. The passphrase is forgotten at the same
        moment as in Dakota: preparing the disk can no longer be retried."""
        if not self._handed_over and self.installer.status()[0] == 'installing':
            self._handed_over = True
            self._forget_passphrase()
        return False

    def _on_finished(self):
        super()._on_finished()
        self._status_content.StatusPage.set_description(
            _("Restart, then log in with your account. The live session and its files are removed then. "
              "You can take out the install media."))


if __name__ == '__main__':
    installer.Installer = Installer
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    # The window's application ID on Wayland, which the desktop matches to the
    # desktop entry (as in installer.py).
    GLib.set_prgname('org.projectbluefin.Installer')
    app = InstallerApp(GLib.MainLoop(), application_id='org.projectbluefin.Installer')
    app.run(sys.argv)
