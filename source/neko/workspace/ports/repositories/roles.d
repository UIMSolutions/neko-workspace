module neko.workspace.ports.repositories.roles;

import neko.workspace.domain;

@safe:

/// Globale Zugriffsrollen.
interface RoleRepository
{
    /// Alle Rollen, nach ID sortiert.
    AccessRole[] all();
    bool exists(string id);
    AccessRole get(string id);
    void save(AccessRole r);
    void remove(string id);
}
