/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 Oculus Desktop
 */

/**
 * Graphics mode of a laptop with an integrated and an NVIDIA GPU: integrated only, Hybrid or NVIDIA only.
 * The state is /run/oculus/gpu-mode.json and changes go through `pkexec /usr/libexec/oculus-gpu-mode set MODE`.
 * A new mode applies after a restart, so choosing one asks for confirmation first.
 */
public class QuickSettings.GraphicsMode : Gtk.Box {
    private const string STATUS_PATH = "/run/oculus/gpu-mode.json";
    private const string HELPER = "/usr/libexec/oculus-gpu-mode";

    // For the tests, which point it at a file of their own
    public static string? status_path;

    private Gtk.ToggleButton integrated_button;
    private Gtk.ToggleButton hybrid_button;
    private Gtk.ToggleButton nvidia_button;
    private Gtk.Label note_label;
    private GLib.FileMonitor? monitor = null;

    private string saved_mode = "hybrid";
    private string applied_mode = "hybrid";
    private string integrated_name = "Intel";
    private string unavailable_reason = "none";
    private bool display_on_integrated = true;
    private bool updating = false;

    class construct {
        set_css_name ("graphicsmode");
    }

    construct {
        orientation = VERTICAL;
        spacing = 6;
        visible = false;

        var title = new Gtk.Label (_("Graphics")) {
            halign = START
        };
        title.add_css_class (Granite.CssClass.SMALL);

        integrated_button = new Gtk.ToggleButton.with_label (integrated_name);
        hybrid_button = new Gtk.ToggleButton.with_label (_("Hybrid")) {
            group = integrated_button,
            tooltip_text = _("The integrated graphics draw the screen. NVIDIA graphics turn on only for apps that need them, and sleep when idle.")
        };
        nvidia_button = new Gtk.ToggleButton.with_label ("NVIDIA") {
            group = integrated_button,
            tooltip_text = _("NVIDIA graphics draw everything. Uses more power.")
        };

        var button_box = new Gtk.Box (HORIZONTAL, 0) {
            homogeneous = true
        };
        button_box.add_css_class ("linked");
        button_box.append (integrated_button);
        button_box.append (hybrid_button);
        button_box.append (nvidia_button);

        note_label = new Gtk.Label ("") {
            halign = START,
            wrap = true,
            xalign = 0,
            visible = false
        };
        note_label.add_css_class (Granite.CssClass.SMALL);
        note_label.add_css_class (Granite.CssClass.DIM);

        append (title);
        append (button_box);
        append (note_label);

        integrated_button.toggled.connect (() => on_toggled (integrated_button, "intel"));
        hybrid_button.toggled.connect (() => on_toggled (hybrid_button, "hybrid"));
        nvidia_button.toggled.connect (() => on_toggled (nvidia_button, "nvidia"));

        try {
            monitor = GLib.File.new_for_path (status_path ?? STATUS_PATH).monitor_file (NONE);
            monitor.changed.connect (() => refresh.begin ());
        } catch (Error e) {
            debug ("Cannot monitor the graphics status: %s", e.message);
        }

        refresh.begin ();
    }

    private async void refresh () {
        bool show = false;
        bool restart_needed = false;
        try {
            uint8[] contents;
            yield GLib.File.new_for_path (status_path ?? STATUS_PATH).load_contents_async (null, out contents, null);
            var parser = new Json.Parser ();
            parser.load_from_data ((string) contents);
            var root = parser.get_root ().get_object ();

            saved_mode = root.get_string_member_with_default ("mode", "hybrid");
            applied_mode = root.get_string_member_with_default ("applied", "hybrid");
            restart_needed = root.get_boolean_member_with_default ("restart_needed", false);
            unavailable_reason = root.get_string_member_with_default ("reason", "none");
            integrated_name = root.get_string_member_with_default ("integrated_vendor", "intel") == "amd" ? "AMD" : "Intel";
            display_on_integrated = root.get_boolean_member_with_default ("display_on_integrated", true);
            show = root.get_boolean_member_with_default ("nvidia_gpu", false)
                && root.get_boolean_member_with_default ("integrated_gpu", false);
        } catch (Error e) {
            debug ("No graphics mode status: %s", e.message);
        }

        visible = show;
        if (!show) {
            return;
        }

        updating = true;
        integrated_button.label = integrated_name;
        integrated_button.tooltip_text = _("%s graphics only. NVIDIA graphics are turned off to save power.").printf (integrated_name);
        integrated_button.active = saved_mode == "intel";
        hybrid_button.active = saved_mode == "hybrid";
        nvidia_button.active = saved_mode == "nvidia";

        // Until Secure Boot approves the NVIDIA modules only the integrated-only mode can work
        bool nvidia_blocked = unavailable_reason == "secure-boot";
        hybrid_button.sensitive = !nvidia_blocked || saved_mode == "hybrid";
        nvidia_button.sensitive = !nvidia_blocked || saved_mode == "nvidia";
        if (nvidia_blocked) {
            hybrid_button.tooltip_text = _("NVIDIA graphics are waiting for Secure Boot approval in System Settings.");
            nvidia_button.tooltip_text = hybrid_button.tooltip_text;
        }

        // Integrated-only and Hybrid draw the screen on the integrated GPU, which is useless when every monitor is
        // plugged into the NVIDIA card. Keep the current choice selectable so the buttons never strand it.
        if (!display_on_integrated) {
            var no_display = _("No monitor is connected to the %s graphics. Plug one in to use this mode.").printf (integrated_name);
            integrated_button.sensitive = saved_mode == "intel";
            hybrid_button.sensitive = saved_mode == "hybrid";
            if (!integrated_button.sensitive) {
                integrated_button.tooltip_text = no_display;
            }
            if (!hybrid_button.sensitive) {
                hybrid_button.tooltip_text = no_display;
            }
        } else if (!nvidia_blocked) {
            integrated_button.sensitive = true;
        }

        note_label.visible = restart_needed;
        if (restart_needed) {
            note_label.label = _("Restart to switch to %s.").printf (mode_name (saved_mode));
        }
        updating = false;
    }

    private string mode_name (string mode) {
        switch (mode) {
            case "intel":
                return _("%s graphics only").printf (integrated_name);
            case "nvidia":
                return _("NVIDIA graphics only");
            default:
                return _("Hybrid graphics");
        }
    }

    private void on_toggled (Gtk.ToggleButton button, string mode) {
        if (updating || !button.active || mode == saved_mode) {
            return;
        }

        var popover = (Gtk.Popover?) get_ancestor (typeof (Gtk.Popover));
        if (popover != null) {
            popover.popdown ();
        }

        string explanation;
        switch (mode) {
            case "intel":
                explanation = _("%s graphics will draw everything and NVIDIA graphics will be turned off, which saves the most power. Apps can't use NVIDIA graphics.").printf (integrated_name);
                break;
            case "nvidia":
                explanation = _("NVIDIA graphics will draw everything. This is the fastest option, but uses the most power.");
                break;
            default:
                explanation = _("%s graphics will draw the screen. NVIDIA graphics turn on only for apps that need them, and sleep when idle.").printf (integrated_name);
                break;
        }

        var dialog = new Granite.MessageDialog.with_image_from_icon_name (
            _("Switch to %s?").printf (mode_name (mode)),
            _("%s\n\nThis takes effect after a restart. Save your work before restarting.").printf (explanation),
            "video-display",
            Gtk.ButtonsType.NONE
        );
        dialog.add_button (_("Cancel"), 0);
        dialog.add_button (_("Switch at Next Restart"), 1);
        var restart_now = (Gtk.Button) dialog.add_button (_("Switch and Restart Now"), 2);
        restart_now.add_css_class (Granite.CssClass.SUGGESTED);

        dialog.response.connect ((response) => {
            dialog.destroy ();
            if (response == 1 || response == 2) {
                apply_mode.begin (mode, response == 2);
            } else {
                refresh.begin ();
            }
        });
        dialog.present ();
    }

    private async void apply_mode (string mode, bool restart) {
        bool ok = false;
        try {
            var process = new GLib.Subprocess (NONE, "pkexec", HELPER, "set", mode);
            ok = yield process.wait_check_async ();
        } catch (Error e) {
            warning ("Could not change the graphics mode: %s", e.message);
        }

        yield refresh ();

        if (!ok) {
            note_label.label = _("The graphics mode could not be changed.");
            note_label.visible = true;
            return;
        }

        if (restart) {
            try {
                Login1Manager.get_default ().proxy.reboot (true);
            } catch (Error e) {
                warning ("Could not restart: %s", e.message);
            }
        }
    }
}
