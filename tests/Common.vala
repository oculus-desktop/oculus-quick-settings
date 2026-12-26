/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* Shared by the toggle tests: fake services on a private bus of each test program's own */

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

public delegate bool Condition ();
public delegate void Register (DBusConnection connection) throws Error;

public DBusConnection bus;
/* A session bus of the test's own, which stands in for the system bus too: the real ones are never used.
 * Its daemon is stopped once the tests are over */
TestDBus private_bus;

void start_bus () {
    var x11 = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    private_bus = new TestDBus (TestDBusFlags.NONE);
    private_bus.add_service_dir ("/usr/share/dbus-1/services"); // as any session bus has
    private_bus.up (); // which forgets the display
    if (x11 != null) {
        Environment.set_variable ("DISPLAY", x11, true);
    }
    if (wayland != null) {
        Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
    }
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", private_bus.get_bus_address (), true);
}


/* Not down(), which waits for connections that GTK and the code under test keep until the process ends */
public void stop_bus () {
    private_bus.stop ();
}

public void release_name (string name) {
    try {
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ReleaseName",
            new Variant ("(s)", name), null, DBusCallFlags.NONE, -1);
    } catch (Error e) {
        error (e.message);
    }
}

/* Returns false without a display, which the tests report as skipped */
public bool test_setup (ref unowned string[] args) {
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    start_bus ();
    if (!Gtk.init_check ()) {
        return false;
    }

    try {
        bus = Bus.get_sync (BusType.SESSION);
    } catch (Error e) {
        error (e.message);
    }
    bus.exit_on_close = false;
    return true;
}

public void own_name (string name) {
    try {
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
            new Variant ("(su)", name, 0), null, DBusCallFlags.NONE, -1);
    } catch (Error e) {
        error (e.message);
    }
}

public void emit_changed (string path, string iface, string property, Variant value) {
    var changed = new VariantBuilder (new VariantType ("a{sv}"));
    changed.add ("{sv}", property, value);
    try {
        bus.emit_signal (null, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
            new Variant ("(s@a{sv}@as)", iface, changed.end (), new Variant.strv ({})));
    } catch (Error e) {
        error (e.message);
    }
}

public void wait_for (Condition condition) {
    var deadline = get_monotonic_time () + 5 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

/* Let calls that should not happen arrive before asserting that they didn't */
public void settle () {
    var until = get_monotonic_time () + 200 * TimeSpan.MILLISECOND;
    wait_for (() => get_monotonic_time () > until);
}

public Gtk.Window show (Gtk.Widget toggle) {
    var box = new Gtk.FlowBox ();
    box.append (toggle);
    /* The tiles can't take the focus, and GTK needs a focused widget somewhere to open a popover without complaint */
    var entry = new Gtk.Entry ();
    box.append (entry);
    var window = new Gtk.Window () { child = box };
    window.present ();
    entry.grab_focus ();
    return window;
}
