/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* Play this computer's sound, or its screen with sound, on a Chromecast or a TV with one built in. Shown once the audio
 * service has found a device to cast to, or is already casting. Choosing a device starts it; turning the tile off
 * stops it. */
public class QuickSettings.CastToggle : SettingsToggle {
    private DBusProxy? service = null;
    private bool updating = false;
    private Gtk.Popover? chooser = null;
    private Json.Array devices = new Json.Array ();
    private string casting_name = "";
    private bool is_casting = false;

    public CastToggle () {
        Object (
            label: _("Cast")
        );
    }

    construct {
        icon_name = "video-display-symbolic";
        settings_uri = "settings://sound/network";
        visible = false;

        notify["active"].connect (() => {
            if (updating || service == null) {
                return;
            }

            if (active && !is_casting) {
                // Turning it on means choosing where to: the tile stays off until something is chosen
                set_active_silently (false);
                show_chooser ();
            } else if (!active && is_casting) {
                service.call.begin ("StopCast", null, DBusCallFlags.NONE, -1, null, (obj, res) => {
                    try {
                        service.call.end (res);
                    } catch (Error e) {
                        warning ("Could not stop casting: %s", e.message);
                    }
                });
            }
        });

        DBusProxy.create_for_bus.begin (
            BusType.SESSION, DBusProxyFlags.DO_NOT_AUTO_START, null,
            "com.oculusdesktop.AudioNetwork1", "/com/oculusdesktop/AudioNetwork1", "com.oculusdesktop.AudioNetwork1", null,
            (obj, res) => {
                try {
                    service = DBusProxy.create_for_bus.end (res);
                    service.g_properties_changed.connect (() => update ());
                    service.notify["g-name-owner"].connect (() => update ());
                    update ();
                } catch (Error e) {
                    debug ("The audio sharing service is not available: %s", e.message);
                }
            }
        );
    }

    private void set_active_silently (bool value) {
        updating = true;
        active = value;
        updating = false;
    }

    private string text_property (string name) {
        var value = service != null ? service.get_cached_property (name) : null;
        return value != null ? value.get_string () : "";
    }

    private void update () {
        devices = new Json.Array ();
        is_casting = false;
        casting_name = "";
        if (service == null || service.get_name_owner () == null) {
            visible = false;
            return;
        }

        try {
            devices = Json.from_string (text_property ("CastDevices")).get_array ();
            var state = Json.from_string (text_property ("CastState")).get_object ();
            is_casting = state.get_string_member_with_default ("state", "") != "";
            casting_name = state.get_string_member_with_default ("name", "");
            var failure = state.get_string_member_with_default ("error", "");
            string playing = "";
            if (state.has_member ("track")) {
                var track = state.get_object_member ("track");
                var title = track.get_string_member_with_default ("title", "");
                var artist = track.get_string_member_with_default ("artist", "");
                playing = artist != "" ? "%s, %s".printf (title, artist) : title;
            }

            tooltip_text = is_casting
                ? (playing != ""
                    ? _("Casting to %s: %s. Turn off to stop.").printf (casting_name, playing)
                    : _("Casting to %s. Turn off to stop.").printf (casting_name))
                : failure != "" ? failure : null;
        } catch (Error e) {
            debug ("Cast state: %s", e.message);
        }

        visible = devices.get_length () > 0 || is_casting;
        set_active_silently (is_casting);
    }

    private void show_chooser () {
        if (chooser != null) {
            chooser.unparent ();
        }

        var box = new Gtk.Box (VERTICAL, 6) {
            margin_top = 9,
            margin_bottom = 9,
            margin_start = 9,
            margin_end = 9
        };
        var title = new Gtk.Label (_("Cast to")) {
            xalign = 0
        };
        title.add_css_class ("heading");
        box.append (title);

        foreach (var element in devices.get_elements ()) {
            var device = element.get_object ();
            var id = device.get_string_member_with_default ("id", "");
            var line = new Gtk.Box (HORIZONTAL, 6);
            line.append (new Gtk.Label (device.get_string_member_with_default ("name", id)) {
                xalign = 0,
                hexpand = true
            });
            var audio = new Gtk.Button.with_label (_("Sound"));
            var screen = new Gtk.Button.with_label (_("Screen"));
            line.append (audio);
            line.append (screen);
            box.append (line);
            audio.clicked.connect (() => start (id, "audio"));
            screen.clicked.connect (() => start (id, "screen"));
        }

        chooser = new Gtk.Popover () {
            child = box
        };
        chooser.set_parent (this);
        chooser.popup ();
    }

    private void start (string id, string what) {
        if (chooser != null) {
            chooser.popdown ();
        }

        service.call.begin ("StartCast", new Variant ("(ss)", id, what), DBusCallFlags.NONE, -1, null, (obj, res) => {
            try {
                service.call.end (res);
            } catch (Error e) {
                warning ("Could not start casting: %s", e.message);
            }
        });
    }
}
