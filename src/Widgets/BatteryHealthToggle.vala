/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 Oculus Desktop
 */

/**
 * Battery health mode: limits how far the battery charges. It uses UPower's charge threshold, which works on
 * hardware with numeric thresholds and on hardware that only has a firmware charge mode. The toggle hides itself
 * when no battery supports it, and follows changes made elsewhere (System Settings, firmware).
 */
public class QuickSettings.BatteryHealthToggle : SettingsToggle {
    private const string UPOWER_NAME = "org.freedesktop.UPower";
    private const string UPOWER_PATH = "/org/freedesktop/UPower";
    private const uint32 DEVICE_TYPE_BATTERY = 2;

    // Kept, or no DeviceAdded would ever arrive
    private UPower? upower;
    private GenericArray<UPowerDevice> batteries = new GenericArray<UPowerDevice> ();
    private bool syncing = false;

    public BatteryHealthToggle () {
        Object (
            label: _("Battery Health")
        );
    }

    construct {
        icon_name = "battery-level-80-symbolic";
        settings_uri = "settings://power";
        tooltip_text = _("Limits how far the battery charges to help it last longer. It may stop short of 100%.");
        visible = false;

        notify["active"].connect (on_active_changed);

        setup.begin ();
    }

    private async void setup () {
        try {
            upower = yield Bus.get_proxy (SYSTEM, UPOWER_NAME, UPOWER_PATH);

            foreach (unowned var path in upower.enumerate_devices ()) {
                yield add_device (path);
            }

            upower.device_added.connect ((path) => add_device.begin (path));
        } catch (Error e) {
            info ("UPower isn't available, so no battery health toggle: %s", e.message);
        }
    }

    private async void add_device (string path) {
        try {
            UPowerDevice device = yield Bus.get_proxy (SYSTEM, UPOWER_NAME, path, GET_INVALIDATED_PROPERTIES);

            if (device.device_type != DEVICE_TYPE_BATTERY || !device.power_supply || !device.charge_threshold_supported) {
                return;
            }

            device.g_properties_changed.connect (sync);
            batteries.add (device);
            sync ();
        } catch (Error e) {
            debug ("Couldn't inspect %s: %s", path, e.message);
        }
    }

    // Reflect every supported battery; show the toggle only once there is one
    private void sync () {
        visible = batteries.length > 0;

        bool all_enabled = batteries.length > 0;
        for (int i = 0; i < batteries.length; i++) {
            all_enabled = all_enabled && batteries[i].charge_threshold_enabled;
        }

        syncing = true;
        active = all_enabled;
        syncing = false;
    }

    private void on_active_changed () {
        if (syncing || batteries.length == 0) {
            return;
        }

        apply.begin (active);
    }

    private async void apply (bool enabled) {
        sensitive = false;

        try {
            for (int i = 0; i < batteries.length; i++) {
                yield batteries[i].enable_charge_threshold (enabled);
            }
        } catch (Error e) {
            warning ("Couldn't change battery health mode: %s", e.message);
        }

        sensitive = true;
        // Whatever happened, show what the hardware really did
        sync ();
    }
}
