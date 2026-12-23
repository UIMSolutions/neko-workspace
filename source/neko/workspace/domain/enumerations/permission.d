/// Globale Rechte. Werden über Zugriffsrollen (AccessRole) an Benutzer vergeben.
module neko.workspace.domain.enumerations.permission;

import std.conv : to;

@safe:

enum Permission
{
    systemAdmin,   /// Vollzugriff: wirkt wie globaler Administrator (alle Spaces, alle Rechte)
    spaceCreate,   /// Spaces anlegen
    userManage,    /// Benutzer verwalten (Rollen zuweisen, sperren)
    roleManage,    /// Zugriffsrollen und deren Rechte verwalten
    auditRead,     /// Audit-Log lesen und exportieren
    fileUpload,    /// Dateien in die Dateiablage hochladen (eigene und Space-Ablagen)
    fileManage,    /// Fremde Dateien in Space-Ablagen löschen
}

/// Stabiler Schlüssel für Speicherung und Anzeige, z. B. "space.create".
string key(Permission p) pure nothrow
{
    final switch (p)
    {
    case Permission.systemAdmin: return "system.admin";
    case Permission.spaceCreate: return "space.create";
    case Permission.userManage:  return "users.manage";
    case Permission.roleManage:  return "roles.manage";
    case Permission.auditRead:   return "audit.read";
    case Permission.fileUpload:  return "files.upload";
    case Permission.fileManage:  return "files.manage";
    }
}

/// Deutsche Kurzbeschreibung (wird im Web-Adapter übersetzt).
string label(Permission p) pure nothrow
{
    final switch (p)
    {
    case Permission.systemAdmin: return "Vollzugriff (globaler Administrator)";
    case Permission.spaceCreate: return "Spaces anlegen";
    case Permission.userManage:  return "Benutzer verwalten";
    case Permission.roleManage:  return "Rollen und Rechte verwalten";
    case Permission.auditRead:   return "Audit-Log lesen";
    case Permission.fileUpload:  return "Dateien hochladen";
    case Permission.fileManage:  return "Fremde Dateien verwalten";
    }
}

/// "space.create" -> Permission.spaceCreate
bool parsePermission(string k, out Permission p) pure nothrow
{
    foreach (v; allPermissions())
    {
        if (key(v) == k)
        {
            p = v;
            return true;
        }
    }
    return false;
}

Permission[] allPermissions() pure nothrow
{
    import std.traits : EnumMembers;
    return [EnumMembers!Permission];
}

unittest
{
    Permission p;
    assert(parsePermission("files.upload", p) && p == Permission.fileUpload);
    assert(!parsePermission("nope", p));
    assert(allPermissions().length == 7);
    foreach (x; allPermissions())
        assert(parsePermission(key(x), p) && p == x);
}
