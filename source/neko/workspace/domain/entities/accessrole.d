module neko.workspace.domain.entities.accessrole;

import std.algorithm : canFind;

import neko.workspace.domain.enumerations.permission;

@safe:

/// Globale Zugriffsrolle: ein benanntes Bündel von Rechten.
struct AccessRole
{
    string id;          /// z. B. "author" (a–z, 0–9, -)
    string name;        /// Anzeigename
    string description;
    Permission[] permissions;
    bool builtin;       /// eingebaute Rollen lassen sich bearbeiten, aber nicht löschen

    bool grants(Permission p) const pure nothrow
    {
        return permissions.canFind(p) || permissions.canFind(Permission.systemAdmin);
    }
}

/// Eingebaute Rollen, beim ersten Start angelegt.
AccessRole[] builtinRoles() pure nothrow
{
    with (Permission) return [
        AccessRole("administrator", "Administrator", "Vollzugriff auf das gesamte Wiki", [systemAdmin], true),
        AccessRole("author", "Autor", "Darf Spaces anlegen und Dateien hochladen", [spaceCreate, fileUpload], true),
        AccessRole("reader", "Leser", "Nur lesen und kommentieren (Space-Rollen gelten weiterhin)", [], true),
    ];
}
