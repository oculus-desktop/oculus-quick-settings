/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

[DBus (name = "com.oculusdesktop.gala.RemoteAccess")]
private interface ScreenSharing.RemoteAccess : DBusProxy {
    public signal void active_changed (bool active);

    public abstract async bool get_active () throws DBusError, IOError;
    public abstract async void stop_all () throws DBusError, IOError;
}

/**
 * Oculus Desktop: shown only while something is controlling or recording the screen.
 */
public class ScreenSharing.Indicator : Wingpanel.Indicator {
    private Gtk.Image? icon = null;
    private Gtk.Box? popover_widget = null;
    private RemoteAccess? remote_access = null;

    public Indicator () {
        GLib.Intl.bindtextdomain (Constants.GETTEXT_PACKAGE, Constants.LOCALEDIR);
        GLib.Intl.bind_textdomain_codeset (Constants.GETTEXT_PACKAGE, "UTF-8");

        Object (code_name: "screen-sharing");
    }

    construct {
        Bus.watch_name (
            SESSION, "com.oculusdesktop.gala", NONE,
            () => connect_to_gala.begin (),
            () => {
                remote_access = null;
                visible = false;
            }
        );
    }

    private async void connect_to_gala () {
        try {
            remote_access = yield Bus.get_proxy<RemoteAccess> (
                SESSION, "com.oculusdesktop.gala", "/com/oculusdesktop/gala/RemoteAccess"
            );
            remote_access.active_changed.connect ((active) => visible = active);
            visible = yield remote_access.get_active ();
        } catch (Error e) {
            warning ("Couldn't watch for screen sharing: %s", e.message);
        }
    }

    public override Gtk.Widget get_display_widget () {
        if (icon == null) {
            icon = new Gtk.Image.from_icon_name ("screen-shared-symbolic") {
                pixel_size = 24,
                tooltip_text = _("Your screen is being shared or controlled")
            };
        }

        return icon;
    }

    public override Gtk.Widget? get_widget () {
        if (popover_widget == null) {
            var label = new Gtk.Label (_("Your screen is being shared or controlled")) {
                margin_start = 12,
                margin_end = 12,
                wrap = true,
                max_width_chars = 24,
                justify = CENTER
            };

            var stop_button = new Gtk.Button.with_label (_("Stop")) {
                margin_start = 12,
                margin_end = 12
            };
            stop_button.add_css_class ("destructive-action");
            stop_button.clicked.connect (() => stop_all.begin ());

            popover_widget = new Gtk.Box (VERTICAL, 12) {
                margin_top = 12,
                margin_bottom = 12
            };
            popover_widget.append (label);
            popover_widget.append (stop_button);
        }

        return popover_widget;
    }

    private async void stop_all () {
        if (remote_access == null) {
            return;
        }

        try {
            yield remote_access.stop_all ();
            close ();
        } catch (Error e) {
            warning ("Couldn't stop screen sharing: %s", e.message);
        }
    }

    public override void opened () {}

    public override void closed () {}
}

public Wingpanel.Indicator? get_indicator (Module module, Wingpanel.ServerType server_type) {
    if (server_type != Wingpanel.ServerType.SESSION) {
        return null;
    }

    return new ScreenSharing.Indicator ();
}
