# Built only for `meson test`
widgets = meson.project_source_root() / 'src' / 'Widgets'
dbus = meson.project_source_root() / 'src' / 'DBus'

test_deps = [
    glib_dep,
    gobject_dep,
    granite_dep,
    gtk_dep,
    json_dep,
]

# The tests put fake services on the bus (and stand it in for the system bus), so they only run on a bus of their own
dbus_run_session = find_program('dbus-run-session', required: false)

foreach name, sources : {
    'cast': ['CastToggleTest.vala', widgets / 'CastToggle.vala'],
    'tailscale': ['TailscaleToggleTest.vala', widgets / 'TailscaleToggle.vala'],
    'battery-health': ['BatteryHealthToggleTest.vala', widgets / 'BatteryHealthToggle.vala', dbus / 'UPower.vala'],
    'tiling': ['TilingToggleTest.vala', widgets / 'TilingToggle.vala', dbus / 'GalaTiling.vala'],
}
    exe = executable(
        'test-' + name,
        sources, 'Common.vala', widgets / 'SettingsToggle.vala',
        dependencies: test_deps,
        build_by_default: false,
    )
    if dbus_run_session.found()
        test(name, dbus_run_session, args: ['--', exe], depends: exe)
    endif
endforeach
