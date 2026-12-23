/// SQLite-Implementierungen der Repository-Ports.
module neko.workspace.persistence.repositories.sqlite;

import std.conv : to;

import d2sqlite3;

import neko.workspace.domain;
import neko.workspace.persistence.mappers;
import neko.workspace.persistence.storages.sqlite;
import neko.workspace.ports;

@trusted:

// ======================================================================
final class SqliteUserRepository : UserRepository
{
    private SqliteDb s;
    this(SqliteDb s) { this.s = s; }

    private enum cols = "SELECT name, display_name, password_hash, is_admin, roles, disabled FROM users";

    private static User fromRow(Row row)
    {
        return User(row[0].as!string, row[1].as!string, row[2].as!string, row[3].as!int != 0,
                    splitList(row[4].as!string), row[5].as!int != 0);
    }

    override size_t count()
    {
        auto st = s.db.prepare("SELECT COUNT(*) FROM users");
        foreach (row; st.execute())
            return row[0].as!long.to!size_t;
        return 0;
    }

    override User[] all()
    {
        User[] r;
        auto st = s.db.prepare(cols ~ " ORDER BY name");
        foreach (row; st.execute())
            r ~= fromRow(row);
        return r;
    }

    override bool exists(string name)
    {
        auto st = s.db.prepare("SELECT 1 FROM users WHERE name = ?");
        st.bind(1, name);
        foreach (row; st.execute())
            return true;
        return false;
    }

    override User get(string name)
    {
        auto st = s.db.prepare(cols ~ " WHERE name = ?");
        st.bind(1, name);
        foreach (row; st.execute())
            return fromRow(row);
        throw new Exception("Benutzer nicht gefunden");
    }

    override void save(User u)
    {
        s.exec("INSERT INTO users(name, display_name, password_hash, is_admin, roles, disabled) VALUES(?,?,?,?,?,?) "
               ~ "ON CONFLICT(name) DO UPDATE SET display_name=excluded.display_name, "
               ~ "password_hash=excluded.password_hash, is_admin=excluded.is_admin, roles=excluded.roles, "
               ~ "disabled=excluded.disabled",
               u.name, u.displayName, u.passwordHash, u.admin ? 1 : 0, joinList(u.roles), u.disabled ? 1 : 0);
    }
}

// ======================================================================
final class SqliteRoleRepository : RoleRepository
{
    private SqliteDb s;
    this(SqliteDb s) { this.s = s; }

    private enum cols = "SELECT id, name, description, permissions, builtin FROM access_roles";

    private static AccessRole fromRow(Row row)
    {
        return AccessRole(row[0].as!string, row[1].as!string, row[2].as!string,
                          splitPermissions(row[3].as!string), row[4].as!int != 0);
    }

    override AccessRole[] all()
    {
        AccessRole[] r;
        auto st = s.db.prepare(cols ~ " ORDER BY id");
        foreach (row; st.execute())
            r ~= fromRow(row);
        return r;
    }

    override bool exists(string id)
    {
        auto st = s.db.prepare("SELECT 1 FROM access_roles WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return true;
        return false;
    }

    override AccessRole get(string id)
    {
        auto st = s.db.prepare(cols ~ " WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return fromRow(row);
        throw new Exception("Rolle nicht gefunden");
    }

    override void save(AccessRole r)
    {
        s.exec("INSERT INTO access_roles(id, name, description, permissions, builtin) VALUES(?,?,?,?,?) "
               ~ "ON CONFLICT(id) DO UPDATE SET name=excluded.name, description=excluded.description, "
               ~ "permissions=excluded.permissions",
               r.id, r.name, r.description, joinPermissions(r.permissions), r.builtin ? 1 : 0);
    }

    override void remove(string id) { s.exec("DELETE FROM access_roles WHERE id = ?", id); }
}

// ======================================================================
final class SqliteFileRepository : FileRepository
{
    private SqliteDb s;
    this(SqliteDb s) { this.s = s; }

    private enum cols = "SELECT id, scope, owner, folder, filename, mime, size, uploader, created_at, storage_key FROM files";

    private static StoredFile fromRow(Row row)
    {
        return StoredFile(row[0].as!string, cast(FileScope) row[1].as!int, row[2].as!string, row[3].as!string,
                          row[4].as!string, row[5].as!string, row[6].as!long, row[7].as!string,
                          time(row[8].as!string), row[9].as!string);
    }

    override string nextId()
    {
        auto st = s.db.prepare("SELECT COALESCE(MAX(CAST(id AS INTEGER)), 0) + 1 FROM files");
        foreach (row; st.execute())
            return row[0].as!long.to!string;
        return "1";
    }

    override StoredFile[] list(FileScope sc, string owner)
    {
        StoredFile[] r;
        auto st = s.db.prepare(cols ~ " WHERE scope = ? AND owner = ? ORDER BY folder, filename COLLATE NOCASE");
        st.bind(1, cast(int) sc);
        st.bind(2, owner);
        foreach (row; st.execute())
            r ~= fromRow(row);
        return r;
    }

    override bool exists(string id)
    {
        auto st = s.db.prepare("SELECT 1 FROM files WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return true;
        return false;
    }

    override StoredFile get(string id)
    {
        auto st = s.db.prepare(cols ~ " WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return fromRow(row);
        throw new Exception("Datei nicht gefunden");
    }

    override void save(StoredFile f)
    {
        s.exec("INSERT INTO files(id, scope, owner, folder, filename, mime, size, uploader, created_at, storage_key) "
               ~ "VALUES(?,?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET folder=excluded.folder, filename=excluded.filename, size=excluded.size",
               f.id, cast(int) f.scope_, f.owner, f.folder, f.filename, f.mime, f.size, f.uploader, iso(f.createdAt), f.storageKey);
    }

    override void remove(string id) { s.exec("DELETE FROM files WHERE id = ?", id); }

    override long usage(FileScope sc, string owner)
    {
        auto st = s.db.prepare("SELECT COALESCE(SUM(size), 0) FROM files WHERE scope = ? AND owner = ?");
        st.bind(1, cast(int) sc);
        st.bind(2, owner);
        foreach (row; st.execute())
            return row[0].as!long;
        return 0;
    }
}

// ======================================================================
final class SqliteSpaceRepository : SpaceRepository
{
    private SqliteDb s;
    this(SqliteDb s) { this.s = s; }

    private void loadMembers(ref Space sp)
    {
        auto st = s.db.prepare("SELECT username, role FROM members WHERE space_key = ?");
        st.bind(1, sp.key);
        foreach (row; st.execute())
            sp.members[row[0].as!string] = cast(Role) row[1].as!int;
    }

    override Space[] all()
    {
        Space[] r;
        auto st = s.db.prepare("SELECT space_key, name, description, public_read FROM spaces ORDER BY space_key");
        foreach (row; st.execute())
            r ~= Space(row[0].as!string, row[1].as!string, row[2].as!string, row[3].as!int != 0);
        foreach (ref sp; r)
            loadMembers(sp);
        return r;
    }

    override bool exists(string key)
    {
        auto st = s.db.prepare("SELECT 1 FROM spaces WHERE space_key = ?");
        st.bind(1, key);
        foreach (row; st.execute())
            return true;
        return false;
    }

    override Space get(string key)
    {
        Space sp;
        bool found;
        auto st = s.db.prepare("SELECT space_key, name, description, public_read FROM spaces WHERE space_key = ?");
        st.bind(1, key);
        foreach (row; st.execute())
        {
            sp = Space(row[0].as!string, row[1].as!string, row[2].as!string, row[3].as!int != 0);
            found = true;
        }
        if (!found)
            throw new Exception("Space nicht gefunden");
        loadMembers(sp);
        return sp;
    }

    override void save(Space sp)
    {
        s.tx({
            s.exec("INSERT INTO spaces(space_key, name, description, public_read) VALUES(?,?,?,?) "
                   ~ "ON CONFLICT(space_key) DO UPDATE SET name=excluded.name, "
                   ~ "description=excluded.description, public_read=excluded.public_read",
                   sp.key, sp.name, sp.description, sp.publicRead ? 1 : 0);
            s.exec("DELETE FROM members WHERE space_key = ?", sp.key);
            foreach (user, role; sp.members)
                s.exec("INSERT INTO members(space_key, username, role) VALUES(?,?,?)", sp.key, user, cast(int) role);
        });
    }
}

// ======================================================================
final class SqlitePageRepository : PageRepository
{
    private SqliteDb s;
    this(SqliteDb s) { this.s = s; }

    override string nextId()
    {
        auto st = s.db.prepare("SELECT COALESCE(MAX(CAST(id AS INTEGER)), 0) + 1 FROM pages");
        foreach (row; st.execute())
            return row[0].as!long.to!string;
        return "1";
    }

    private Page[] listLatest(string spaceKey)
    {
        string sql = "SELECT p.id, p.space_key, p.parent_id, v.number, v.title, v.body, v.author, v.note, v.created_at, p.view_users, p.edit_users "
            ~ "FROM pages p JOIN versions v ON v.page_id = p.id "
            ~ "AND v.number = (SELECT MAX(number) FROM versions WHERE page_id = p.id)"
            ~ (spaceKey.length ? " WHERE p.space_key = ?" : "")
            ~ " ORDER BY v.title COLLATE NOCASE";
        auto st = s.db.prepare(sql);
        if (spaceKey.length)
            st.bind(1, spaceKey);
        Page[] r;
        foreach (row; st.execute())
        {
            Page p;
            p.id = row[0].as!string;
            p.spaceKey = row[1].as!string;
            p.parentId = row[2].as!string;
            p.restrictions = PageRestrictions(splitList(row[9].as!string), splitList(row[10].as!string));
            p.versions = [PageVersion(row[3].as!int, row[4].as!string, row[5].as!string, row[6].as!string,
                                      row[7].as!string, time(row[8].as!string))];
            r ~= p;
        }
        return r;
    }

    override Page[] all() { return listLatest(""); }
    override Page[] bySpace(string key) { return listLatest(key); }

    override bool exists(string id)
    {
        auto st = s.db.prepare("SELECT 1 FROM pages WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return true;
        return false;
    }

    override Page get(string id)
    {
        Page p;
        bool found;
        auto st = s.db.prepare("SELECT id, space_key, parent_id, full_width, hide_sidebar, hide_toc, icon, cover_id, view_users, edit_users FROM pages WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
        {
            p.id = row[0].as!string;
            p.spaceKey = row[1].as!string;
            p.parentId = row[2].as!string;
            p.layout = PageLayout(row[3].as!int != 0, row[4].as!int != 0, row[5].as!int != 0,
                                  row[6].as!string, row[7].as!string);
            p.restrictions = PageRestrictions(splitList(row[8].as!string), splitList(row[9].as!string));
            found = true;
        }
        if (!found)
            throw new Exception("Seite nicht gefunden");

        auto vs = s.db.prepare("SELECT number, title, body, author, note, created_at FROM versions WHERE page_id = ? ORDER BY number");
        vs.bind(1, id);
        foreach (row; vs.execute())
            p.versions ~= PageVersion(row[0].as!int, row[1].as!string, row[2].as!string, row[3].as!string,
                                      row[4].as!string, time(row[5].as!string));

        auto cs = s.db.prepare("SELECT author, text, created_at FROM comments WHERE page_id = ? ORDER BY idx");
        cs.bind(1, id);
        foreach (row; cs.execute())
            p.comments ~= Comment(row[0].as!string, row[1].as!string, time(row[2].as!string));
        return p;
    }

    override void save(Page p)
    {
        s.tx({
            s.exec("INSERT INTO pages(id, space_key, parent_id, full_width, hide_sidebar, hide_toc, icon, cover_id, view_users, edit_users) "
                   ~ "VALUES(?,?,?,?,?,?,?,?,?,?) "
                   ~ "ON CONFLICT(id) DO UPDATE SET parent_id=excluded.parent_id, full_width=excluded.full_width, "
                   ~ "hide_sidebar=excluded.hide_sidebar, hide_toc=excluded.hide_toc, icon=excluded.icon, cover_id=excluded.cover_id, "
                   ~ "view_users=excluded.view_users, edit_users=excluded.edit_users",
                   p.id, p.spaceKey, p.parentId, p.layout.fullWidth ? 1 : 0, p.layout.hideSidebar ? 1 : 0,
                   p.layout.hideToc ? 1 : 0, p.layout.icon, p.layout.coverId,
                   joinList(p.restrictions.viewUsers), joinList(p.restrictions.editUsers));
            foreach (v; p.versions) // Versionen sind unveränderlich -> nur neue werden eingefügt
                s.exec("INSERT OR IGNORE INTO versions(page_id, number, title, body, author, note, created_at) VALUES(?,?,?,?,?,?,?)",
                       p.id, v.number, v.title, v.body, v.author, v.note, iso(v.createdAt));
            foreach (i, c; p.comments)
                s.exec("INSERT OR IGNORE INTO comments(page_id, idx, author, text, created_at) VALUES(?,?,?,?,?)",
                       p.id, cast(int) i, c.author, c.text, iso(c.createdAt));
        });
    }

    override void remove(string id) { s.exec("DELETE FROM pages WHERE id = ?", id); }
}

// ======================================================================
final class SqliteAttachmentRepository : AttachmentRepository
{
    private SqliteDb s;
    this(SqliteDb s) { this.s = s; }

    override string nextId()
    {
        auto st = s.db.prepare("SELECT COALESCE(MAX(CAST(id AS INTEGER)), 0) + 1 FROM attachments");
        foreach (row; st.execute())
            return row[0].as!long.to!string;
        return "1";
    }

    private Attachment fromRow(Row row)
    {
        return Attachment(row[0].as!string, row[1].as!string, row[2].as!string, row[3].as!string,
                          row[4].as!long, row[5].as!string, time(row[6].as!string));
    }

    private enum cols = "id, page_id, filename, mime, size, uploader, created_at";

    override Attachment[] byPage(string pageId)
    {
        Attachment[] r;
        auto st = s.db.prepare("SELECT " ~ cols ~ " FROM attachments WHERE page_id = ? ORDER BY CAST(id AS INTEGER)");
        st.bind(1, pageId);
        foreach (row; st.execute())
            r ~= fromRow(row);
        return r;
    }

    override bool exists(string id)
    {
        auto st = s.db.prepare("SELECT 1 FROM attachments WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return true;
        return false;
    }

    override Attachment get(string id)
    {
        auto st = s.db.prepare("SELECT " ~ cols ~ " FROM attachments WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return fromRow(row);
        throw new Exception("Anhang nicht gefunden");
    }

    override const(ubyte)[] content(string id)
    {
        auto st = s.db.prepare("SELECT data FROM attachments WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return row[0].as!(ubyte[]);
        throw new Exception("Anhang nicht gefunden");
    }

    override void save(Attachment a, const(ubyte)[] data)
    {
        s.exec("INSERT INTO attachments(id, page_id, filename, mime, size, uploader, created_at, data) VALUES(?,?,?,?,?,?,?,?)",
               a.id, a.pageId, a.filename, a.mime, a.size, a.uploader, iso(a.createdAt), data.dup);
    }

    override void remove(string id) { s.exec("DELETE FROM attachments WHERE id = ?", id); }
}

// ======================================================================
final class SqliteTemplateRepository : TemplateRepository
{
    private SqliteDb s;
    this(SqliteDb s) { this.s = s; }

    private enum cols = "id, space_key, name, description, title, body, author, created_at";

    private SpaceTemplate fromRow(Row row)
    {
        return SpaceTemplate(row[0].as!string, row[1].as!string, row[2].as!string, row[3].as!string,
                             row[4].as!string, row[5].as!string, row[6].as!string,
                             time(row[7].as!string));
    }

    override string nextId()
    {
        auto st = s.db.prepare("SELECT COALESCE(MAX(CAST(id AS INTEGER)), 0) + 1 FROM templates");
        foreach (row; st.execute())
            return row[0].as!long.to!string;
        return "1";
    }

    override SpaceTemplate[] bySpace(string spaceKey)
    {
        SpaceTemplate[] r;
        auto st = s.db.prepare("SELECT " ~ cols ~ " FROM templates WHERE space_key = ? ORDER BY name COLLATE NOCASE");
        st.bind(1, spaceKey);
        foreach (row; st.execute())
            r ~= fromRow(row);
        return r;
    }

    override bool exists(string id)
    {
        auto st = s.db.prepare("SELECT 1 FROM templates WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return true;
        return false;
    }

    override SpaceTemplate get(string id)
    {
        auto st = s.db.prepare("SELECT " ~ cols ~ " FROM templates WHERE id = ?");
        st.bind(1, id);
        foreach (row; st.execute())
            return fromRow(row);
        throw new Exception("Vorlage nicht gefunden");
    }

    override void save(SpaceTemplate t)
    {
        s.exec("INSERT INTO templates(" ~ cols ~ ") VALUES(?,?,?,?,?,?,?,?) "
               ~ "ON CONFLICT(id) DO UPDATE SET name=excluded.name, description=excluded.description, "
               ~ "title=excluded.title, body=excluded.body",
               t.id, t.spaceKey, t.name, t.description, t.title, t.body, t.author, iso(t.createdAt));
    }

    override void remove(string id) { s.exec("DELETE FROM templates WHERE id = ?", id); }
}

// ======================================================================
final class SqliteAuditLog : AuditLog
{
    private SqliteDb s;
    this(SqliteDb s) { this.s = s; }

    override void append(AuditEntry a)
    {
        s.exec("INSERT INTO audit(at, actor, action, space_key, target, details) VALUES(?,?,?,?,?,?)",
               iso(a.at), a.actor, a.action, a.spaceKey, a.target, a.details);
    }

    override AuditEntry[] search(AuditFilter f, size_t limit)
    {
        auto st = s.db.prepare("SELECT at, actor, action, space_key, target, details FROM audit "
            ~ "WHERE (?1 = '' OR actor = ?1) AND (?2 = '' OR action = ?2) AND (?3 = '' OR space_key = ?3) "
            ~ "ORDER BY id DESC LIMIT ?4");
        // leere Filter nie als null-String binden (würde zu SQL-NULL)
        st.bind(1, f.actor is null ? "" : f.actor);
        st.bind(2, f.action is null ? "" : f.action);
        st.bind(3, f.spaceKey is null ? "" : f.spaceKey);
        st.bind(4, cast(long) limit);
        AuditEntry[] r;
        foreach (row; st.execute())
            r ~= AuditEntry(time(row[0].as!string), row[1].as!string, row[2].as!string,
                            row[3].as!string, row[4].as!string, row[5].as!string);
        return r;
    }
}
