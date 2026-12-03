/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2024 elementary, Inc. (https://elementary.io)
 *
 * Oculus Desktop: greetd runs a single session per seat, so there is no
 * user switching or guest session (no org.freedesktop.DisplayManager).
 * Only the current user row (with Log Out) and the settings link remain.
 */

public class QuickSettings.UserList : Gtk.Box {
    private Gtk.Popover? popover;
    private UserRow current_user_row;

    construct {
        current_user_row = new UserRow (UserManager.get_current_user ());

        var current_user_list_box = new Gtk.ListBox ();
        current_user_list_box.append (current_user_row);

        var settings_button = new Wingpanel.PopoverMenuItem () {
            text = _("User Accounts Settings…")
        };

        orientation = VERTICAL;
        append (current_user_list_box);
        append (new Gtk.Separator (HORIZONTAL));
        append (settings_button);

        settings_button.clicked.connect (() => {
            show_settings ();
        });

        realize.connect (() => {
            popover = (Gtk.Popover) get_ancestor (typeof (Gtk.Popover));
        });

        UserManager.setup_session_interface.begin ((obj, res) => {
            var session_interface = UserManager.setup_session_interface.end (res);

            current_user_row.logout.connect (() => {
                popover.popdown ();

                session_interface.logout.begin (0, (obj, res) => {
                    try {
                        session_interface.logout.end (res);
                    } catch (Error e) {
                        if (!(e is GLib.IOError.CANCELLED)) {
                            warning ("Unable to open logout dialog: %s", e.message);
                        }
                    }
                });
            });
        });
    }

    public void update_all () {
        current_user_row.update_state.begin ();
    }

    private void show_settings () {
        try {
            AppInfo.launch_default_for_uri ("settings://accounts", null);
        } catch (Error e) {
            warning ("%s\n", e.message);
        }
    }
}
