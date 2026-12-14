/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* Connect or disconnect Tailscale. Only shown once Tailscale has been turned on (in onboarding or Settings > Network),
 * since the service that talks to it, oculus-tailscale, is what tells us whether it exists. */
public class QuickSettings.TailscaleToggle : SettingsToggle {
    private DBusProxy? service = null;
    private bool updating = false;

    public TailscaleToggle () {
        Object (
            label: _("Tailscale")
        );
    }

    construct {
        icon_name = "com.oculusdesktop.tailscale-symbolic";
        settings_uri = "settings://network";
        visible = false;

        notify["active"].connect (() => {
            if (updating || service == null) {
                return;
            }

            // A signed-out Tailscale needs the browser, which Settings handles
            var state = state_name ();
            if (active && (state == "NeedsLogin" || state == "NeedsMachineAuth")) {
                set_active_silently (false);
                try {
                    AppInfo.launch_default_for_uri (settings_uri, null);
                } catch (Error e) {
                    warning ("Could not open Network settings: %s", e.message);
                }
                return;
            }

            service.call.begin (active ? "Up" : "Down", null, DBusCallFlags.NONE, -1, null, (obj, res) => {
                try {
                    service.call.end (res);
                } catch (Error e) {
                    warning ("Could not change Tailscale: %s", e.message);
                    update ();
                }
            });
        });

        DBusProxy.create_for_bus.begin (
            BusType.SESSION, DBusProxyFlags.DO_NOT_AUTO_START, null,
            "com.oculusdesktop.tailscale", "/com/oculusdesktop/Tailscale1", "com.oculusdesktop.Tailscale1", null,
            (obj, res) => {
                try {
                    service = DBusProxy.create_for_bus.end (res);
                    service.g_properties_changed.connect (() => update ());
                    service.notify["g-name-owner"].connect (() => update ());
                    update ();
                } catch (Error e) {
                    debug ("Tailscale is not available: %s", e.message);
                }
            }
        );
    }

    private string state_name () {
        var value = service != null ? service.get_cached_property ("State") : null;
        return value != null ? value.get_string () : "Disabled";
    }

    private void set_active_silently (bool value) {
        updating = true;
        active = value;
        updating = false;
    }

    private void update () {
        var state = state_name ();

        // "Disabled" means tailscaled is off (never opted in) and "Unavailable" that Tailscale is not installed
        visible = state != "Disabled" && state != "Unavailable";
        set_active_silently (state == "Running" || state == "Starting");

        var exit_node = service.get_cached_property ("ExitNode");
        var paused = service.get_cached_property ("ExitNodePaused");
        var using_exit_node = state == "Running" && exit_node != null && exit_node.get_string () != "";
        if (paused != null && paused.get_boolean ()) {
            icon_name = "com.oculusdesktop.tailscale-paused-symbolic";
        } else if (using_exit_node) {
            icon_name = "com.oculusdesktop.tailscale-exit-node-symbolic";
        } else if (state == "Running" || state == "Starting") {
            icon_name = "com.oculusdesktop.tailscale-symbolic";
        } else {
            icon_name = "com.oculusdesktop.tailscale-disconnected-symbolic";
        }

        // Only a parent may turn Tailscale on or off on a managed computer
        var parent = service.get_cached_property ("Managed");
        var managed = parent != null && parent.get_boolean ();
        sensitive = !managed;

        if (managed) {
            tooltip_text = _("Managed by your parent");
        } else if (using_exit_node) {
            tooltip_text = _("Connected, using an exit node");
        } else if (paused != null && paused.get_boolean ()) {
            tooltip_text = _("Connected, exit node paused while you sign in to this network");
        } else if (state == "NeedsLogin" || state == "NeedsMachineAuth") {
            tooltip_text = _("Sign in to Tailscale in Network settings");
        } else {
            tooltip_text = null;
        }
    }
}
