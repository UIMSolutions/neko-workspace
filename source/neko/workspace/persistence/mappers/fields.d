/// Umwandlung zwischen Datenbank-Spalten und Domänenwerten.
module neko.workspace.persistence.mappers.fields;

import std.algorithm : filter, map;
import std.array : array, join, split;
import std.datetime : SysTime;

import neko.workspace.domain;

@safe:

string iso(SysTime t) { return t.toISOExtString(); }
SysTime time(string s) { return SysTime.fromISOExtString(s); }

/// Listen von Benutzernamen/Rollen-IDs (enthalten nie ein Komma). Nie null, sonst bindet SQLite NULL.
string joinList(const string[] u) { return u.length ? u.join(",") : ""; }
string[] splitList(string s) { return s.length ? s.split(",") : null; }

string joinPermissions(const Permission[] ps) { return ps.length ? ps.map!(p => key(p)).join(",") : ""; }

/// Unbekannte Schlüssel (z. B. aus neueren Versionen) werden ignoriert.
Permission[] splitPermissions(string s)
{
    Permission[] r;
    foreach (k; splitList(s))
    {
        Permission p;
        if (parsePermission(k, p))
            r ~= p;
    }
    return r;
}

unittest
{
    assert(joinList(null) !is null && joinList(null) == "");
    assert(splitList("a,b") == ["a", "b"] && splitList("") is null);
    assert(splitPermissions(joinPermissions([Permission.fileUpload, Permission.auditRead])) == [Permission.fileUpload, Permission.auditRead]);
    assert(splitPermissions("x.unknown,audit.read") == [Permission.auditRead]);
}
