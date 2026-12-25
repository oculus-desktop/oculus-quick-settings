/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The Cast tile against a fake audio sharing service */

private const string PATH = "/com/oculusdesktop/AudioNetwork1";
private const string IFACE = "com.oculusdesktop.AudioNetwork1";

[DBus (name = "com.oculusdesktop.AudioNetwork1")]
public class FakeAudioNetwork : Object {
    public string cast_devices { get; set; default = "[]"; }
    public string cast_state { get; set; default = "{}"; }

    private string[] log = {};

    [DBus (visible = false)]
    public string[] calls () {
        return log;
    }

    public void start_cast (string id, string what) throws Error { log += "StartCast %s %s".printf (id, what); }
    public void stop_cast () throws Error { log += "StopCast"; }
}

private FakeAudioNetwork fake;
private QuickSettings.CastToggle toggle;

private void set_state (string state) {
    fake.cast_state = state;
    emit_changed (PATH, IFACE, "CastState", state);
}

private Gtk.Widget? find_popover () {
    for (var child = toggle.get_first_child (); child != null; child = child.get_next_sibling ()) {
        if (child is Gtk.Popover) {
            return child;
        }
    }

    return null;
}

private Gtk.Button[] buttons (Gtk.Widget widget) {
    Gtk.Button[] found = {};
    if (widget is Gtk.Button) {
        found += (Gtk.Button) widget;
    }

    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        foreach (var button in buttons (child)) {
            found += button;
        }
    }

    return found;
}

private void test_hidden_without_devices () {
    settle ();
    assert_false (toggle.visible);

    var devices = """[{"id": "tv1", "name": "Living Room TV"}]""";
    fake.cast_devices = devices;
    emit_changed (PATH, IFACE, "CastDevices", devices);
    wait_for (() => toggle.visible);
    assert_false (toggle.active);
}

private void test_choosing_a_device () {
    toggle.active = true;
    /* Nothing is cast until a device is chosen */
    assert_false (toggle.active);
    var popover = find_popover ();
    assert_nonnull (popover);
    var choices = buttons (popover);
    assert_cmpint (choices.length, CompareOperator.EQ, 2);
    assert_cmpstr (choices[0].label, CompareOperator.EQ, "Sound");
    assert_cmpstr (choices[1].label, CompareOperator.EQ, "Screen");

    choices[1].clicked ();
    wait_for (() => fake.calls ().length == 1);
    assert_cmpstr (fake.calls ()[0], CompareOperator.EQ, "StartCast tv1 screen");
}

private void test_casting_and_stopping () {
    set_state ("""{"state": "playing", "name": "Living Room TV", "track": {"title": "Song", "artist": "Band"}}""");
    wait_for (() => toggle.active);
    assert_cmpstr (toggle.tooltip_text, CompareOperator.EQ, "Casting to Living Room TV: Song, Band. Turn off to stop.");

    set_state ("""{"state": "playing", "name": "Living Room TV"}""");
    wait_for (() => toggle.tooltip_text == "Casting to Living Room TV. Turn off to stop.");
    settle ();
    assert_cmpint (fake.calls ().length, CompareOperator.EQ, 1);

    toggle.active = false;
    wait_for (() => fake.calls ().length == 2);
    assert_cmpstr (fake.calls ()[1], CompareOperator.EQ, "StopCast");
}

private void test_failure_is_shown () {
    set_state ("""{"error": "The TV refused the connection"}""");
    wait_for (() => toggle.tooltip_text == "The TV refused the connection");
    assert_false (toggle.active);
    assert_true (toggle.visible);
}

int main (string[] args) {
    if (!test_setup (ref args)) {
        return 77;
    }

    fake = new FakeAudioNetwork ();
    try {
        bus.register_object (PATH, fake);
    } catch (Error e) {
        error (e.message);
    }
    own_name ("com.oculusdesktop.AudioNetwork1");

    /* Opening a popover on a display without a window manager makes GTK complain about its focus handling */
    Test.log_set_fatal_handler ((domain, level, message) => !message.contains ("gtk_widget_is_ancestor"));

    toggle = new QuickSettings.CastToggle ();
    var window = show (toggle);

    Test.add_func ("/cast/hidden-without-devices", test_hidden_without_devices);
    Test.add_func ("/cast/choosing", test_choosing_a_device);
    Test.add_func ("/cast/casting-and-stopping", test_casting_and_stopping);
    Test.add_func ("/cast/failure", test_failure_is_shown);
    var status = Test.run ();
    window.destroy ();
    return status;
}
