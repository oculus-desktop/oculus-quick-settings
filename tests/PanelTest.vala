/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The indicator, its popover and dialogs against fake services. The cases share one indicator, as the panel does (it
 * owns a bus name), and each starts with the popover closed and the settings, fakes and files as they were */

private delegate bool Check ();

private DBusConnection client;
private Gtk.Application app;
private Wingpanel.Indicator indicator;
private Gtk.Window window;
private Gtk.Popover popover;
private Gtk.Widget panel;
private string tmp;

private void pump (uint ms) {
    bool done = false;
    Timeout.add (ms, () => {
        done = true;
        return Source.REMOVE;
    });
    while (!done) {
        MainContext.default ().iteration (true);
    }
}

private void until (Check check, string what) {
    var deadline = get_monotonic_time () + 10 * TimeSpan.SECOND;
    while (!check ()) {
        if (get_monotonic_time () > deadline) {
            error ("timed out waiting for %s", what);
        }
        pump (10);
    }
}

private delegate bool Matches (Gtk.Widget widget);

private Gtk.Widget? find (Gtk.Widget root, Matches matches) {
    if (matches (root)) {
        return root;
    }
    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        var found = find (child, matches);
        if (found != null) {
            return found;
        }
    }
    return null;
}

private Gtk.Button? button_with_tooltip (Gtk.Widget root, string tooltip) {
    return (Gtk.Button?) find (root, (w) => w is Gtk.Button && w.tooltip_text == tooltip);
}

private Gtk.Button? button_with_icon (Gtk.Widget root, string icon) {
    return (Gtk.Button?) find (root, (w) => w is Gtk.Button && ((Gtk.Button) w).icon_name == icon);
}

private Gtk.Button? button_with_label (Gtk.Widget root, string label) {
    return (Gtk.Button?) find (root, (w) => w is Gtk.Button && ((Gtk.Button) w).label == label);
}

private bool has_text (Gtk.Widget root, string text) {
    return find (root, (w) => w is Gtk.Label && ((Gtk.Label) w).label == text) != null;
}

private QuickSettings.SettingsToggle? tile (Gtk.Widget root, string label) {
    return (QuickSettings.SettingsToggle?) find (root,
        (w) => w is QuickSettings.SettingsToggle && ((QuickSettings.SettingsToggle) w).label == label);
}

private T? child_of_type<T> (Gtk.Widget root) {
    return (T?) find (root, (w) => w.get_type () == typeof (T));
}

private void open_popover () {
    popover.popup ();
    until (() => popover.get_mapped (), "popover");
}

private Gtk.Window? toplevel_of_type (Type type) {
    foreach (var candidate in Gtk.Window.list_toplevels ()) {
        if (candidate.get_type () == type && candidate.visible) {
            return (Gtk.Window) candidate;
        }
    }
    return null;
}

private void test_display_and_popover () {
    assert_cmpstr (indicator.code_name, CompareOperator.EQ, "quick-settings");
    assert_cmpstr (((Gtk.Image) indicator.get_display_widget ()).icon_name, CompareOperator.EQ, "quick-settings-symbolic");

    indicator.opened (); // before there is a popover: nothing to do
    indicator.closed ();

    panel = indicator.get_widget ();
    assert_true (indicator.get_widget () == panel);
    popover.child = panel;
    open_popover ();

    foreach (var label in new string[] { "Prevent Sleep", "Screen Reader", "Onscreen Keyboard", "Dark Mode" }) {
        assert_nonnull (tile (panel, label));
    }
    until (() => tile (panel, "Rotation Lock") != null, "rotation lock");
}

/* The list is built before the accounts service has answered */
private void test_user_list () {
    var list = child_of_type<QuickSettings.UserList> (panel);
    until (() => has_text (list, "Test Person"), "current user");
    assert_false (has_text (list, "Guest"));
    var row = child_of_type<QuickSettings.UserRow> (list);
    assert_false (row.is_guest);
    until (() => row.state == ACTIVE, "state");
    assert_false (row.selectable);
    assert_false (row.activatable);
    assert_true (has_text (list, "Logged in"));
}

private void test_avatar_and_tooltip () {
    var avatar = child_of_type<Adw.Avatar> (child_of_type<QuickSettings.AvatarButton> (panel));
    until (() => avatar.text == "Test Person", "avatar name");

    indicator.opened ();
    var button = (Gtk.Button) child_of_type<QuickSettings.AvatarButton> (panel).parent;
    until (() => button.tooltip_markup != null, "tooltip");
    // The test runner's own name from the system, not the fake account
    assert_true (button.tooltip_markup.has_prefix ("Logged in as “"));
    // The guest session is online too
    until (() => "1 other person logged in" in button.tooltip_markup, "other people");

    // Clicking the avatar shows the accounts, closing the popover goes back
    var stack = child_of_type<Gtk.Stack> (panel);
    var main_page = stack.visible_child;
    button.clicked ();
    assert_true (stack.visible_child is QuickSettings.UserList);
    indicator.closed ();
    assert_true (stack.visible_child == main_page);
}

private void test_account_changes () {
    var list = child_of_type<QuickSettings.UserList> (panel);
    var row = child_of_type<QuickSettings.UserRow> (list);
    var avatar_file = Path.build_filename (tmp, "avatar.png");
    try {
        new Gdk.MemoryTexture (1, 1, R8G8B8A8, new Bytes ({ 1, 2, 3, 255 }), 4).save_to_png (avatar_file);
    } catch (Error e) {
        error (e.message);
    }

    Fakes.account.real_name = "Renamed Person";
    Fakes.account.icon_file = avatar_file;
    Fakes.account.locked = true;
    try {
        Fakes.account_changed ("RealName", new Variant.string ("Renamed Person"));
        Fakes.account_changed ("IconFile", new Variant.string (avatar_file));
        Fakes.account_changed ("Locked", new Variant.boolean (true));
    } catch (Error e) {
        error (e.message);
    }
    until (() => has_text (list, "Renamed Person"), "new name");
    until (() => has_text (list, "Locked"), "locked");
    assert_false (row.sensitive);
    assert_nonnull (child_of_type<Adw.Avatar> (row).custom_image);
    until (() => child_of_type<Adw.Avatar> (child_of_type<QuickSettings.AvatarButton> (panel)).custom_image != null,
        "panel avatar");
    list.update_all ();
}

private void test_guest_row () {
    var box = new Gtk.ListBox ();
    var guest = new QuickSettings.UserRow (null);
    box.append (guest);
    assert_true (guest.is_guest);
    until (() => has_text (guest, "Guest"), "guest row");
    bool done = false;
    guest.get_user_state.begin ((o, res) => {
        assert_cmpint (guest.get_user_state.end (res), CompareOperator.EQ, UserState.OFFLINE); // its session is online, not active
        done = true;
    });
    until (() => done, "guest state");

    Fakes.guest_session.state = "active";
    done = false;
    QuickSettings.UserManager.get_guest_state.begin ((o, res) => {
        assert_cmpint (QuickSettings.UserManager.get_guest_state.end (res), CompareOperator.EQ, UserState.ACTIVE);
        done = true;
    });
    until (() => done, "active guest");
    Fakes.guest_session.state = "online";

    done = false;
    QuickSettings.UserManager.get_user_state.begin (9999, (o, res) => {
        assert_cmpint (QuickSettings.UserManager.get_user_state.end (res), CompareOperator.EQ, UserState.OFFLINE);
        done = true;
    });
    until (() => done, "unknown user");

    assert_cmpint (UserState.to_enum ("online"), CompareOperator.EQ, UserState.ONLINE);
    assert_cmpint (UserState.to_enum ("closing"), CompareOperator.EQ, UserState.OFFLINE);
}

private void test_log_out () {
    open_popover ();
    var list = child_of_type<QuickSettings.UserList> (panel);
    var stack = child_of_type<Gtk.Stack> (panel);
    stack.visible_child = list;
    var button = button_with_icon (list, "system-log-out-symbolic");
    until (() => {
        if (Fakes.count ("Logout 0") == 0) {
            button.clicked ();
        }
        return Fakes.count ("Logout 0") > 0;
    }, "logout");
    until (() => !popover.get_mapped (), "popover to close");
}

private void test_session_buttons () {
    var session = child_of_type<QuickSettings.SessionBox> (panel);
    indicator.closed ();

    open_popover ();
    button_with_tooltip (session, "Suspend").clicked ();
    until (() => Fakes.count ("Suspend true") == 1, "suspend");
    until (() => !popover.get_mapped (), "popover to close");

    open_popover ();
    var lock_button = button_with_icon (session, "system-lock-screen-symbolic");
    assert_true ("Lock" in lock_button.tooltip_markup);
    new Settings ("org.gnome.settings-daemon.plugins.media-keys").set_strv ("screensaver", { "<Super>z" });
    until (() => "Z" in lock_button.tooltip_markup, "new shortcut in the tooltip");
    lock_button.clicked ();
    until (() => Fakes.count ("Lock") == 1, "lock");
}

private bool opened_uri (string uri) {
    string contents;
    try {
        FileUtils.get_contents (Path.build_filename (tmp, "opened"), out contents);
    } catch (FileError e) {
        return false;
    }
    return uri in contents.split ("\n");
}

private void test_settings_links () {
    open_popover ();
    button_with_tooltip (panel, "System Settings…").clicked ();
    until (() => opened_uri ("settings://"), "system settings");

    open_popover ();
    var item = (Wingpanel.PopoverMenuItem) find (panel, (w) => w is Wingpanel.PopoverMenuItem);
    item.clicked ();
    until (() => opened_uri ("settings://accounts"), "account settings");

    // A middle click on a tile opens its page
    open_popover ();
    var keyboard = tile (panel, "Onscreen Keyboard");
    var toggle = child_of_type<Gtk.ToggleButton> (keyboard);
    var controllers = toggle.observe_controllers ();
    for (uint i = 0; i < controllers.get_n_items (); i++) {
        var click = controllers.get_item (i) as Gtk.GestureClick;
        if (click != null && click.button == Gdk.BUTTON_MIDDLE) {
            Signal.emit_by_name (click, "pressed", 1, 0.0, 0.0);
        }
    }
    until (() => opened_uri ("settings://input/keyboard/behavior"), "keyboard settings");
    until (() => !popover.get_mapped (), "popover to close");
}

private void test_settings_bindings () {
    var a11y = new Settings ("org.gnome.desktop.a11y.applications");
    var keyboard = tile (panel, "Onscreen Keyboard");
    keyboard.active = true;
    assert_true (a11y.get_boolean ("screen-keyboard-enabled"));
    a11y.set_boolean ("screen-reader-enabled", true);
    until (() => tile (panel, "Screen Reader").active, "screen reader");

    var colors = new Settings ("io.elementary.settings-daemon.prefers-color-scheme");
    var dark = tile (panel, "Dark Mode");
    dark.active = true;
    assert_cmpint (colors.get_enum ("color-scheme"), CompareOperator.EQ, Granite.Settings.ColorScheme.DARK);
    dark.active = false;
    assert_cmpint (colors.get_enum ("color-scheme"), CompareOperator.EQ, Granite.Settings.ColorScheme.NO_PREFERENCE);
    colors.set_enum ("color-scheme", Granite.Settings.ColorScheme.DARK);
    until (() => dark.active, "dark mode from settings");

    var touchscreen = new Settings ("org.gnome.settings-daemon.peripherals.touchscreen");
    var rotation = tile (panel, "Rotation Lock");
    var lock_image = (Gtk.Image) find (rotation, (w) => w.has_css_class ("lock"));
    assert_cmpstr (lock_image.icon_name, CompareOperator.EQ, "quick-settings-rotation-allowed-symbolic");
    touchscreen.set_boolean ("orientation-lock", true);
    until (() => rotation.active, "rotation lock from settings");
    assert_cmpstr (lock_image.icon_name, CompareOperator.EQ, "quick-settings-rotation-locked-symbolic");

    var own = new Settings ("io.elementary.desktop.quick-settings");
    own.set_boolean ("show-a11y", false);
    until (() => tile (panel, "Screen Reader") == null, "hidden accessibility tiles");
    assert_null (child_of_type<QuickSettings.TextScale> (panel));
    own.set_boolean ("show-a11y", true);
    until (() => tile (panel, "Screen Reader") != null, "accessibility tiles again");
    assert_nonnull (child_of_type<QuickSettings.TextScale> (panel));
}

private void test_text_scale () {
    var scale = child_of_type<QuickSettings.TextScale> (panel);
    var settings = new Settings ("org.gnome.desktop.interface");
    var bigger = button_with_tooltip (scale, "Increase text size");
    var smaller = button_with_tooltip (scale, "Decrease text size");
    until (() => bigger.sensitive && smaller.sensitive, "initial buttons");

    bigger.clicked ();
    bigger.clicked ();
    until (() => Math.fabs (settings.get_double ("text-scaling-factor") - 1.10) < 0.001, "larger text");
    smaller.clicked ();
    until (() => Math.fabs (settings.get_double ("text-scaling-factor") - 1.05) < 0.001, "smaller text");

    settings.set_double ("text-scaling-factor", 1.75);
    until (() => !bigger.sensitive, "upper limit");
    assert_true (smaller.sensitive);
    settings.set_double ("text-scaling-factor", 0.75);
    until (() => !smaller.sensitive, "lower limit");
    assert_true (bigger.sensitive);
    pump (400); // the panel writes back what it was told
    settings.reset ("text-scaling-factor");
    pump (400);
}

private void test_prevent_sleep () {
    var sleep = tile (panel, "Prevent Sleep");
    sleep.active = true;
    until (() => Fakes.count ("Inhibit 4 Prevent session from suspending") == 1, "suspend inhibitor");
    until (() => Fakes.count ("Inhibit 8 Prevent session from idle") == 1, "idle inhibitor");
    assert_cmpstr (sleep.icon_name, CompareOperator.EQ, "system-suspend-disabled-symbolic");

    sleep.active = false;
    until (() => Fakes.count ("Uninhibit 4") == 1 && Fakes.count ("Uninhibit 8") == 1, "uninhibit");
    assert_cmpstr (sleep.icon_name, CompareOperator.EQ, "system-suspend-symbolic");
}

private void write_status (string json) {
    try {
        FileUtils.set_contents (QuickSettings.GraphicsMode.status_path, json);
    } catch (Error e) {
        error (e.message);
    }
}

private void write_mode (string mode, string extra = "") {
    write_status ("""{"mode": "%s", "applied": "hybrid", "nvidia_gpu": true, "integrated_gpu": true%s}"""
        .printf (mode, extra));
}

private Gtk.ToggleButton mode_button (Gtk.Widget graphics, string label) {
    return (Gtk.ToggleButton) button_with_label (graphics, label);
}

private Granite.MessageDialog mode_dialog () {
    until (() => toplevel_of_type (typeof (Granite.MessageDialog)) != null, "confirmation");
    return (Granite.MessageDialog) toplevel_of_type (typeof (Granite.MessageDialog));
}

private void answer (int response) {
    mode_dialog ().response (response);
    until (() => toplevel_of_type (typeof (Granite.MessageDialog)) == null, "dialog to close");
}

private void test_graphics_status () {
    var graphics = child_of_type<QuickSettings.GraphicsMode> (panel);
    assert_false (graphics.visible); // no status file yet

    write_mode ("hybrid", """, "integrated_vendor": "amd" """);
    until (() => graphics.visible, "graphics choice");
    assert_true (mode_button (graphics, "Hybrid").active);
    assert_true (mode_button (graphics, "AMD").sensitive);

    write_mode ("intel", """, "restart_needed": true """);
    until (() => has_text (graphics, "Restart to switch to Intel graphics only."), "restart note");
    assert_true (mode_button (graphics, "Intel").active);
    write_mode ("nvidia", """, "restart_needed": true """);
    until (() => has_text (graphics, "Restart to switch to NVIDIA graphics only."), "nvidia note");
    write_mode ("hybrid", """, "restart_needed": true """);
    until (() => has_text (graphics, "Restart to switch to Hybrid graphics."), "hybrid note");

    // Waiting for Secure Boot, only the integrated graphics work
    write_mode ("intel", """, "reason": "secure-boot" """);
    until (() => !mode_button (graphics, "Hybrid").sensitive, "secure boot");
    assert_false (mode_button (graphics, "NVIDIA").sensitive);
    assert_true ("Secure Boot" in mode_button (graphics, "NVIDIA").tooltip_text);

    // Every monitor on the NVIDIA card: the other modes would show nothing
    write_mode ("nvidia", """, "display_on_integrated": false """);
    until (() => mode_button (graphics, "NVIDIA").active, "nvidia mode");
    assert_false (mode_button (graphics, "Intel").sensitive);
    assert_false (mode_button (graphics, "Hybrid").sensitive);
    assert_true ("No monitor is connected" in mode_button (graphics, "Intel").tooltip_text);
    write_mode ("hybrid");
    until (() => mode_button (graphics, "Intel").sensitive, "monitor back");

    write_status ("""{"nvidia_gpu": true, "integrated_gpu": false}""");
    until (() => !graphics.visible, "desktop with one GPU");
    write_status ("not json");
    pump (200);
    assert_false (graphics.visible);
    write_mode ("hybrid");
    until (() => graphics.visible, "back");
}

private void fake_pkexec (int status) {
    try {
        var path = Path.build_filename (tmp, "pkexec");
        FileUtils.set_contents (path, "#!/bin/sh\necho \"$*\" >> '%s/pkexec.log'\nexit %d\n".printf (tmp, status));
        FileUtils.chmod (path, 0700);
    } catch (Error e) {
        error (e.message);
    }
}

private string pkexec_log () {
    string contents = "";
    try {
        FileUtils.get_contents (Path.build_filename (tmp, "pkexec.log"), out contents);
    } catch (FileError e) {
        return "";
    }
    return contents;
}

private void test_graphics_switching () {
    var graphics = child_of_type<QuickSettings.GraphicsMode> (panel);
    write_mode ("hybrid");
    until (() => graphics.visible && mode_button (graphics, "Hybrid").active, "hybrid mode");
    fake_pkexec (0);
    open_popover ();

    // Cancel puts the buttons back
    mode_button (graphics, "NVIDIA").active = true;
    assert_false (popover.get_mapped ());
    assert_cmpstr (mode_dialog ().primary_text, CompareOperator.EQ, "Switch to NVIDIA graphics only?");
    assert_true ("uses the most power" in mode_dialog ().secondary_text);
    answer (0);
    until (() => mode_button (graphics, "Hybrid").active, "choice restored");
    assert_cmpstr (pkexec_log (), CompareOperator.EQ, "");

    mode_button (graphics, "Intel").active = true;
    assert_true ("turned off" in mode_dialog ().secondary_text);
    answer (1);
    until (() => pkexec_log () == "/usr/libexec/oculus-gpu-mode set intel\n", "helper");
    pump (300);
    assert_cmpint (Fakes.count ("Reboot true"), CompareOperator.EQ, 0);

    write_mode ("intel");
    until (() => mode_button (graphics, "Intel").active, "saved");
    mode_button (graphics, "Hybrid").active = true;
    assert_true ("sleep when idle" in mode_dialog ().secondary_text);
    answer (2);
    until (() => Fakes.count ("Reboot true") == 1, "restart");
    assert_true ("set hybrid" in pkexec_log ());

    fake_pkexec (1);
    write_mode ("hybrid");
    until (() => mode_button (graphics, "Hybrid").active, "saved");
    mode_button (graphics, "NVIDIA").active = true;
    answer (2);
    until (() => has_text (graphics, "The graphics mode could not be changed."), "failure note");
    assert_cmpint (Fakes.count ("Reboot true"), CompareOperator.EQ, 1);
}

private uint subscription;

private uint open_dialog (uint type) {
    uint failed = 2;
    client.call.begin (
        "com.oculusdesktop.wingpanel.session.EndSessionDialog",
        "/com/oculusdesktop/wingpanel/session/EndSessionDialog",
        "com.oculusdesktop.wingpanel.session.EndSessionDialog", "Open",
        new Variant ("(uuu@ao)", type, 0, 0, new Variant.objv ({})), null, DBusCallFlags.NONE, -1, null,
        (o, res) => {
            try {
                client.call.end (res);
                failed = 0;
            } catch (Error e) {
                failed = 1;
            }
        }
    );
    until (() => failed != 2, "Open");
    return failed;
}

private QuickSettings.EndSessionDialog end_dialog () {
    until (() => toplevel_of_type (typeof (QuickSettings.EndSessionDialog)) != null, "end session dialog");
    return (QuickSettings.EndSessionDialog) toplevel_of_type (typeof (QuickSettings.EndSessionDialog));
}

private void test_end_session_dialog () {
    string[] signals = {};
    subscription = client.signal_subscribe (null, "com.oculusdesktop.wingpanel.session.EndSessionDialog", null, null,
        null, DBusSignalFlags.NONE, (c, sender, path, iface, name, parameters) => signals += name);

    assert_cmpuint (open_dialog (3), CompareOperator.EQ, 1); // hibernate and suspend are not offered
    assert_null (toplevel_of_type (typeof (QuickSettings.EndSessionDialog)));

    assert_cmpuint (open_dialog (0), CompareOperator.EQ, 0);
    var dialog = end_dialog ();
    assert_cmpint (dialog.dialog_type, CompareOperator.EQ, QuickSettings.EndSessionDialogType.LOGOUT);
    assert_cmpstr (dialog.primary_text, CompareOperator.EQ, "Are you sure you want to Log Out?");
    assert_cmpuint (open_dialog (0), CompareOperator.EQ, 0); // the same question stays
    assert_true (end_dialog () == dialog);
    button_with_label (dialog, "Log Out").clicked ();
    until (() => "ConfirmedLogout" in signals && "Closed" in signals, "logout confirmed");
    assert_null (toplevel_of_type (typeof (QuickSettings.EndSessionDialog)));

    signals = {};
    assert_cmpuint (open_dialog (0), CompareOperator.EQ, 0);
    end_dialog ();
    assert_cmpuint (open_dialog (1), CompareOperator.EQ, 0); // another question replaces it
    until (() => end_dialog ().dialog_type == SHUTDOWN, "shut down dialog");
    button_with_label (end_dialog (), "Cancel").clicked ();
    until (() => "Canceled" in signals, "cancelled");
    assert_cmpint (Fakes.count ("PowerOffWithFlags 1"), CompareOperator.EQ, 0);

    signals = {};
    open_dialog (1);
    var keys = end_dialog ().observe_controllers ();
    var shut_down = end_dialog ();
    for (uint i = 0; i < keys.get_n_items (); i++) {
        var key = keys.get_item (i) as Gtk.EventControllerKey;
        if (key != null) {
            Signal.emit_by_name (key, "key-released", Gdk.Key.Escape, 0, 0);
        }
    }
    until (() => "Canceled" in signals && !shut_down.visible, "escape");

    open_dialog (1);
    button_with_label (end_dialog (), "Shut Down").clicked ();
    until (() => Fakes.count ("PowerOffWithFlags 1") == 1, "power off");

    // The panel's own button asks with a restart choice
    var session = child_of_type<QuickSettings.SessionBox> (panel);
    open_popover ();
    button_with_tooltip (session, "Shut Down…").clicked ();
    until (() => !popover.get_mapped (), "popover to close");
    assert_cmpint (end_dialog ().dialog_type, CompareOperator.EQ, QuickSettings.EndSessionDialogType.RESTART);
    button_with_label (end_dialog (), "Restart").clicked ();
    until (() => Fakes.count ("RebootWithFlags 2") == 1, "reboot");
}

private void test_greeter () {
    var greeter = new QuickSettings.PopoverWidget (GREETER);
    var greeter_window = new Gtk.Window () { child = new Gtk.Popover () };
    var session = child_of_type<QuickSettings.SessionBox> (greeter);
    assert_null (button_with_tooltip (session, "System Settings…"));
    assert_null (button_with_icon (session, "system-lock-screen-symbolic"));
    assert_nonnull (button_with_tooltip (session, "Suspend"));
    assert_null (tile (greeter, "Dark Mode"));
    assert_nonnull (tile (greeter, "Screen Reader"));
    assert_null (child_of_type<QuickSettings.GraphicsMode> (greeter));
    assert_null (child_of_type<QuickSettings.AvatarButton> (greeter));
    bool done = false;
    greeter.update_user_tooltip.begin (() => done = true);
    until (() => done, "greeter tooltip");
    greeter_window.destroy ();
}

private void set_up (void* fixture) {
    panel = indicator.get_widget ();
    popover.child = panel;
    until (() => tile (panel, "Rotation Lock") != null, "rotation lock");
}

private void restore_account () {
    Fakes.account.real_name = "Test Person";
    Fakes.account.icon_file = "";
    Fakes.account.locked = false;
    try {
        Fakes.account_changed ("RealName", new Variant.string ("Test Person"));
        Fakes.account_changed ("IconFile", new Variant.string (""));
        Fakes.account_changed ("Locked", new Variant.boolean (false));
    } catch (Error e) {
        error (e.message);
    }
    var list = child_of_type<QuickSettings.UserList> (panel);
    until (() => has_text (list, "Test Person"), "the old name");
    Fakes.guest_session.state = "online";
}

private void reset_settings () {
    string[] keys = {
        "org.gnome.settings-daemon.plugins.media-keys", "screensaver",
        "org.gnome.desktop.a11y.applications", "screen-keyboard-enabled",
        "org.gnome.desktop.a11y.applications", "screen-reader-enabled",
        "io.elementary.settings-daemon.prefers-color-scheme", "color-scheme",
        "org.gnome.settings-daemon.peripherals.touchscreen", "orientation-lock",
        "org.gnome.desktop.interface", "text-scaling-factor"
    };
    for (int i = 0; i < keys.length; i += 2) {
        new Settings (keys[i]).reset (keys[i + 1]);
    }
    /* Only written when it has to be: the panel takes the accessibility tiles away on any change that finds them
     * already shown */
    var own = new Settings ("io.elementary.desktop.quick-settings");
    if (!own.get_boolean ("show-a11y")) {
        own.set_boolean ("show-a11y", true);
    }
}

private void tear_down (void* fixture) {
    if (subscription != 0) {
        client.signal_unsubscribe (subscription);
        subscription = 0;
    }
    var dialog = toplevel_of_type (typeof (QuickSettings.EndSessionDialog));
    if (dialog != null) {
        dialog.close ();
    }
    popover.popdown ();
    indicator.closed ();
    reset_settings ();
    restore_account ();
    FileUtils.unlink (QuickSettings.GraphicsMode.status_path);
    FileUtils.unlink (Path.build_filename (tmp, "pkexec.log"));
    FileUtils.unlink (Path.build_filename (tmp, "opened"));
    pump (400); // the panel catches up with all of that
    Fakes.mutex.lock ();
    Fakes.calls.length = 0;
    Fakes.mutex.unlock ();
}

private void remove_tree (string path) {
    if (FileUtils.test (path, FileTest.IS_DIR) && !FileUtils.test (path, FileTest.IS_SYMLINK)) {
        try {
            var dir = Dir.open (path);
            unowned string? name;
            while ((name = dir.read_name ()) != null) {
                remove_tree (Path.build_filename (path, name));
            }
        } catch (Error e) {
            error (e.message);
        }
    }

    FileUtils.remove (path);
}

int main (string[] args) {
    try {
        tmp = DirUtils.make_tmp ("quick-settings-XXXXXX");
    } catch (Error e) {
        error (e.message);
    }

    // Folders of the tests' own, a program of theirs that takes settings:// links, and a fake pkexec
    Environment.set_variable ("XDG_DATA_HOME", tmp + "/data", true);
    Environment.set_variable ("XDG_CONFIG_HOME", tmp + "/config", true);
    Environment.set_variable ("PATH", tmp + ":" + Environment.get_variable ("PATH"), true);
    try {
        DirUtils.create_with_parents (tmp + "/data/applications", 0700);
        DirUtils.create_with_parents (tmp + "/config", 0700);
        FileUtils.set_contents (tmp + "/data/applications/opener.desktop",
            "[Desktop Entry]\nType=Application\nName=Opener\nMimeType=x-scheme-handler/settings;\n"
            + "Exec=sh -c 'echo \"$1\" >> %s/opened' sh %%u\n".printf (tmp));
        FileUtils.set_contents (tmp + "/config/mimeapps.list",
            "[Default Applications]\nx-scheme-handler/settings=opener.desktop\n");
    } catch (Error e) {
        error (e.message);
    }
    QuickSettings.GraphicsMode.status_path = tmp + "/gpu-mode.json";

    if (!test_setup (ref args)) {
        return 77;
    }

    client = bus;
    Fakes.start ();

    app = new Gtk.Application ("com.oculusdesktop.QuickSettingsTest", NON_UNIQUE);
    try {
        app.register ();
    } catch (Error e) {
        error (e.message);
    }
    Application.set_default (app);
    Granite.init ();

    var anchor = new Gtk.Button ();
    var entry = new Gtk.Entry ();
    var box = new Gtk.Box (HORIZONTAL, 0);
    box.append (anchor);
    box.append (entry);
    window = new Gtk.Window () { child = box, application = app };
    popover = new Gtk.Popover ();
    popover.set_parent (anchor);
    window.present ();
    entry.grab_focus ();

    indicator = get_indicator (Module.open (null, LAZY), SESSION);
    until (() => {
        try {
            var reply = bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                "NameHasOwner", new Variant ("(s)", "com.oculusdesktop.wingpanel.session.EndSessionDialog"),
                null, DBusCallFlags.NONE, -1);
            return reply.get_child_value (0).get_boolean ();
        } catch (Error e) {
            return false;
        }
    }, "dialog service");

    var suite = new TestSuite ("panel");
    // First, and without the fixture: it looks at the indicator before the popover has been made
    suite.add (new TestCase ("popover", (fixture) => {}, (fixture) => test_display_and_popover (), tear_down));
    suite.add (new TestCase ("user-list", set_up, (fixture) => test_user_list (), tear_down));
    suite.add (new TestCase ("avatar", set_up, (fixture) => test_avatar_and_tooltip (), tear_down));
    suite.add (new TestCase ("log-out", set_up, (fixture) => test_log_out (), tear_down));
    suite.add (new TestCase ("session-buttons", set_up, (fixture) => test_session_buttons (), tear_down));
    suite.add (new TestCase ("settings-links", set_up, (fixture) => test_settings_links (), tear_down));
    suite.add (new TestCase ("settings", set_up, (fixture) => test_settings_bindings (), tear_down));
    suite.add (new TestCase ("text-scale", set_up, (fixture) => test_text_scale (), tear_down));
    suite.add (new TestCase ("prevent-sleep", set_up, (fixture) => test_prevent_sleep (), tear_down));
    suite.add (new TestCase ("end-session", set_up, (fixture) => test_end_session_dialog (), tear_down));
    suite.add (new TestCase ("account-changes", set_up, (fixture) => test_account_changes (), tear_down));
    suite.add (new TestCase ("guest", set_up, (fixture) => test_guest_row (), tear_down));
    suite.add (new TestCase ("greeter", set_up, (fixture) => test_greeter (), tear_down));
    var graphics = new TestSuite ("graphics");
    graphics.add (new TestCase ("status", set_up, (fixture) => test_graphics_status (), tear_down));
    graphics.add (new TestCase ("switching", set_up, (fixture) => test_graphics_switching (), tear_down));
    suite.add_suite ((owned) graphics);
    TestSuite.get_root ().add_suite ((owned) suite);
    var status = Test.run ();
    popover.unparent ();
    window.destroy ();
    stop_bus ();
    remove_tree (tmp);
    return status;
}
