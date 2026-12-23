module neko.workspace.ports.repositories.audit;

import neko.workspace.domain;

@safe:

/// Bewusst ohne update/delete: das Log wird nur ergänzt.
interface AuditLog
{
    void append(AuditEntry e);
    /// Neueste zuerst.
    AuditEntry[] search(AuditFilter f, size_t limit);
}
