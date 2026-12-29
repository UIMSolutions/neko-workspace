module neko.workspace.tests.sqlite_test;

version (unittest):

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.infrastructure.security.password;
import neko.workspace.persistence;


import std.algorithm : canFind, map;
import std.array : array;
import std.conv : to;
import std.datetime : Clock;
import std.exception : assertThrown;
import std.file : exists, remove, tempDir;
import std.path : buildPath;
import std.process : thisProcessID;

import d2sqlite3 : Database;


private SqliteDb mem() { return new SqliteDb(":memory:"); }

private void space(SqliteDb db, string key = "DEV")
{
    new SqliteSpaceRepository(db).save(Space(key, key ~ " Space", "", false));
}

private Page samplePage(string id, string spaceKey = "DEV")
{
    Page p;
    p.id = id;
    p.spaceKey = spaceKey;
    p.parentId = "";
    p.versions = [PageVersion(1, "Titel " ~ id, "Text", "ed", "Erstellt", Clock.currTime)];
    return p;
}

unittest // Spaces inkl. Mitglieder
{
    auto db = mem();
    scope (exit) db.db.close();
    auto repo = new SqliteSpaceRepository(db);
    Role[string] m = ["ed": Role.editor, "vic": Role.viewer];
    repo.save(Space("DEV", "Dev", "Beschreibung", true, m));
    repo.save(Space("AAA", "Erster", "", false));
    assert(repo.exists("DEV") && !repo.exists("XXX"));
    assert(repo.all().map!(s => s.key).array == ["AAA", "DEV"]);

    auto s = repo.get("DEV");
    assert(s.name == "Dev" && s.description == "Beschreibung" && s.publicRead);
    assert(s.members["ed"] == Role.editor && s.members["vic"] == Role.viewer);

    s.members.remove("vic");
    s.members["olga"] = Role.admin;
    repo.save(s);
    auto s2 = repo.get("DEV");
    assert(("vic" in s2.members) is null && s2.members["olga"] == Role.admin);
}

unittest // Seiten: Roundtrip, Idempotenz, Listen, Layout
{
    auto db = mem();
    scope (exit) db.db.close();
    space(db);
    auto repo = new SqlitePageRepository(db);
    assert(repo.nextId() == "1");

    auto p = samplePage("1");
    p.comments = [Comment("vic", "Hallo", Clock.currTime)];
    p.layout = PageLayout(true, true, false, "📄", "7");
    repo.save(p);
    assert(repo.nextId() == "2");

    auto got = repo.get("1");
    assert(got.spaceKey == "DEV" && got.versions.length == 1 && got.comments.length == 1);
    assert(got.versions[0].title == "Titel 1" && got.comments[0].author == "vic");
    assert(got.versions[0].createdAt.toUnixTime == p.versions[0].createdAt.toUnixTime);
    assert(got.layout == p.layout);

    got.versions ~= PageVersion(2, "Neu", "Text 2", "ed", "zweite", Clock.currTime);
    got.comments ~= Comment("ed", "Zweiter", Clock.currTime);
    repo.save(got);
    repo.save(got); // idempotent
    auto again = repo.get("1");
    assert(again.versions.length == 2 && again.comments.length == 2 && again.current.title == "Neu");

    auto listed = repo.all(); // Listen enthalten nur die aktuelle Version
    assert(listed.length == 1 && listed[0].versions.length == 1 && listed[0].current.number == 2);
    assert(listed[0].comments.length == 0);
    assert(repo.bySpace("DEV").length == 1 && repo.bySpace("LEER").length == 0);

    repo.remove("1");
    assert(!repo.exists("1"));
}

unittest // Anhänge: Binärdaten, Kaskade beim Löschen der Seite
{
    auto db = mem();
    scope (exit) db.db.close();
    space(db);
    auto pages = new SqlitePageRepository(db);
    auto atts = new SqliteAttachmentRepository(db);
    pages.save(samplePage("1"));

    ubyte[] data = [0, 1, 2, 255, 0, 42];
    assert(atts.nextId() == "1");
    atts.save(Attachment("1", "1", "bild.png", "image/png", cast(long) data.length, "ed", Clock.currTime), data);
    assert(atts.exists("1") && atts.content("1") == data);
    assert(atts.get("1").filename == "bild.png" && atts.get("1").size == 6);
    assert(atts.byPage("1").length == 1 && atts.byPage("2").length == 0);
    assert(atts.nextId() == "2");

    pages.remove("1"); // ON DELETE CASCADE
    assert(!atts.exists("1"));
}

unittest // Benutzer
{
    auto db = mem();
    scope (exit) db.db.close();
    auto repo = new SqliteUserRepository(db);
    assert(repo.count() == 0 && !repo.exists("ed"));
    repo.save(User("ed", "Ed", "hash1", false));
    repo.save(User("root", "Root", "hash2", true));
    assert(repo.count() == 2 && repo.get("ed").displayName == "Ed" && !repo.get("ed").admin);
    repo.save(User("ed", "Eddy", "hash3", true)); // Upsert
    assert(repo.count() == 2 && repo.get("ed").admin && repo.get("ed").passwordHash == "hash3");
}

unittest // Vorlagen
{
    auto db = mem();
    scope (exit) db.db.close();
    space(db);
    auto repo = new SqliteTemplateRepository(db);
    assert(repo.nextId() == "1");
    repo.save(SpaceTemplate("1", "DEV", "Zebra", "", "T", "B", "ed", Clock.currTime));
    repo.save(SpaceTemplate("2", "DEV", "Alpha", "d", "T2", "B2", "ed", Clock.currTime));
    assert(repo.bySpace("DEV").map!(t => t.name).array == ["Alpha", "Zebra"]);
    assert(repo.get("2").body == "B2" && repo.exists("1"));
    repo.remove("1");
    assert(!repo.exists("1") && repo.nextId() == "3");
}

unittest // Migration: ältere Datenbank ohne Layout-Spalten wird beim Start ergänzt
{
    auto path = buildPath(tempDir(), "neko-workspace-migration-" ~ thisProcessID.to!string ~ ".db");
    scope (exit) if (exists(path)) remove(path);
    {
        auto old = Database(path);
        scope (exit) old.close();
        old.run("CREATE TABLE pages(id TEXT PRIMARY KEY, space_key TEXT NOT NULL, parent_id TEXT NOT NULL);"
                ~ "INSERT INTO pages VALUES('9','DEV','');");
    }
    auto db = new SqliteDb(path);
    scope (exit) db.db.close();
    space(db);
    auto repo = new SqlitePageRepository(db);
    assert(repo.get("9").layout == PageLayout.init); // Altbestand: Standardlayout
    assert(repo.get("9").restrictions == PageRestrictions.init); // und keine Einschränkungen
    auto p = samplePage("10");
    p.layout = PageLayout(true, false, true, "🚀", "");
    repo.save(p);
    assert(repo.get("10").layout == p.layout);
}

unittest // Ende-zu-Ende: Services auf SQLite mit echtem Passwort-Hasher
{
    auto db = mem();
    scope (exit) db.db.close();
    auto users = new SqliteUserRepository(db);
    auto auth = new AuthService(users, new SqliteRoleRepository(db), new IteratedSha256Hasher, true);
    auth.ensureBuiltinRoles();
    auto wiki = new WikiService(new SqliteSpaceRepository(db), new SqlitePageRepository(db), users,
                                new SqliteAttachmentRepository(db), new SqliteTemplateRepository(db));
    auto admin = auth.register("admin", "", "geheimes-passwort");
    assert(auth.login("admin", "geheimes-passwort").admin);
    assertThrown!DomainException(auth.login("admin", "falsch"));

    wiki.seed();
    assert(wiki.listSpaces(admin).length == 2);
    assert(wiki.listSpaces(Principal.anon).length == 1);

    auto root = wiki.createPage(admin, "DEV", "", "Wurzel", "x");
    auto mid = wiki.createPage(admin, "DEV", root.id, "Mitte", "x");
    auto leaf = wiki.createPage(admin, "DEV", mid.id, "Blatt", "x");
    wiki.deletePage(admin, mid.id); // lädt Kinder vollständig nach, bevor sie umgehängt werden
    auto l = wiki.getPage(leaf.id, admin);
    assert(l.parentId == root.id && l.versions.length == 1);

    wiki.updatePage(admin, root.id, "Wurzel", "neu", "");
    wiki.addComment(admin, root.id, "ok");
    wiki.restoreVersion(admin, root.id, 1);
    auto r = wiki.getPage(root.id, admin);
    assert(r.versions.length == 3 && r.comments.length == 1 && r.current.body == "x");
    assert(wiki.search("wurzel", admin).length == 1);
    assert(wiki.exportSpace("DEV", admin).length >= 4);
}

unittest // Seitenbeschränkungen: Roundtrip, Listen enthalten sie
{
    auto db = mem();
    scope (exit) db.db.close();
    space(db);
    auto repo = new SqlitePageRepository(db);
    auto p = samplePage("1");
    p.restrictions = PageRestrictions(["vic", "ed"], ["ed"]);
    repo.save(p);
    assert(repo.get("1").restrictions == p.restrictions);
    assert(repo.all()[0].restrictions == p.restrictions);       // Listen brauchen sie für die Sichtbarkeitsfilter
    assert(repo.bySpace("DEV")[0].restrictions.viewUsers == ["vic", "ed"]);

    p.restrictions = PageRestrictions([], []);
    repo.save(p);
    assert(repo.get("1").restrictions.viewUsers.length == 0 && repo.get("1").restrictions.editUsers.length == 0);
}

unittest // Audit-Log: Filter, Reihenfolge, nur anhängen
{
    auto db = mem();
    scope (exit) db.db.close();
    auto log = new SqliteAuditLog(db);
    log.append(AuditEntry(Clock.currTime, "a", "page.create", "DEV", "1", "x"));
    log.append(AuditEntry(Clock.currTime, "b", "page.update", "HR", "2", "y"));
    assert(log.search(AuditFilter(), 10).map!(e => e.actor).array == ["b", "a"]);
    assert(log.search(AuditFilter("a"), 10).length == 1);
    assert(log.search(AuditFilter("", "", "HR"), 10).length == 1);
    assert(log.search(AuditFilter(), 1).length == 1);
    assertThrown(db.db.run("DELETE FROM audit;"));
    assertThrown(db.db.run("UPDATE audit SET actor = 'z';"));
    assert(log.search(AuditFilter(), 10).length == 2);
}

unittest // Rollen, Benutzer mit Rollen/Sperre und Dateiablage auf SQLite
{
    auto db = mem();
    scope (exit) db.db.close();
    auto roles = new SqliteRoleRepository(db);
    roles.save(AccessRole("team", "Team", "", [Permission.fileUpload, Permission.auditRead], false));
    assert(roles.get("team").permissions == [Permission.fileUpload, Permission.auditRead]);
    roles.save(AccessRole("team", "Team 2", "d", [], false));
    assert(roles.get("team").name == "Team 2" && roles.get("team").permissions.length == 0); // leere Liste: kein NULL
    roles.remove("team");
    assert(!roles.exists("team"));

    auto users = new SqliteUserRepository(db);
    users.save(User("ann", "Ann", "h", false, ["author", "team"], true));
    users.save(User("bo", "Bo", "h", false, null, false));
    auto ann = users.get("ann");
    assert(ann.roles == ["author", "team"] && ann.disabled && users.get("bo").roles.length == 0);
    assert(users.all().map!(u => u.name).array == ["ann", "bo"]);

    auto files = new SqliteFileRepository(db);
    auto id = files.nextId();
    files.save(StoredFile(id, FileScope.space, "DEV", "a", "x.txt", "text/plain", 10, "ann", Clock.currTime, "f1-1"));
    files.save(StoredFile(files.nextId(), FileScope.space, "DEV", "", "y.txt", "text/plain", 5, "ann", Clock.currTime, "f2-1"));
    assert(files.list(FileScope.space, "DEV").length == 2 && files.usage(FileScope.space, "DEV") == 15);
    assert(files.list(FileScope.user, "DEV").length == 0);
    auto f = files.get(id);
    f.folder = "b";
    f.filename = "z.txt";
    files.save(f);
    assert(files.get(id).folder == "b" && files.get(id).filename == "z.txt");
    files.remove(id);
    assert(!files.exists(id));
}

unittest // Migration: bestehende Benutzer bekommen die Rolle "author" und bleiben aktiv
{
    auto path = buildPath(tempDir(), "neko-workspace-migration-users-" ~ thisProcessID.to!string ~ ".db");
    scope (exit) if (exists(path)) remove(path);
    {
        auto old = Database(path);
        scope (exit) old.close();
        old.run("CREATE TABLE users(name TEXT PRIMARY KEY, display_name TEXT NOT NULL, password_hash TEXT NOT NULL, is_admin INTEGER NOT NULL);"
                ~ "INSERT INTO users VALUES('alt','Alt','h',0);");
    }
    auto db = new SqliteDb(path);
    scope (exit) db.db.close();
    auto u = new SqliteUserRepository(db).get("alt");
    assert(u.roles == ["author"] && !u.disabled);
}
