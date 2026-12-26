/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The Battery Health tile against a fake UPower */

[DBus (name = "org.freedesktop.UPower")]
public class FakeUPower : Object {
    private ObjectPath[] devices = {};

    public signal void device_added (ObjectPath path);

    [DBus (visible = false)]
    public void add (ObjectPath path) {
        devices += path;
    }

    public ObjectPath[] enumerate_devices () throws Error {
        return devices;
    }
}

[DBus (name = "org.freedesktop.UPower.Device")]
public class FakeDevice : Object {
    [DBus (name = "Type")]
    public uint32 device_type { get; set; default = 2; }
    public bool power_supply { get; set; default = true; }
    public bool charge_threshold_supported { get; set; default = true; }
    public bool charge_threshold_enabled { get; set; default = false; }

    [DBus (visible = false)]
    public string path;
    [DBus (visible = false)]
    public bool refuse = false;
    [DBus (visible = false)]
    public int requests = 0;

    public void enable_charge_threshold (bool enabled) throws Error {
        requests++;
        if (refuse) {
            throw new IOError.PERMISSION_DENIED ("not allowed");
        }

        report (enabled);
    }

    [DBus (visible = false)]
    public void report (bool enabled) {
        charge_threshold_enabled = enabled;
        emit_changed (path, "org.freedesktop.UPower.Device", "ChargeThresholdEnabled", enabled);
    }
}

private FakeUPower upower;
private FakeDevice mains;
private FakeDevice battery;
private FakeDevice second;
private QuickSettings.BatteryHealthToggle toggle;

/* The tile asks UPower for its devices with a blocking call, so the fake answers from a thread of its own */
private MainContext service_context;

private void export_object (string path, Object object) {
    var source = new IdleSource ();
    source.set_callback (() => {
        try {
            if (object is FakeUPower) {
                registrations += bus.register_object (path, (FakeUPower) object);
            } else {
                registrations += bus.register_object (path, (FakeDevice) object);
            }
        } catch (Error e) {
            error (e.message);
        }
        AtomicInt.set (ref exported, 1);
        return Source.REMOVE;
    });
    AtomicInt.set (ref exported, 0);
    source.attach (service_context);
    while (AtomicInt.get (ref exported) == 0) {
        Thread.usleep (1000);
    }
}

private int exported;
private uint[] registrations;

private FakeDevice export (string name, uint32 type) {
    var device = new FakeDevice () { device_type = type };
    device.path = "/org/freedesktop/UPower/devices/" + name;
    export_object (device.path, device);
    return device;
}

private void plug_in (FakeDevice device) {
    upower.add (new ObjectPath (device.path));
    upower.device_added (new ObjectPath (device.path));
}

/* Batteries that appear after the tile is set up are picked up too */
private void test_shows_for_a_supported_battery () {
    settle ();
    assert_false (toggle.visible);

    plug_in (battery);
    wait_for (() => toggle.visible);
    assert_false (toggle.active);

    battery.report (true);
    wait_for (() => toggle.active);
    /* Only one of the two batteries is limited now */
    second.report (false);
    plug_in (second);
    wait_for (() => !toggle.active);

    battery.report (false);
    second.report (true);
    settle ();
}

/* Both batteries plugged in, only the second of them limited */
private void plug_in_both () {
    plug_in (battery);
    wait_for (() => toggle.visible);
    plug_in (second);
    settle ();
    assert_false (toggle.active);
}

private void test_switching () {
    plug_in_both ();
    toggle.active = true;
    wait_for (() => battery.charge_threshold_enabled && toggle.sensitive);
    assert_cmpint (battery.requests, CompareOperator.EQ, 1);
    assert_true (second.charge_threshold_enabled);
    /* Mains power is not a battery */
    assert_cmpint (mains.requests, CompareOperator.EQ, 0);

    /* A change made in System Settings shows here, without being written back */
    battery.report (false);
    wait_for (() => !toggle.active);
    settle ();
    assert_cmpint (battery.requests, CompareOperator.EQ, 1);
}

private void test_one_battery_without_the_limit () {
    plug_in_both ();
    battery.report (true);
    wait_for (() => toggle.active);

    /* On only when every battery is limited */
    second.report (false);
    wait_for (() => !toggle.active);

    toggle.active = true;
    wait_for (() => second.charge_threshold_enabled && toggle.sensitive && toggle.active);
}

private void test_refused_change () {
    plug_in_both ();
    battery.report (true);
    wait_for (() => toggle.active);
    battery.refuse = true;
    Test.expect_message ("com.oculusdesktop.quick-settings", LogLevelFlags.LEVEL_WARNING, "*battery health mode*");
    toggle.active = false;
    /* The tile goes back to what the hardware really does */
    wait_for (() => toggle.active && toggle.sensitive);
    Test.assert_expected_messages ();
    assert_true (battery.charge_threshold_enabled);
}

private Gtk.Window window;

private void set_up (void* fixture) {
    registrations = {};
    upower = new FakeUPower ();
    mains = export ("line_power_AC", 1);
    battery = export ("battery_BAT0", 2);
    upower.add (new ObjectPath (mains.path));
    second = export ("battery_BAT1", 2);
    second.charge_threshold_enabled = true;
    export_object ("/org/freedesktop/UPower", upower);
    own_name ("org.freedesktop.UPower");

    toggle = new QuickSettings.BatteryHealthToggle ();
    window = show (toggle);
}

private void tear_down (void* fixture) {
    window.destroy ();
    toggle = null;
    release_name ("org.freedesktop.UPower");
    foreach (var id in registrations) {
        assert_true (bus.unregister_object (id));
    }
    /* Let what was still on its way arrive before the next case */
    settle ();
}

int main (string[] args) {
    if (!test_setup (ref args)) {
        return 77;
    }

    service_context = new MainContext ();
    var service_loop = new MainLoop (service_context);
    var service = new Thread<void> ("upower", () => {
        service_context.push_thread_default ();
        service_loop.run ();
    });

    var suite = new TestSuite ("battery-health");
    suite.add (new TestCase ("shows", set_up, (fixture) => test_shows_for_a_supported_battery (), tear_down));
    suite.add (new TestCase ("switching", set_up, (fixture) => test_switching (), tear_down));
    suite.add (new TestCase ("second-battery", set_up, (fixture) => test_one_battery_without_the_limit (), tear_down));
    suite.add (new TestCase ("refused", set_up, (fixture) => test_refused_change (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    var status = Test.run ();
    service_loop.quit ();
    service.join ();
    stop_bus ();
    return status;
}
