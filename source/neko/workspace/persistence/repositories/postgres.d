/// PostgreSQL-Implementierungen der Repository-Ports.
module neko.workspace.persistence.repositories.postgres;

import std.conv : to;

import neko.workspace.domain;
import neko.workspace.persistence.mappers;
import neko.workspace.persistence.storages.postgres;
import neko.workspace.ports;

@trusted:

private string flag(bool b) { return b ? "1" : "0"; }

// ======================================================================
final class PgUserRepository : UserRepository
{
    private PgDb db;
    this(PgDb db) { this.db = db; }

    private enum cols = "SELECT name, display_name, password_hash, is_admin, roles, disabled FROM users";

    private static User fromRow(string[] r)
    {
        return User(r[0], r[1], r[2], r[3] != "0", splitList(r[4]), r[5] != "0");
    }

    override size_t count() { return db.query("SELECT COUNT(*) FROM users").rows[0][0].to!size_t; }
    override bool exists(string name) { return db.query("SELECT 1 FROM users WHERE name = $1", name).rows.length > 0; }

    override User[] all()
    {
        User[] result;
        foreach (r; db.query(cols ~ " ORDER BY name").rows)
            result ~= fromRow(r);
        return result;
    }

    override User get(string name)
    {
        auto r = db.query(cols ~ " WHERE name = $1", name).rows;
        if (!r.length)
            throw new Exception("Benutzer nicht gefunden");
        return fromRow(r[0]);
    }

    override void save(User u)
    {
        db.query("INSERT INTO users(name, display_name, password_hash, is_admin, roles, disabled) VALUES($1,$2,$3,$4,$5,$6) "
                 ~ "ON CONFLICT(name) DO UPDATE SET display_name=excluded.display_name, "
                 ~ "password_hash=excluded.password_hash, is_admin=excluded.is_admin, roles=excluded.roles, "
                 ~ "disabled=excluded.disabled",
                 u.name, u.displayName, u.passwordHash, flag(u.admin), joinList(u.roles), flag(u.disabled));
    }
}

// ======================================================================
final class PgRoleRepository : RoleRepository
{
    private PgDb db;
    this(PgDb db) { this.db = db; }

    private enum cols = "SELECT id, name, description, permissions, builtin FROM access_roles";

    private static AccessRole fromRow(string[] r)
    {
        return AccessRole(r[0], r[1], r[2], splitPermissions(r[3]), r[4] != "0");
    }

    override AccessRole[] all()
    {
        AccessRole[] result;
        foreach (r; db.query(cols ~ " ORDER BY id").rows)
            result ~= fromRow(r);
        return result;
    }

    override bool exists(string id) { return db.query("SELECT 1 FROM access_roles WHERE id = $1", id).rows.length > 0; }

    override AccessRole get(string id)
    {
        auto r = db.query(cols ~ " WHERE id = $1", id).rows;
        if (!r.length)
            throw new Exception("Rolle nicht gefunden");
        return fromRow(r[0]);
    }

    override void save(AccessRole r)
    {
        db.query("INSERT INTO access_roles(id, name, description, permissions, builtin) VALUES($1,$2,$3,$4,$5) "
                 ~ "ON CONFLICT(id) DO UPDATE SET name=excluded.name, description=excluded.description, "
                 ~ "permissions=excluded.permissions",
                 r.id, r.name, r.description, joinPermissions(r.permissions), flag(r.builtin));
    }

    override void remove(string id) { db.query("DELETE FROM access_roles WHERE id = $1", id); }
}

// ======================================================================
final class PgFileRepository : FileRepository
{
    private PgDb db;
    this(PgDb db) { this.db = db; }

    private enum cols = "SELECT id, scope, owner, folder, filename, mime, size, uploader, created_at, storage_key FROM files";

    private static StoredFile fromRow(string[] r)
    {
        return StoredFile(r[0], cast(FileScope) r[1].to!int, r[2], r[3], r[4], r[5], r[6].to!long, r[7], time(r[8]), r[9]);
    }

    override string nextId() { return db.nextVal("file_ids"); }

    override StoredFile[] list(FileScope sc, string owner)
    {
        StoredFile[] result;
        foreach (r; db.query(cols ~ " WHERE scope = $1 AND owner = $2 ORDER BY folder, lower(filename)",
                             (cast(int) sc).to!string, owner).rows)
            result ~= fromRow(r);
        return result;
    }

    override bool exists(string id) { return db.query("SELECT 1 FROM files WHERE id = $1", id).rows.length > 0; }

    override StoredFile get(string id)
    {
        auto r = db.query(cols ~ " WHERE id = $1", id).rows;
        if (!r.length)
            throw new Exception("Datei nicht gefunden");
        return fromRow(r[0]);
    }

    override void save(StoredFile f)
    {
        db.query("INSERT INTO files(id, scope, owner, folder, filename, mime, size, uploader, created_at, storage_key) "
                 ~ "VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) "
                 ~ "ON CONFLICT(id) DO UPDATE SET folder=excluded.folder, filename=excluded.filename, size=excluded.size",
                 f.id, (cast(int) f.scope_).to!string, f.owner, f.folder, f.filename, f.mime, f.size.to!string,
                 f.uploader, iso(f.createdAt), f.storageKey);
    }

    override void remove(string id) { db.query("DELETE FROM files WHERE id = $1", id); }

    override long usage(FileScope sc, string owner)
    {
        return db.query("SELECT COALESCE(SUM(size), 0) FROM files WHERE scope = $1 AND owner = $2",
                        (cast(int) sc).to!string, owner).rows[0][0].to!long;
    }
}

// ======================================================================
final class PgSpaceRepository : SpaceRepository
{
    private PgDb db;
    this(PgDb db) { this.db = db; }

    private Space fromRow(string[] r)
    {
        auto s = Space(r[0], r[1], r[2], r[3] != "0");
        foreach (m; db.query("SELECT username, role FROM members WHERE space_key = $1", s.key).rows)
            s.members[m[0]] = cast(Role) m[1].to!int;
        return s;
    }

    private enum cols = "SELECT space_key, name, description, public_read FROM spaces";

    override Space[] all()
    {
        Space[] r;
        foreach (row; db.query(cols ~ " ORDER BY space_key").rows)
            r ~= fromRow(row);
        return r;
    }

    override bool exists(string key) { return db.query("SELECT 1 FROM spaces WHERE space_key = $1", key).rows.length > 0; }

    override Space get(string key)
    {
        auto r = db.query(cols ~ " WHERE space_key = $1", key).rows;
        if (!r.length)
            throw new Exception("Space nicht gefunden");
        return fromRow(r[0]);
    }

    override void save(Space s)
    {
        db.tx({
            db.query("INSERT INTO spaces(space_key, name, description, public_read) VALUES($1,$2,$3,$4) "
                     ~ "ON CONFLICT(space_key) DO UPDATE SET name=excluded.name, "
                     ~ "description=excluded.description, public_read=excluded.public_read",
                     s.key, s.name, s.description, flag(s.publicRead));
            db.query("DELETE FROM members WHERE space_key = $1", s.key);
            foreach (user, role; s.members)
                db.query("INSERT INTO members(space_key, username, role) VALUES($1,$2,$3)",
                         s.key, user, (cast(int) role).to!string);
        });
    }
}

// ======================================================================
final class PgPageRepository : PageRepository
{
    private PgDb db;
    this(PgDb db) { this.db = db; }

    private enum pageCols = "p.id, p.space_key, p.parent_id, p.full_width, p.hide_sidebar, p.hide_toc, "
        ~ "p.icon, p.cover_id, p.view_users, p.edit_users";

    override string nextId() { return db.nextVal("page_ids"); }

    private Page pageFrom(string[] r)
    {
        Page p;
        p.id = r[0];
        p.spaceKey = r[1];
        p.parentId = r[2];
        p.layout = PageLayout(r[3] != "0", r[4] != "0", r[5] != "0", r[6], r[7]);
        p.restrictions = PageRestrictions(splitList(r[8]), splitList(r[9]));
        return p;
    }

    private Page[] listLatest(string spaceKey)
    {
        Page[] result;
        auto rows = db.query("SELECT " ~ pageCols ~ ", v.number, v.title, v.body, v.author, v.note, v.created_at "
            ~ "FROM pages p JOIN versions v ON v.page_id = p.id "
            ~ "AND v.number = (SELECT MAX(number) FROM versions WHERE page_id = p.id) "
            ~ "WHERE ($1 = '' OR p.space_key = $1) ORDER BY lower(v.title)", spaceKey).rows;
        foreach (r; rows)
        {
            auto p = pageFrom(r);
            p.versions = [PageVersion(r[10].to!int, r[11], r[12], r[13], r[14], time(r[15]))];
            result ~= p;
        }
        return result;
    }

    override Page[] all() { return listLatest(""); }
    override Page[] bySpace(string key) { return listLatest(key); }
    override bool exists(string id) { return db.query("SELECT 1 FROM pages WHERE id = $1", id).rows.length > 0; }

    override Page get(string id)
    {
        auto head = db.query("SELECT " ~ pageCols ~ " FROM pages p WHERE p.id = $1", id).rows;
        if (!head.length)
            throw new Exception("Seite nicht gefunden");
        auto p = pageFrom(head[0]);
        foreach (r; db.query("SELECT number, title, body, author, note, created_at FROM versions "
                             ~ "WHERE page_id = $1 ORDER BY number", id).rows)
            p.versions ~= PageVersion(r[0].to!int, r[1], r[2], r[3], r[4], time(r[5]));
        foreach (r; db.query("SELECT author, content, created_at FROM comments WHERE page_id = $1 ORDER BY idx", id).rows)
            p.comments ~= Comment(r[0], r[1], time(r[2]));
        return p;
    }

    private enum conflict = "Die Seite wurde zwischenzeitlich geändert – bitte neu laden und erneut speichern.";

    override void save(Page p)
    {
        db.tx({
            // Der Upsert sperrt die Zeile und serialisiert parallele Speichervorgänge derselben Seite.
            db.query("INSERT INTO pages(id, space_key, parent_id, full_width, hide_sidebar, hide_toc, icon, cover_id, "
                     ~ "view_users, edit_users) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) "
                     ~ "ON CONFLICT(id) DO UPDATE SET parent_id=excluded.parent_id, full_width=excluded.full_width, "
                     ~ "hide_sidebar=excluded.hide_sidebar, hide_toc=excluded.hide_toc, icon=excluded.icon, "
                     ~ "cover_id=excluded.cover_id, view_users=excluded.view_users, edit_users=excluded.edit_users",
                     p.id, p.spaceKey, p.parentId, flag(p.layout.fullWidth), flag(p.layout.hideSidebar),
                     flag(p.layout.hideToc), p.layout.icon, p.layout.coverId,
                     joinList(p.restrictions.viewUsers), joinList(p.restrictions.editUsers));

            string[][string] stored;
            foreach (r; db.query("SELECT number, title, body, author, note FROM versions WHERE page_id = $1", p.id).rows)
                stored[r[0]] = r[1 .. $];
            foreach (v; p.versions)
            {
                auto n = v.number.to!string;
                if (auto old = n in stored)
                {
                    if (*old != [v.title, v.body, v.author, v.note])
                        throw new DomainException(conflict); // jemand anderes hat diese Nummer vergeben
                }
                else
                    db.query("INSERT INTO versions(page_id, number, title, body, author, note, created_at) "
                             ~ "VALUES($1,$2,$3,$4,$5,$6,$7)", p.id, n, v.title, v.body, v.author, v.note, iso(v.createdAt));
            }

            string[][] cs = db.query("SELECT author, content FROM comments WHERE page_id = $1 ORDER BY idx", p.id).rows;
            auto next = db.query("SELECT COALESCE(MAX(idx) + 1, 0) FROM comments WHERE page_id = $1", p.id).rows[0][0].to!int;
            foreach (i, c; p.comments)
                if (i >= cs.length || cs[i] != [c.author, c.text]) // neu, ggf. parallel zu anderen Kommentaren
                    db.query("INSERT INTO comments(page_id, idx, author, content, created_at) VALUES($1,$2,$3,$4,$5)",
                             p.id, (next++).to!string, c.author, c.text, iso(c.createdAt));
        });
    }

    override void remove(string id) { db.query("DELETE FROM pages WHERE id = $1", id); }
}

// ======================================================================
final class PgAttachmentRepository : AttachmentRepository
{
    private PgDb db;
    this(PgDb db) { this.db = db; }

    private enum cols = "SELECT id, page_id, filename, mime, size, uploader, created_at FROM attachments";

    private Attachment fromRow(string[] r)
    {
        return Attachment(r[0], r[1], r[2], r[3], r[4].to!long, r[5], time(r[6]));
    }

    override string nextId() { return db.nextVal("attachment_ids"); }

    override Attachment[] byPage(string pageId)
    {
        Attachment[] result;
        foreach (r; db.query(cols ~ " WHERE page_id = $1 ORDER BY CAST(id AS BIGINT)", pageId).rows)
            result ~= fromRow(r);
        return result;
    }

    override bool exists(string id) { return db.query("SELECT 1 FROM attachments WHERE id = $1", id).rows.length > 0; }

    override Attachment get(string id)
    {
        auto r = db.query(cols ~ " WHERE id = $1", id).rows;
        if (!r.length)
            throw new Exception("Anhang nicht gefunden");
        return fromRow(r[0]);
    }

    override const(ubyte)[] content(string id)
    {
        auto r = db.query("SELECT data FROM attachments WHERE id = $1", id).rows;
        if (!r.length)
            throw new Exception("Anhang nicht gefunden");
        return fromBytea(r[0][0]);
    }

    override void save(Attachment a, const(ubyte)[] data)
    {
        db.query("INSERT INTO attachments(id, page_id, filename, mime, size, uploader, created_at, data) "
                 ~ "VALUES($1,$2,$3,$4,$5,$6,$7,$8)", a.id, a.pageId, a.filename, a.mime, a.size.to!string,
                 a.uploader, iso(a.createdAt), toBytea(data));
    }

    override void remove(string id) { db.query("DELETE FROM attachments WHERE id = $1", id); }
}

// ======================================================================
final class PgTemplateRepository : TemplateRepository
{
    private PgDb db;
    this(PgDb db) { this.db = db; }

    private enum cols = "id, space_key, name, description, title, body, author, created_at";

    private SpaceTemplate fromRow(string[] r)
    {
        return SpaceTemplate(r[0], r[1], r[2], r[3], r[4], r[5], r[6], time(r[7]));
    }

    override string nextId() { return db.nextVal("template_ids"); }

    override SpaceTemplate[] bySpace(string spaceKey)
    {
        SpaceTemplate[] result;
        foreach (r; db.query("SELECT " ~ cols ~ " FROM templates WHERE space_key = $1 ORDER BY lower(name)", spaceKey).rows)
            result ~= fromRow(r);
        return result;
    }

    override bool exists(string id) { return db.query("SELECT 1 FROM templates WHERE id = $1", id).rows.length > 0; }

    override SpaceTemplate get(string id)
    {
        auto r = db.query("SELECT " ~ cols ~ " FROM templates WHERE id = $1", id).rows;
        if (!r.length)
            throw new Exception("Vorlage nicht gefunden");
        return fromRow(r[0]);
    }

    override void save(SpaceTemplate t)
    {
        db.query("INSERT INTO templates(" ~ cols ~ ") VALUES($1,$2,$3,$4,$5,$6,$7,$8) "
                 ~ "ON CONFLICT(id) DO UPDATE SET name=excluded.name, description=excluded.description, "
                 ~ "title=excluded.title, body=excluded.body",
                 t.id, t.spaceKey, t.name, t.description, t.title, t.body, t.author, iso(t.createdAt));
    }

    override void remove(string id) { db.query("DELETE FROM templates WHERE id = $1", id); }
}

// ======================================================================
final class PgAuditLog : AuditLog
{
    private PgDb db;
    this(PgDb db) { this.db = db; }

    override void append(AuditEntry a)
    {
        db.query("INSERT INTO audit(at, actor, action, space_key, target, details) VALUES($1,$2,$3,$4,$5,$6)",
                 iso(a.at), a.actor, a.action, a.spaceKey, a.target, a.details);
    }

    override AuditEntry[] search(AuditFilter f, size_t limit)
    {
        AuditEntry[] result;
        foreach (r; db.query("SELECT at, actor, action, space_key, target, details FROM audit "
                             ~ "WHERE ($1 = '' OR actor = $1) AND ($2 = '' OR action = $2) AND ($3 = '' OR space_key = $3) "
                             ~ "ORDER BY id DESC LIMIT $4", f.actor, f.action, f.spaceKey, limit.to!string).rows)
            result ~= AuditEntry(time(r[0]), r[1], r[2], r[3], r[4], r[5]);
        return result;
    }
}
