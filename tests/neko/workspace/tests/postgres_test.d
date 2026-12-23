module neko.workspace.tests.postgres_test;

version (unittest):

import neko.workspace.domain;
import neko.workspace.infrastructure.security.password : randomHex;
import neko.workspace.persistence;


import std.exception : assertThrown;
import std.datetime : Clock;
import std.process : environment;
import std.string : toUpper;


// Läuft nur, wenn NEKO_TEST_PG_URL auf eine Wegwerf-Datenbank zeigt.
unittest // PostgreSQL: Roundtrip, Konflikterkennung, parallele Kommentare, Audit
{
    auto url = environment.get("NEKO_TEST_PG_URL", "");
    if (!url.length)
        return;
    auto db = new PgDb(url);
    auto spaces = new PgSpaceRepository(db);
    auto pages = new PgPageRepository(db);
    auto atts = new PgAttachmentRepository(db);

    auto key = toUpper("T" ~ randomHex(4));
    Role[string] members = ["ed": Role.editor];
    spaces.save(Space(key, "Test", "", false, members));
    assert(spaces.get(key).members["ed"] == Role.editor);

    Page p;
    p.id = pages.nextId();
    p.spaceKey = key;
    p.versions = [PageVersion(1, "Titel", "Text mit 'Quotes' $1", "ed", "", Clock.currTime)];
    p.restrictions = PageRestrictions(["ed"], null);
    pages.save(p);
    pages.save(p); // idempotent
    auto a = pages.get(p.id);
    auto b = pages.get(p.id);
    assert(a.versions[0].body == "Text mit 'Quotes' $1" && a.restrictions.viewUsers == ["ed"]);
    assert(pages.bySpace(key).length == 1);

    a.versions ~= PageVersion(2, "A", "von A", "ed", "", Clock.currTime);
    pages.save(a);
    b.versions ~= PageVersion(2, "B", "von B", "vic", "", Clock.currTime);
    assertThrown!DomainException(pages.save(b)); // zweite Änderung geht nicht still verloren

    auto c = pages.get(p.id);
    auto d = pages.get(p.id);
    c.comments ~= Comment("ed", "eins", Clock.currTime);
    pages.save(c);
    d.comments ~= Comment("vic", "zwei", Clock.currTime);
    pages.save(d);
    assert(pages.get(p.id).comments.length == 2);

    ubyte[] data = [0, 1, 255, 0];
    auto id = atts.nextId();
    atts.save(Attachment(id, p.id, "a.bin", "application/octet-stream", 4, "ed", Clock.currTime), data);
    assert(atts.content(id) == data);

    auto log = new PgAuditLog(db);
    log.append(AuditEntry(Clock.currTime, "ed", "test", key, p.id, ""));
    assert(log.search(AuditFilter("ed", "test", key), 10).length == 1);
    assertThrown(db.script("DELETE FROM audit WHERE action = 'test'"));

    pages.remove(p.id);
    assert(!atts.exists(id));
}
