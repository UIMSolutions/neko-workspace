module neko.workspace.ports.repositories.spaces;

import neko.workspace.domain;

@safe:

interface SpaceRepository
{
    Space[] all();
    bool exists(string key);
    Space get(string key);
    void save(Space s);
}
