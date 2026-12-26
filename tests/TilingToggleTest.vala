/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The Auto-Tiling tile against a fake Gala */

[DBus (name = "com.oculusdesktop.gala.Tiling")]
public class FakeGala : Object {
    public bool enabled { get; private set; default = true; }

    private string[] log = {};

    [DBus (visible = false)]
    public string[] requests () {
        return log;
    }

    public signal void changed (bool enabled);

    [DBus (name = "SetEnabled")]
    public void request_enabled (bool value) throws Error {
        log += value.to_string ();
        report (value);
    }

    [DBus (visible = false)]
    public void report (bool value) {
        enabled = value;
        changed (value);
    }
}

private FakeGala fake;
private QuickSettings.TilingToggle toggle;

private void test_follows_gala () {
    wait_for (() => toggle.visible);
    assert_true (toggle.active);

    /* A change of workspace or the keyboard shortcut */
    fake.report (false);
    wait_for (() => !toggle.active);
    settle ();
    assert_cmpint (fake.requests ().length, CompareOperator.EQ, 0);
}

private void test_switching () {
    wait_for (() => toggle.visible);
    fake.report (false);
    wait_for (() => !toggle.active);
    toggle.active = true;
    wait_for (() => fake.requests ().length == 1);
    settle ();
    assert_cmpstr (fake.requests ()[0], CompareOperator.EQ, "true");
    assert_true (fake.enabled);
    assert_true (toggle.active);
}

private void test_gala_goes_away () {
    wait_for (() => toggle.visible && toggle.active);
    try {
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ReleaseName",
            new Variant ("(s)", "com.oculusdesktop.gala.Tiling"), null, DBusCallFlags.NONE, -1);
    } catch (Error e) {
        error (e.message);
    }
    wait_for (() => !toggle.visible);
    assert_false (toggle.active);
}

private uint registration;
private Gtk.Window window;

private void set_up (void* fixture) {
    fake = new FakeGala ();
    try {
        registration = bus.register_object ("/com/oculusdesktop/gala/Tiling", fake);
    } catch (Error e) {
        error (e.message);
    }
    own_name ("com.oculusdesktop.gala.Tiling");
    toggle = new QuickSettings.TilingToggle ();
    window = show (toggle);
}

private void tear_down (void* fixture) {
    window.destroy ();
    toggle = null;
    release_name ("com.oculusdesktop.gala.Tiling");
    assert_true (bus.unregister_object (registration));
    /* Let what was still on its way arrive before the next case */
    settle ();
}

int main (string[] args) {
    if (!test_setup (ref args)) {
        return 77;
    }

    var suite = new TestSuite ("tiling");
    suite.add (new TestCase ("follows-gala", set_up, (fixture) => test_follows_gala (), tear_down));
    suite.add (new TestCase ("switching", set_up, (fixture) => test_switching (), tear_down));
    suite.add (new TestCase ("gala-gone", set_up, (fixture) => test_gala_goes_away (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    var status = Test.run ();
    stop_bus ();
    return status;
}
