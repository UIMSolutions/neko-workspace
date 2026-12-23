/// In-Memory-Implementierungen aller Repository-Ports (Tests, Demo-Betrieb mit NEKO_DB=":memory:").
/// Listen verhalten sich wie in den Datenbank-Adaptern: nur aktuelle Version, keine Kommentare.
module neko.workspace.persistence.repositories.memory;

import std.algorithm : filter, sort;
import std.array : array;
import std.conv : to;

import neko.workspace.domain;
import neko.workspace.ports;

@safe:

final class MemorySpaceRepository : SpaceRepository
{
    private Space[string] data;

    override Space[] all()
    {
        Space[] r;
        foreach (k; sort(data.keys))
            r ~= get(k);
        return r;
    }
    override bool exists(string key) { return (key in data) !is null; }
    override Space get(string key)
    {
        auto s = data[key];
        s.members = s.members.dup;
        return s;
    }
    override void save(Space s)
    {
        s.members = s.members.dup;
        data[s.key] = s;
    }
}

final class MemoryPageRepository : PageRepository
{
    private Page[string] data;
    private int seq;

    override string nextId() { return (++seq).to!string; }

    private Page latestOnly(Page p)
    {
        p.versions = [p.versions[$ - 1]];
        p.comments = null;
        return p;
    }

    override Page[] all()
    {
        Page[] r;
        foreach (p; data.values)
            r ~= latestOnly(p);
        r.sort!((a, b) => a.current.title < b.current.title);
        return r;
    }
    override Page[] bySpace(string key) { return all().filter!(p => p.spaceKey == key).array; }
    override bool exists(string id) { return (id in data) !is null; }
    override Page get(string id)
    {
        auto p = data[id];
        p.versions = p.versions.dup;
        p.comments = p.comments.dup;
        return p;
    }
    override void save(Page p)
    {
        p.versions = p.versions.dup;
        p.comments = p.comments.dup;
        data[p.id] = p;
    }
    override void remove(string id) { data.remove(id); }
}

final class MemoryUserRepository : UserRepository
{
    private User[string] data;

    override size_t count() { return data.length; }
    override User[] all()
    {
        User[] r;
        foreach (k; sort(data.keys))
            r ~= get(k);
        return r;
    }
    override bool exists(string name) { return (name in data) !is null; }
    override User get(string name)
    {
        auto u = data[name];
        u.roles = u.roles.dup;
        return u;
    }
    override void save(User u)
    {
        u.roles = u.roles.dup;
        data[u.name] = u;
    }
}

final class MemoryAttachmentRepository : AttachmentRepository
{
    private Attachment[string] meta;
    private ubyte[][string] blobs;
    private int seq;

    override string nextId() { return (++seq).to!string; }
    override Attachment[] byPage(string pageId)
    {
        Attachment[] r;
        foreach (k; sort(meta.keys))
            if (meta[k].pageId == pageId)
                r ~= meta[k];
        return r;
    }
    override bool exists(string id) { return (id in meta) !is null; }
    override Attachment get(string id) { return meta[id]; }
    override const(ubyte)[] content(string id) { return blobs[id]; }
    override void save(Attachment a, const(ubyte)[] data)
    {
        meta[a.id] = a;
        blobs[a.id] = data.dup;
    }
    override void remove(string id)
    {
        meta.remove(id);
        blobs.remove(id);
    }
}

final class MemoryTemplateRepository : TemplateRepository
{
    private SpaceTemplate[string] data;
    private int seq;

    override string nextId() { return (++seq).to!string; }
    override SpaceTemplate[] bySpace(string spaceKey)
    {
        auto r = data.values.filter!(t => t.spaceKey == spaceKey).array;
        r.sort!((a, b) => a.name < b.name);
        return r;
    }
    override bool exists(string id) { return (id in data) !is null; }
    override SpaceTemplate get(string id) { return data[id]; }
    override void save(SpaceTemplate t) { data[t.id] = t; }
    override void remove(string id) { data.remove(id); }
}

final class MemoryAuditLog : AuditLog
{
    AuditEntry[] entries;

    override void append(AuditEntry e) { entries ~= e; }
    override AuditEntry[] search(AuditFilter f, size_t limit)
    {
        AuditEntry[] r;
        foreach_reverse (e; entries)
            if ((!f.actor.length || e.actor == f.actor) && (!f.action.length || e.action == f.action)
                && (!f.spaceKey.length || e.spaceKey == f.spaceKey) && r.length < limit)
                r ~= e;
        return r;
    }
}

final class MemoryRoleRepository : RoleRepository
{
    private AccessRole[string] data;

    override AccessRole[] all()
    {
        AccessRole[] r;
        foreach (k; sort(data.keys))
            r ~= get(k);
        return r;
    }
    override bool exists(string id) { return (id in data) !is null; }
    override AccessRole get(string id)
    {
        auto r = data[id];
        r.permissions = r.permissions.dup;
        return r;
    }
    override void save(AccessRole r)
    {
        if (auto old = r.id in data)
            r.builtin = old.builtin; // wie in der Datenbank: builtin wird nur beim Anlegen gesetzt
        r.permissions = r.permissions.dup;
        data[r.id] = r;
    }
    override void remove(string id) { data.remove(id); }
}

final class MemoryFileRepository : FileRepository
{
    private StoredFile[string] data;
    private int seq;

    override string nextId() { return (++seq).to!string; }
    override StoredFile[] list(FileScope sc, string owner)
    {
        auto r = data.values.filter!(f => f.scope_ == sc && f.owner == owner).array;
        r.sort!((a, b) => a.folder != b.folder ? a.folder < b.folder : a.filename < b.filename);
        return r;
    }
    override bool exists(string id) { return (id in data) !is null; }
    override StoredFile get(string id) { return data[id]; }
    override void save(StoredFile f) { data[f.id] = f; }
    override void remove(string id) { data.remove(id); }
    override long usage(FileScope sc, string owner)
    {
        long n;
        foreach (f; list(sc, owner))
            n += f.size;
        return n;
    }
}
