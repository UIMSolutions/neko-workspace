/// Gemeinsame Test-Hilfen: schneller Hasher und Fabriken für Dienste auf In-Memory-Repositories.
module neko.workspace.tests.support;

version (unittest):

import neko.workspace.application;
import neko.workspace.persistence.repositories.memory;
import neko.workspace.ports;

@safe:

/// Schneller, deterministischer Hasher für Tests.
final class FakeHasher : PasswordHasher
{
    override string hash(string password) { return "h:" ~ password; }
    override bool verify(string password, string stored) { return stored == "h:" ~ password; }
}

/// AuthService mit eingebauten Rollen.
AuthService newAuth(UserRepository users, bool open = true, AuditLog log = null, RoleRepository roles = null)
{
    if (roles is null)
        roles = new MemoryRoleRepository;
    auto a = new AuthService(users, roles, new FakeHasher, open, log);
    a.ensureBuiltinRoles();
    return a;
}

WikiService newWiki(UserRepository users, AuditLog log = null)
{
    return new WikiService(new MemorySpaceRepository, new MemoryPageRepository, users, new MemoryAttachmentRepository,
                           new MemoryTemplateRepository, log);
}
