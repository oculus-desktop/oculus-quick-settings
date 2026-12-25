/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* logind, accounts, the session manager and the screen saver, served from a thread of their own because the panel
 * calls some of them synchronously */

namespace Fakes {
    public Mutex mutex;
    public GenericArray<string> calls;

    public void record (string call) {
        mutex.lock ();
        calls.add (call);
        mutex.unlock ();
    }

    public int count (string call) {
        int found = 0;
        mutex.lock ();
        for (int i = 0; i < calls.length; i++) {
            if (calls[i] == call) {
                found++;
            }
        }
        mutex.unlock ();
        return found;
    }

    public struct LoginUser {
        uint32 uid;
        string name;
        ObjectPath path;
    }

    [DBus (name = "org.freedesktop.login1.Manager")]
    public class Login : Object {
        public LoginUser[] list_users () throws Error {
            return {
                LoginUser () { uid = (uint32) Posix.getuid (), name = Environment.get_user_name (), path = new ObjectPath ("/user/self") },
                LoginUser () { uid = 4001, name = "guest-abc", path = new ObjectPath ("/user/guest") }
            };
        }

        public void suspend (bool interactive) throws Error {
            record ("Suspend " + interactive.to_string ());
        }

        public void reboot (bool interactive) throws Error {
            record ("Reboot " + interactive.to_string ());
        }

        public void reboot_with_flags (uint64 flags) throws Error {
            record ("RebootWithFlags %d".printf ((int) flags));
        }

        public void power_off_with_flags (uint64 flags) throws Error {
            record ("PowerOffWithFlags %d".printf ((int) flags));
        }
    }

    [DBus (name = "org.freedesktop.login1.User")]
    public class LoginSession : Object {
        public string state { get; set; }
    }

    [DBus (name = "org.gnome.ScreenSaver")]
    public class ScreenSaver : Object {
        public void lock () throws Error {
            record ("Lock");
        }
    }

    [DBus (name = "org.gnome.SessionManager")]
    public class SessionManager : Object {
        public void logout (uint mode) throws Error {
            record ("Logout %u".printf (mode));
        }
    }

    /* GTK asks the portal for inhibitors. Owning its name also keeps the real portals from starting. */
    [DBus (name = "org.freedesktop.portal.Inhibit")]
    public class Portal : Object {
        [DBus (name = "version")]
        public uint version { get { return 3; } }

        public ObjectPath inhibit (string parent, uint flags, HashTable<string, Variant> options, BusName sender)
        throws Error {
            var path = "/org/freedesktop/portal/desktop/request/%s/%s".printf (
                sender.substring (1).replace (".", "_"),
                options.contains ("handle_token") ? options["handle_token"].get_string () : "inhibit%u".printf (flags));
            record ("Inhibit %u %s".printf (flags, options["reason"].get_string ()));
            requester.register_object (path, new Request () { flags = flags });
            return new ObjectPath (path);
        }
    }

    [DBus (name = "org.freedesktop.portal.Request")]
    public class Request : Object {
        [DBus (visible = false)]
        public uint flags;

        public void close () throws Error {
            record ("Uninhibit %u".printf (flags));
        }
    }

    private DBusConnection requester;

    [DBus (name = "net.hadess.SensorProxy")]
    public class Sensors : Object {
        public bool has_accelerometer { get { return true; } }
    }

    [DBus (name = "org.freedesktop.Accounts")]
    public class Accounts : Object {
        public ObjectPath[] list_cached_users () throws Error {
            return { new ObjectPath ("/accounts/self"), new ObjectPath ("/accounts/other") };
        }

        public ObjectPath find_user_by_name (string name) throws Error {
            return new ObjectPath ("/accounts/self");
        }

        public ObjectPath find_user_by_id (int64 id) throws Error {
            return new ObjectPath ("/accounts/self");
        }
    }

    [DBus (name = "org.freedesktop.Accounts.User")]
    public class Account : Object {
        public uint64 uid { get; set; default = Posix.getuid (); }
        public string user_name { owned get; set; default = Environment.get_user_name (); }
        public string real_name { owned get; set; default = "Test Person"; }
        public int account_type { get { return 0; } }
        public string icon_file { owned get; set; default = ""; }
        public bool locked { get; set; }
        public bool system_account { get { return false; } }
        public bool local_account { get { return true; } }

        public signal void changed ();
    }

    public Account account;
    public LoginSession own_session;
    public LoginSession guest_session;
    private DBusConnection connection;

    /* What AccountsService sends when an account is edited */
    public void account_changed (string property, Variant value) throws Error {
        var changed = new VariantBuilder (new VariantType ("a{sv}"));
        changed.add ("{sv}", property, value);
        connection.emit_signal (null, "/accounts/self", "org.freedesktop.DBus.Properties", "PropertiesChanged",
            new Variant ("(s@a{sv}@as)", "org.freedesktop.Accounts.User", changed.end (), new Variant.strv ({})));
        account.changed ();
    }

    private void own (string name) throws Error {
        connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
            new Variant ("(su)", name, 0), null, DBusCallFlags.NONE, -1);
    }

    public void start () {
        calls = new GenericArray<string> ();
        var ready = new AsyncQueue<string> ();
        new Thread<void> ("fakes", () => {
            var context = new MainContext ();
            context.push_thread_default ();
            try {
                connection = new DBusConnection.for_address_sync (
                    Environment.get_variable ("DBUS_SESSION_BUS_ADDRESS"),
                    DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
                );
                account = new Account ();
                requester = connection;
                own_session = new LoginSession () { state = "active" };
                guest_session = new LoginSession () { state = "online" };
                connection.register_object ("/org/freedesktop/login1", new Login ());
                connection.register_object ("/user/self", own_session);
                connection.register_object ("/user/guest", guest_session);
                connection.register_object ("/org/gnome/ScreenSaver", new ScreenSaver ());
                connection.register_object ("/org/gnome/SessionManager", new SessionManager ());
                connection.register_object ("/net/hadess/SensorProxy", new Sensors ());
                connection.register_object ("/org/freedesktop/portal/desktop", new Portal ());
                connection.register_object ("/org/freedesktop/Accounts", new Accounts ());
                connection.register_object ("/accounts/self", account);
                // The second person logind reports
                connection.register_object ("/accounts/other",
                    new Account () { uid = 4001, user_name = "other", real_name = "Other Person" });
                own ("org.freedesktop.login1");
                own ("org.gnome.ScreenSaver");
                own ("org.gnome.SessionManager");
                own ("net.hadess.SensorProxy");
                own ("org.freedesktop.portal.Desktop");
                own ("org.freedesktop.Accounts");
            } catch (Error e) {
                error (e.message);
            }
            ready.push ("ready");
            new MainLoop (context).run ();
        });
        ready.pop ();
    }
}
