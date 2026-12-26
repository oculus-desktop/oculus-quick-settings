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

/* What a case needs before it can cast: a device on the network */
private void find_a_device () {
    var devices = """[{"id": "tv1", "name": "Living Room TV"}]""";
    fake.cast_devices = devices;
    emit_changed (PATH, IFACE, "CastDevices", devices);
    wait_for (() => toggle.visible);
}

private void choose_the_screen () {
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

private void test_choosing_a_device () {
    find_a_device ();
    choose_the_screen ();
}

private void test_casting_and_stopping () {
    find_a_device ();
    choose_the_screen ();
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
    find_a_device ();
    set_state ("""{"error": "The TV refused the connection"}""");
    wait_for (() => toggle.tooltip_text == "The TV refused the connection");
    assert_false (toggle.active);
    assert_true (toggle.visible);
}

private uint registration;
private Gtk.Window window;

private void set_up (void* fixture) {
    fake = new FakeAudioNetwork ();
    try {
        registration = bus.register_object (PATH, fake);
    } catch (Error e) {
        error (e.message);
    }
    own_name ("com.oculusdesktop.AudioNetwork1");
    toggle = new QuickSettings.CastToggle ();
    window = show (toggle);
}

private void tear_down (void* fixture) {
    window.destroy ();
    toggle = null;
    release_name ("com.oculusdesktop.AudioNetwork1");
    assert_true (bus.unregister_object (registration));
    /* Let what was still on its way arrive before the next case */
    settle ();
}

int main (string[] args) {
    if (!test_setup (ref args)) {
        return 77;
    }

    /* Opening a popover on a display without a window manager makes GTK complain about its focus handling */
    Test.log_set_fatal_handler ((domain, level, message) => !message.contains ("gtk_widget_is_ancestor"));

    var suite = new TestSuite ("cast");
    suite.add (new TestCase ("hidden-without-devices", set_up, (fixture) => test_hidden_without_devices (), tear_down));
    suite.add (new TestCase ("choosing", set_up, (fixture) => test_choosing_a_device (), tear_down));
    suite.add (new TestCase ("casting-and-stopping", set_up, (fixture) => test_casting_and_stopping (), tear_down));
    suite.add (new TestCase ("failure", set_up, (fixture) => test_failure_is_shown (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    var status = Test.run ();
    stop_bus ();
    return status;
}
