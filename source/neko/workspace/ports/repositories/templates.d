module neko.workspace.ports.repositories.templates;

import neko.workspace.domain;

@safe:

interface TemplateRepository
{
    string nextId();
    SpaceTemplate[] bySpace(string spaceKey);
    bool exists(string id);
    SpaceTemplate get(string id);
    void save(SpaceTemplate t);
    void remove(string id);
}
