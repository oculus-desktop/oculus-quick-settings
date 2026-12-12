/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

[DBus (name = "com.oculusdesktop.gala.Tiling")]
private interface QuickSettings.GalaTiling : DBusProxy {
    public abstract bool enabled { owned get; }
    public signal void changed (bool enabled);
    public abstract async void set_enabled (bool enabled) throws Error;
}
