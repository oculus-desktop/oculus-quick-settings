/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * Auto-tiling for the workspace that is showing. The state belongs to Gala and is per workspace, so the toggle
 * follows what Gala reports (including a change of workspace and the keyboard shortcut) and hides itself when
 * Gala has no tiling interface.
 */
public class QuickSettings.TilingToggle : SettingsToggle {
    private GalaTiling? tiling = null;
    private bool tiling_enabled = false;
    private bool syncing = false;

    public TilingToggle () {
        Object (
            label: _("Auto-Tiling")
        );
    }

    construct {
        icon_name = "view-dual-symbolic";
        settings_uri = "settings://desktop/multitasking";
        tooltip_text = _("Arranges the windows on this workspace so they don't overlap.");
        visible = false;

        notify["active"].connect (on_active_changed);

        setup.begin ();
    }

    private async void setup () {
        try {
            tiling = yield Bus.get_proxy (SESSION, "com.oculusdesktop.gala.Tiling", "/com/oculusdesktop/gala/Tiling");
            tiling_enabled = tiling.enabled;
            tiling.changed.connect ((value) => {
                tiling_enabled = value;
                sync ();
            });
            tiling.notify["g-name-owner"].connect (sync);
            sync ();
        } catch (Error e) {
            info ("Gala has no tiling interface, so no tiling toggle: %s", e.message);
        }
    }

    private void sync () {
        visible = tiling != null && tiling.g_name_owner != null;

        syncing = true;
        active = visible && tiling_enabled;
        syncing = false;
    }

    private void on_active_changed () {
        if (syncing || tiling == null) {
            return;
        }

        apply.begin (active);
    }

    private async void apply (bool enabled) {
        try {
            yield tiling.set_enabled (enabled);
        } catch (Error e) {
            warning ("Couldn't change auto-tiling: %s", e.message);
        }

        // Whatever happened, show what Gala really has (its signal brings the new state)
        sync ();
    }
}
