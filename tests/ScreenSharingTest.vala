/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The screen sharing indicator against a fake Gala */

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
        assert (get_monotonic_time () < deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

int main (string[] args) {
    Test.init (ref args);
    if (!Gtk.init_check ()) {
        return 77;
    }

    Test.add_func ("/screen-sharing/indicator", () => {
        var module = Module.open (null, LAZY);
        assert (get_indicator (module, GREETER) == null);
        var indicator = get_indicator (module, SESSION);
        assert (indicator.code_name == "screen-sharing");
        assert (!indicator.visible);
        var icon = (Gtk.Image) indicator.get_display_widget ();
        assert (icon.icon_name == "screen-shared-symbolic");
        assert (indicator.get_display_widget () == icon);

        var popover = (Gtk.Box) indicator.get_widget ();
        assert (indicator.get_widget () == popover);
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
        assert (fake.stops == 1);

        fake.active_changed (true);
        wait_for (() => indicator.visible);

        // Gala going away hides it
        Bus.unown_name (name);
        wait_for (() => !indicator.visible);
    });

    return Test.run ();
}
