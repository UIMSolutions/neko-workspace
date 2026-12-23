module neko.workspace.domain.entities.space;

import neko.workspace.domain.enumerations.role;

@safe:

struct Space
{
    string key;
    string name;
    string description;
    bool publicRead;       /// auch anonym lesbar
    Role[string] members;  /// Benutzername -> Rolle
}
