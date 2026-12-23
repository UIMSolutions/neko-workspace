module neko.workspace.ports.repositories.users;

import neko.workspace.domain;

@safe:

interface UserRepository
{
    size_t count();
    /// Alle Benutzer, nach Name sortiert.
    User[] all();
    bool exists(string name);
    User get(string name);
    void save(User u);
}
