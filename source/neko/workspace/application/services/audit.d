module neko.workspace.application.services.audit;

import std.conv : to;
import std.datetime : Clock;
import std.range : take;

import neko.workspace.domain;
import neko.workspace.ports;

@safe:

/// Schreibt einen Audit-Eintrag (Details auf 200 Zeichen gekürzt). `log` darf null sein.
void writeAudit(AuditLog log, string actor, string action, string spaceKey, string target, string details = "")
{
    if (log is null)
        return;
    log.append(AuditEntry(Clock.currTime, actor, action, spaceKey, target, details.take(200).to!string));
}

package void requireThat(bool cond, string tmpl, string[] args...)
{
    if (!cond)
        throw new DomainException(tmpl, args.dup);
}
