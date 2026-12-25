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
    change ("Managed", true);
    wait_for (() => !toggle.sensitive);
    assert_cmpstr (toggle.tooltip_text, CompareOperator.EQ, "Managed by your parent");
    change ("Managed", false);
    wait_for (() => toggle.sensitive);
}

private void test_never_turned_on () {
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

int main (string[] args) {
    if (!test_setup (ref args)) {
        return 77;
    }

    fake = new FakeTailscale ();
    try {
        bus.register_object (PATH, fake);
    } catch (Error e) {
        error (e.message);
    }
    own_name ("com.oculusdesktop.tailscale");

    toggle = new QuickSettings.TailscaleToggle ();
    var window = show (toggle);

    Test.add_func ("/tailscale/switching", test_switching);
    Test.add_func ("/tailscale/exit-node", test_exit_node);
    Test.add_func ("/tailscale/managed", test_managed);
    Test.add_func ("/tailscale/never-turned-on", test_never_turned_on);
    var status = Test.run ();
    window.destroy ();
    return status;
}
