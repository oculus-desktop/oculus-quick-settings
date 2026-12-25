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

foreach name, test_sources : {
    'cast': ['CastToggleTest.vala', widgets / 'CastToggle.vala'],
    'tailscale': ['TailscaleToggleTest.vala', widgets / 'TailscaleToggle.vala'],
    'battery-health': ['BatteryHealthToggleTest.vala', widgets / 'BatteryHealthToggle.vala', dbus / 'UPower.vala'],
    'tiling': ['TilingToggleTest.vala', widgets / 'TilingToggle.vala', dbus / 'GalaTiling.vala'],
}
    exe = executable(
        'test-' + name,
        test_sources, 'Common.vala', widgets / 'SettingsToggle.vala',
        dependencies: test_deps,
        build_by_default: false,
    )
    if dbus_run_session.found()
        test(name, dbus_run_session, args: ['--', exe], depends: exe)
    endif
endforeach

# Settings the panel reads, its own and stand-ins for other components', compiled into the build folder
configure_file(
    input: '../data/quick-settings.gschema.xml',
    output: 'quick-settings.gschema.xml',
    copy: true
)
test_schemas = custom_target('test-schemas',
    input: 'schemas' / 'quick-settings-test.gschema.xml',
    output: 'gschemas.compiled',
    command: [
        find_program('sh'), '-c', 'cp "$1" "$2" && exec glib-compile-schemas "$2"',
        'sh', '@INPUT@', meson.current_build_dir()
    ],
    build_by_default: false
)

widget_sources = []
foreach source : sources
    widget_sources += meson.project_source_root() / 'src' / source
endforeach

panel_tests = executable(
    'test-panel',
    'PanelTest.vala', 'FakeServices.vala', 'Common.vala', widget_sources, config_file, gresource,
    dependencies: [
        test_deps,
        gtk_wayland_dep,
        handy_dep,
        wingpanel_dep,
        packagekit_dep,
        pantheon_desktop_shell_dep,
        portal_dep,
        wl_client_dep,
        accountsservice_dep,
        meson.get_compiler('vala').find_library('posix'),
    ],
    build_by_default: false,
)

sharing_tests = executable(
    'test-screen-sharing',
    'ScreenSharingTest.vala', meson.project_source_root() / 'src' / 'ScreenSharing' / 'Indicator.vala', config_file,
    dependencies: [glib_dep, gobject_dep, granite_dep, gtk_dep, wingpanel_dep],
    build_by_default: false,
)

if dbus_run_session.found()
    test('panel', dbus_run_session, args: ['--', panel_tests], depends: [panel_tests, test_schemas],
        env: ['GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(), 'GSETTINGS_BACKEND=memory'])
    test('screen-sharing', dbus_run_session, args: ['--', sharing_tests], depends: sharing_tests)
endif
