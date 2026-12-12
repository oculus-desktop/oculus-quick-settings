/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 Oculus Desktop
 */

[DBus (name = "org.freedesktop.UPower")]
private interface QuickSettings.UPower : DBusProxy {
    public abstract ObjectPath[] enumerate_devices () throws Error;
    public signal void device_added (ObjectPath device_path);
}

[DBus (name = "org.freedesktop.UPower.Device")]
private interface QuickSettings.UPowerDevice : DBusProxy {
    [DBus (name = "Type")]
    public abstract uint32 device_type { owned get; }
    public abstract bool power_supply { owned get; }
    public abstract bool charge_threshold_supported { owned get; }
    public abstract bool charge_threshold_enabled { owned get; }
    public abstract async void enable_charge_threshold (bool enabled) throws Error;
}
