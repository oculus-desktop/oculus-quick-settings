/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The Tailscale tile against a fake oculus-tailscale service */

private const string PATH = "/com/oculusdesktop/Tailscale1";
private const string IFACE = "com.oculusdesktop.Tailscale1";

[DBus (name = "com.oculusdesktop.Tailscale1")]
public class FakeTailscale : Object {
    public string state { get; set; default = "Stopped"; }
    public string exit_node { get; set; default = ""; }
    public bool exit_node_paused { get; set; default = false; }
    public bool managed { get; set; default = false; }

    private string[] log = {};

    [DBus (visible = false)]
    public string[] calls () {
        return log;
    }

    public void up () throws Error { log += "Up"; }
    public void down () throws Error { log += "Down"; }
}

private FakeTailscale fake;
private QuickSettings.TailscaleToggle toggle;

private void change (string property, Variant value) {
    emit_changed (PATH, IFACE, property, value);
}

private void test_switching () {
    wait_for (() => toggle.visible);
    assert_false (toggle.active);
    assert_true (toggle.sensitive);
    assert_cmpstr (toggle.icon_name, CompareOperator.EQ, "com.oculusdesktop.tailscale-disconnected-symbolic");

    toggle.active = true;
    wait_for (() => fake.calls ().length == 1);
    assert_cmpstr (fake.calls ()[0], CompareOperator.EQ, "Up");

    change ("State", "Running");
    wait_for (() => toggle.icon_name == "com.oculusdesktop.tailscale-symbolic");
    assert_true (toggle.active);
    settle ();
    assert_cmpint (fake.calls ().length, CompareOperator.EQ, 1);

    toggle.active = false;
    wait_for (() => fake.calls ().length == 2);
    assert_cmpstr (fake.calls ()[1], CompareOperator.EQ, "Down");
}

private void test_exit_node () {
    wait_for (() => toggle.visible);
    change ("State", "Running");
    change ("ExitNode", "100.0.0.2");
    wait_for (() => toggle.icon_name == "com.oculusdesktop.tailscale-exit-node-symbolic");
    assert_cmpstr (toggle.tooltip_text, CompareOperator.EQ, "Connected, using an exit node");

    change ("ExitNode", "");
    change ("ExitNodePaused", true);
    wait_for (() => toggle.icon_name == "com.oculusdesktop.tailscale-paused-symbolic");
    assert_true (toggle.tooltip_text.has_prefix ("Connected, exit node paused"));
    change ("ExitNodePaused", false);
}

private void test_managed () {
    wait_for (() => toggle.visible);
    change ("Managed", true);
    wait_for (() => !toggle.sensitive);
    assert_cmpstr (toggle.tooltip_text, CompareOperator.EQ, "Managed by your parent");
    change ("Managed", false);
    wait_for (() => toggle.sensitive);
}

private void test_never_turned_on () {
    wait_for (() => toggle.visible);
    change ("State", "NeedsLogin");
    wait_for (() => toggle.tooltip_text == "Sign in to Tailscale in Network settings");
    assert_true (toggle.visible);
    assert_false (toggle.active);

    change ("State", "Disabled");
    wait_for (() => !toggle.visible);
    change ("State", "Unavailable");
    settle ();
    assert_false (toggle.visible);
}

private uint registration;
private Gtk.Window window;

private void set_up (void* fixture) {
    fake = new FakeTailscale ();
    try {
        registration = bus.register_object (PATH, fake);
    } catch (Error e) {
        error (e.message);
    }
    own_name ("com.oculusdesktop.tailscale");
    toggle = new QuickSettings.TailscaleToggle ();
    window = show (toggle);
}

private void tear_down (void* fixture) {
    window.destroy ();
    toggle = null;
    release_name ("com.oculusdesktop.tailscale");
    assert_true (bus.unregister_object (registration));
    /* Let what was still on its way arrive before the next case */
    settle ();
}

int main (string[] args) {
    if (!test_setup (ref args)) {
        return 77;
    }

    var suite = new TestSuite ("tailscale");
    suite.add (new TestCase ("switching", set_up, (fixture) => test_switching (), tear_down));
    suite.add (new TestCase ("exit-node", set_up, (fixture) => test_exit_node (), tear_down));
    suite.add (new TestCase ("managed", set_up, (fixture) => test_managed (), tear_down));
    suite.add (new TestCase ("never-turned-on", set_up, (fixture) => test_never_turned_on (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    var status = Test.run ();
    stop_bus ();
    return status;
}
