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
    toggle.active = true;
    wait_for (() => fake.requests ().length == 1);
    settle ();
    assert_cmpstr (fake.requests ()[0], CompareOperator.EQ, "true");
    assert_true (fake.enabled);
    assert_true (toggle.active);
}

private void test_gala_goes_away () {
    try {
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ReleaseName",
            new Variant ("(s)", "com.oculusdesktop.gala.Tiling"), null, DBusCallFlags.NONE, -1);
    } catch (Error e) {
        error (e.message);
    }
    wait_for (() => !toggle.visible);
    assert_false (toggle.active);
}

int main (string[] args) {
    if (!test_setup (ref args)) {
        return 77;
    }

    fake = new FakeGala ();
    try {
        bus.register_object ("/com/oculusdesktop/gala/Tiling", fake);
    } catch (Error e) {
        error (e.message);
    }
    own_name ("com.oculusdesktop.gala.Tiling");

    toggle = new QuickSettings.TilingToggle ();
    var window = show (toggle);

    Test.add_func ("/tiling/follows-gala", test_follows_gala);
    Test.add_func ("/tiling/switching", test_switching);
    Test.add_func ("/tiling/gala-gone", test_gala_goes_away);
    var status = Test.run ();
    window.destroy ();
    return status;
}
