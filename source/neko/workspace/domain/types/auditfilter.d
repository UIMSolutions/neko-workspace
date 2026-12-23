module neko.workspace.domain.types.auditfilter;

@safe:

/// Leere Felder = kein Filter.
struct AuditFilter
{
    string actor;
    string action;
    string spaceKey;
}
