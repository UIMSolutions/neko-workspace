module neko.workspace.application.dtos.principal;

import std.algorithm : canFind;

import neko.workspace.domain;

@safe:

/// Wer handelt? Wird vom Web-Adapter aus der Session gebildet.
struct Principal
{
    string name;
    bool admin;                /// Superuser oder Rolle mit system.admin
    Permission[] permissions;  /// Vereinigung der Rechte aller Rollen

    @property bool anonymous() const pure nothrow { return name.length == 0; }
    static Principal anon() pure nothrow { return Principal("", false); }

    /// Hat der Benutzer das globale Recht? Administratoren haben alle Rechte.
    bool can(Permission p) const pure nothrow
    {
        return !anonymous && (admin || permissions.canFind(p));
    }
}
