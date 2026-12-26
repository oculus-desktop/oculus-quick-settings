/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The screen sharing indicator against a fake Gala */

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

private delegate bool Check ();

[DBus (name = "com.oculusdesktop.gala.RemoteAccess")]
public class FakeRemoteAccess : Object {
    [DBus (visible = false)]
    public bool sharing = true;
    [DBus (visible = false)]
    public int stops = 0;

    public signal void active_changed (bool active);

    public bool get_active () throws Error {
        return sharing;
    }

    public void stop_all () throws Error {
        stops++;
        sharing = false;
        active_changed (false);
    }
}

private void wait_for (Check check) {
    var deadline = get_monotonic_time () + 10 * TimeSpan.SECOND;
    while (!check ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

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

int main (string[] args) {
    Test.init (ref args);
    start_bus ();
    if (!Gtk.init_check ()) {
        return 77;
    }

    Test.add_func ("/screen-sharing/indicator", () => {
        var module = Module.open (null, LAZY);
        assert_null (get_indicator (module, GREETER));
        var indicator = get_indicator (module, SESSION);
        assert_cmpstr (indicator.code_name, CompareOperator.EQ, "screen-sharing");
        assert_false (indicator.visible);
        var icon = (Gtk.Image) indicator.get_display_widget ();
        assert_cmpstr (icon.icon_name, CompareOperator.EQ, "screen-shared-symbolic");
        assert_true (indicator.get_display_widget () == icon);

        var popover = (Gtk.Box) indicator.get_widget ();
        assert_true (indicator.get_widget () == popover);
        var stop = (Gtk.Button) popover.get_last_child ();
        stop.clicked (); // nothing to stop yet
        indicator.opened ();
        indicator.closed ();

        int closes = 0;
        indicator.close.connect (() => closes++);

        var fake = new FakeRemoteAccess ();
        uint name = 0;
        try {
            var bus = Bus.get_sync (BusType.SESSION);
            bus.register_object ("/com/oculusdesktop/gala/RemoteAccess", fake);
        } catch (Error e) {
            error (e.message);
        }
        name = Bus.own_name (SESSION, "com.oculusdesktop.gala", NONE);

        wait_for (() => indicator.visible);
        stop.clicked ();
        wait_for (() => !indicator.visible && closes == 1);
        assert_cmpint (fake.stops, CompareOperator.EQ, 1);

        fake.active_changed (true);
        wait_for (() => indicator.visible);

        // Gala going away hides it
        Bus.unown_name (name);
        wait_for (() => !indicator.visible);
    });

    var status = Test.run ();
    private_bus.stop (); // not down(), which waits for the shared connection to go
    return status;
}
