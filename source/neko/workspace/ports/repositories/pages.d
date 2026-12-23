module neko.workspace.ports.repositories.pages;

import neko.workspace.domain;

@safe:

interface PageRepository
{
    string nextId();
    /// Listen enthalten nur die aktuelle Version (ohne Kommentare); get() liefert alles.
    Page[] all();
    Page[] bySpace(string key);
    bool exists(string id);
    Page get(string id);
    void save(Page p);
    void remove(string id);
}
