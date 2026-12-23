module neko.workspace.domain.entities.auditentry;

import std.datetime : SysTime;

@safe:

/// Ein Eintrag im (nur anhängenden) Audit-Log.
struct AuditEntry
{
    SysTime at;
    string actor;    /// Benutzername oder "" (anonym)
    string action;   /// z. B. "page.update"
    string spaceKey;
    string target;   /// Seiten-ID, Anhang-ID, Benutzername, Pfad ...
    string details;
}
