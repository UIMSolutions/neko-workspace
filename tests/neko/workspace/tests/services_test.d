module neko.workspace.tests.services_test;

version (unittest):

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.persistence.repositories.memory;
import neko.workspace.ports;
import neko.workspace.tests.support;


import std.algorithm : canFind, map;
import std.array : array;
import std.exception : assertThrown;


private struct Fx
{
    WikiService wiki;
    AuthService auth;
    Principal admin, ed, viewer, outsider;
}

/// Space DEV (privat): admin = globaler Admin, ed = editor, vic = viewer, olga = kein Mitglied.
private Fx fixture()
{
    Fx f;
    auto users = new MemoryUserRepository;
    f.auth = newAuth(users);
    f.wiki = newWiki(users);
    f.admin = f.auth.register("admin", "", "password1");
    f.ed = f.auth.register("eddie", "Ed", "password1");
    f.viewer = f.auth.register("vic", "", "password1");
    f.outsider = f.auth.register("olga", "", "password1");
    f.wiki.createSpace(f.admin, "dev", "Dev", "", false);
    f.wiki.setMember(f.admin, "DEV", "eddie", Role.editor);
    f.wiki.setMember(f.admin, "DEV", "vic", Role.viewer);
    return f;
}

// ---------------------------------------------------------------- Auth
unittest // erster Benutzer ist globaler Admin, Namen werden normalisiert
{
    auto auth = newAuth(new MemoryUserRepository);
    auto a = auth.register("  Admin ", "", "password1");
    auto b = auth.register("bob", "Bob", "password1");
    assert(a.name == "admin" && a.admin);
    assert(b.name == "bob" && !b.admin);
    assert(Principal.anon.anonymous && !a.anonymous);
}

unittest // Validierung bei der Registrierung
{
    auto auth = newAuth(new MemoryUserRepository);
    auth.register("alice", "", "password1");
    assertThrown!DomainException(auth.register("ab", "", "password1"));        // zu kurz
    assertThrown!DomainException(auth.register("bad name", "", "password1"));  // Leerzeichen
    assertThrown!DomainException(auth.register("bobby", "", "short"));         // Passwort zu kurz
    assertThrown!DomainException(auth.register("ALICE", "", "password1"));    // doppelt (case-insensitiv)
}

unittest // Registrierung kann gesperrt werden – nur der erste Benutzer darf sich anlegen
{
    auto auth = newAuth(new MemoryUserRepository, false);
    auth.register("first", "", "password1");
    assertThrown!DomainException(auth.register("second", "", "password1"));
}

unittest // Login
{
    auto auth = newAuth(new MemoryUserRepository);
    auth.register("carla", "", "password1");
    assert(auth.login("CARLA", "password1").name == "carla");
    assertThrown!DomainException(auth.login("carla", "falsch"));
    assertThrown!DomainException(auth.login("niemand", "password1"));
    assert(auth.principalFor("unbekannt").anonymous);
}

// ---------------------------------------------------------------- Rechte
unittest // private Spaces sind für Fremde unsichtbar und gesperrt
{
    auto f = fixture();
    assert(f.wiki.listSpaces(f.outsider).length == 0);
    assert(f.wiki.listSpaces(f.viewer).length == 1);
    assert(f.wiki.listSpaces(f.admin).length == 1);
    assertThrown!UnauthorizedException(f.wiki.getSpace("DEV", Principal.anon));
    assertThrown!ForbiddenException(f.wiki.getSpace("DEV", f.outsider));
    assertThrown!NotFoundException(f.wiki.getSpace("NOPE", f.admin));
}

unittest // öffentliche Spaces: anonym lesen ja, schreiben nein
{
    auto f = fixture();
    f.wiki.createSpace(f.ed, "PUB", "Public", "", true);
    auto p = f.wiki.createPage(f.ed, "PUB", "", "Start", "Hallo");
    assert(f.wiki.getSpace("PUB", Principal.anon).key == "PUB");
    assert(f.wiki.getPage(p.id, Principal.anon).current.title == "Start");
    assertThrown!UnauthorizedException(f.wiki.createPage(Principal.anon, "PUB", "", "X", "y"));
    assertThrown!UnauthorizedException(f.wiki.addComment(Principal.anon, p.id, "hi"));
}

unittest // Rollen: viewer liest, editor schreibt, Fremde nichts
{
    auto f = fixture();
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Start", "v1");
    assert(f.wiki.getPage(p.id, f.viewer).id == p.id);
    assertThrown!ForbiddenException(f.wiki.createPage(f.viewer, "DEV", "", "X", "y"));
    assertThrown!ForbiddenException(f.wiki.updatePage(f.viewer, p.id, "X", "y", ""));
    assertThrown!ForbiddenException(f.wiki.deletePage(f.viewer, p.id));
    assertThrown!ForbiddenException(f.wiki.getPage(p.id, f.outsider));
    assertThrown!NotFoundException(f.wiki.getPage("999", f.admin));
}

unittest // Space-Mitglieder verwalten
{
    auto f = fixture();
    assertThrown!ForbiddenException(f.wiki.setMember(f.viewer, "DEV", "olga", Role.viewer)); // kein Space-Admin
    assertThrown!DomainException(f.wiki.setMember(f.admin, "DEV", "gibtsnicht", Role.viewer));
    f.wiki.setMember(f.admin, "DEV", "olga", Role.viewer);
    assert(f.wiki.listSpaces(f.outsider).length == 1);
    f.wiki.setMember(f.admin, "DEV", "olga", Role.none); // entfernen
    assert(f.wiki.listSpaces(f.outsider).length == 0);
}

unittest // der letzte Space-Admin kann sich nicht selbst entfernen (globale Admins schon)
{
    auto f = fixture();
    f.wiki.createSpace(f.ed, "ED", "Eds Space", "", false); // ed wird dort Space-Admin
    assertThrown!DomainException(f.wiki.setMember(f.ed, "ED", "eddie", Role.viewer));
    f.wiki.setMember(f.ed, "ED", "vic", Role.admin);
    f.wiki.setMember(f.ed, "ED", "eddie", Role.viewer); // jetzt gibt es noch einen Admin
}

unittest // Sichtbarkeit umschalten
{
    auto f = fixture();
    f.wiki.setPublicRead(f.admin, "DEV", true);
    assert(f.wiki.getSpace("DEV", Principal.anon).publicRead);
    assertThrown!ForbiddenException(f.wiki.setPublicRead(f.viewer, "DEV", false));
}

// ---------------------------------------------------------------- Seiten
unittest // Seiten anlegen, Elternprüfung
{
    auto f = fixture();
    f.wiki.createSpace(f.admin, "HR", "Personal", "", false);
    auto root = f.wiki.createPage(f.ed, "DEV", "", "Wurzel", "x");
    auto kid = f.wiki.createPage(f.ed, "DEV", root.id, "Kind", "y");
    assert(kid.parentId == root.id);
    assert(f.wiki.children(root.id, f.ed).length == 1);
    assert(f.wiki.ancestors(kid.id, f.ed).map!(a => a.id).array == [root.id]);
    auto other = f.wiki.createPage(f.admin, "HR", "", "Fremd", "z");
    assertThrown!DomainException(f.wiki.createPage(f.ed, "DEV", other.id, "Falsch", "x")); // Eltern in anderem Space
    assertThrown!DomainException(f.wiki.createPage(f.ed, "DEV", "", "   ", "x"));          // leerer Titel
}

unittest // Versionen und Wiederherstellen
{
    auto f = fixture();
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Start", "v1");
    f.wiki.updatePage(f.ed, p.id, "Start", "v2", "zweite");
    auto q = f.wiki.getPage(p.id, f.ed);
    assert(q.versions.length == 2 && q.current.body == "v2" && q.current.number == 2 && q.current.author == "eddie");
    f.wiki.restoreVersion(f.ed, p.id, 1);
    q = f.wiki.getPage(p.id, f.ed);
    assert(q.versions.length == 3 && q.current.body == "v1" && q.current.note.canFind("Version 1"));
    assertThrown!DomainException(f.wiki.restoreVersion(f.ed, p.id, 42));
}

unittest // Löschen hängt Kindseiten eine Ebene höher
{
    auto f = fixture();
    auto root = f.wiki.createPage(f.ed, "DEV", "", "Wurzel", "x");
    auto mid = f.wiki.createPage(f.ed, "DEV", root.id, "Mitte", "x");
    auto leaf = f.wiki.createPage(f.ed, "DEV", mid.id, "Blatt", "x");
    f.wiki.deletePage(f.ed, mid.id);
    assert(f.wiki.getPage(leaf.id, f.ed).parentId == root.id);
    assertThrown!NotFoundException(f.wiki.getPage(mid.id, f.ed));
    assert(f.wiki.getPage(leaf.id, f.ed).versions.length == 1); // Verlauf der Kinder bleibt erhalten
}

unittest // Kommentare: Autor ist immer der angemeldete Benutzer
{
    auto f = fixture();
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Start", "x");
    f.wiki.addComment(f.viewer, p.id, "  Danke!  ");
    auto c = f.wiki.getPage(p.id, f.ed).comments;
    assert(c.length == 1 && c[0].author == "vic" && c[0].text == "Danke!");
    assertThrown!DomainException(f.wiki.addComment(f.viewer, p.id, "   "));
    assertThrown!ForbiddenException(f.wiki.addComment(f.outsider, p.id, "hi"));
}

unittest // Suche respektiert Sichtbarkeit
{
    auto f = fixture();
    f.wiki.createSpace(f.admin, "HR", "Personal", "", false);
    f.wiki.createPage(f.admin, "HR", "", "Gehälter", "streng GEHEIM");
    f.wiki.createPage(f.ed, "DEV", "", "Doku", "nichts Besonderes");
    assert(f.wiki.search("geheim", f.admin).length == 1);
    assert(f.wiki.search("geheim", f.ed).length == 0);
    assert(f.wiki.search("doku", f.viewer).length == 1);
    assert(f.wiki.search("doku", f.outsider).length == 0);
    assert(f.wiki.search("   ", f.admin).length == 0);
}

// ---------------------------------------------------------------- Anhänge
unittest // Upload, Dateinamen, Limits, Rechte
{
    auto f = fixture();
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Start", "x");
    ubyte[] data = [1, 2, 3];
    auto a = f.wiki.addAttachment(f.ed, p.id, "../../evil name.png", "image/png", data);
    assert(a.filename == "evil name.png" && a.size == 3 && a.uploader == "eddie");
    assert(f.wiki.downloadAttachment(a.id, f.viewer).data == data);
    assert(f.wiki.listAttachments(p.id, f.viewer).length == 1);
    assertThrown!ForbiddenException(f.wiki.addAttachment(f.viewer, p.id, "x.png", "image/png", data));
    assertThrown!ForbiddenException(f.wiki.downloadAttachment(a.id, f.outsider));
    assertThrown!DomainException(f.wiki.addAttachment(f.ed, p.id, "leer.txt", "text/plain", []));
    assertThrown!DomainException(f.wiki.addAttachment(f.ed, p.id, "gross.bin", "", new ubyte[maxAttachmentBytes + 1]));
    assertThrown!ForbiddenException(f.wiki.deleteAttachment(f.viewer, a.id));
    f.wiki.deleteAttachment(f.ed, a.id);
    assertThrown!NotFoundException(f.wiki.downloadAttachment(a.id, f.ed));
}

unittest // Dateiname wird bereinigt, MIME-Fallback
{
    auto f = fixture();
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Start", "x");
    ubyte[] data = [1];
    auto a = f.wiki.addAttachment(f.ed, p.id, `C:\temp\a"b<c>.txt`, "", data);
    assert(a.filename == "a_b_c_.txt");
    assert(a.mime == "application/octet-stream");
}

unittest // isInlineImage
{
    assert(isInlineImage("image/png") && isInlineImage(" IMAGE/JPEG "));
    assert(!isInlineImage("image/svg+xml") && !isInlineImage("text/html"));
}

// ---------------------------------------------------------------- Layout
unittest // Layout speichern, Titelbild nur aus Bild-Anhängen der Seite
{
    auto f = fixture();
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Start", "x");
    auto q = f.wiki.createPage(f.ed, "DEV", "", "Andere", "x");
    ubyte[] data = [1];
    auto img = f.wiki.addAttachment(f.ed, p.id, "bild.png", "image/png", data);
    auto txt = f.wiki.addAttachment(f.ed, p.id, "doc.txt", "text/plain", data);
    auto foreign = f.wiki.addAttachment(f.ed, q.id, "x.png", "image/png", data);

    f.wiki.setLayout(f.ed, p.id, PageLayout(true, true, false, "📄", img.id));
    auto l = f.wiki.getPage(p.id, f.viewer).layout;
    assert(l.fullWidth && l.hideSidebar && !l.hideToc && l.icon == "📄" && l.coverId == img.id);

    assertThrown!DomainException(f.wiki.setLayout(f.ed, p.id, PageLayout(false, false, false, "", txt.id)));
    assertThrown!DomainException(f.wiki.setLayout(f.ed, p.id, PageLayout(false, false, false, "", foreign.id)));
    assertThrown!DomainException(f.wiki.setLayout(f.ed, p.id, PageLayout(false, false, false, "12345678901234567", "")));
    assertThrown!ForbiddenException(f.wiki.setLayout(f.viewer, p.id, PageLayout.init));

    f.wiki.deleteAttachment(f.ed, img.id); // Titelbild weg -> Layout zurückgesetzt
    assert(f.wiki.getPage(p.id, f.ed).layout.coverId == "");
}

// ---------------------------------------------------------------- Vorlagen
unittest // Eigene Vorlagen
{
    auto f = fixture();
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Protokoll {{datum}}", "## Teilnehmer\n{{autor}}");
    auto t = f.wiki.saveTemplateFromPage(f.ed, p.id, "Protokoll", "für Besprechungen");
    assert(t.title == "Protokoll {{datum}}" && t.author == "eddie");
    assertThrown!DomainException(f.wiki.saveTemplateFromPage(f.ed, p.id, "Protokoll", "")); // Name doppelt
    assertThrown!DomainException(f.wiki.saveTemplateFromPage(f.ed, p.id, "   ", ""));
    assertThrown!ForbiddenException(f.wiki.listTemplates("DEV", f.viewer));                 // nur Editoren
    assert(f.wiki.listTemplates("DEV", f.ed).length == 1);
    assert(f.wiki.getTemplate(t.id, f.ed).body.canFind("{{autor}}"));
    assertThrown!ForbiddenException(f.wiki.deleteTemplate(f.viewer, t.id));
    f.wiki.deleteTemplate(f.ed, t.id);
    assert(f.wiki.listTemplates("DEV", f.ed).length == 0);
    assertThrown!NotFoundException(f.wiki.getTemplate(t.id, f.ed));
}

unittest // Eingebaute Vorlagen: Platzhalter werden ersetzt
{
    PageTemplate t;
    assert(findTemplate("besprechung", "2026-12-20", t));
    assert(t.title == "Besprechung 2026-12-20" && !t.body.canFind("{{datum}}"));
    assert(!findTemplate("gibtsnicht", "2026-12-20", t));
    assert(pageTemplates().length >= 5 && pageTemplates()[0].id == "leer");
}

// ---------------------------------------------------------------- Export
unittest // Export spiegelt den Seitenbaum
{
    auto f = fixture();
    auto root = f.wiki.createPage(f.ed, "DEV", "", "Übersicht", "Inhalt");
    auto kid = f.wiki.createPage(f.ed, "DEV", root.id, "Kapitel/1", "Text");
    auto paths = f.wiki.exportSpace("DEV", f.viewer).map!(e => e.path).array;
    assert(paths.canFind("Übersicht-" ~ root.id ~ ".md"));
    assert(paths.canFind("Übersicht-" ~ root.id ~ "/1-" ~ kid.id ~ ".md")); // '/' im Titel wird bereinigt
    auto one = f.wiki.exportPage(root.id, f.viewer);
    assert(one.path == "Übersicht.md" && one.content == "# Übersicht\n\nInhalt\n");
    assertThrown!ForbiddenException(f.wiki.exportSpace("DEV", f.outsider));
}

// ---------------------------------------------------------------- Seed
unittest // Beispieldaten sind idempotent und respektieren Sichtbarkeit
{
    auto users = new MemoryUserRepository;
    auto wiki = newWiki(users);
    wiki.seed();
    wiki.seed();
    auto admin = Principal("root", true);
    assert(wiki.listSpaces(admin).length == 2);
    assert(wiki.listSpaces(Principal.anon).length == 1); // nur DEV ist öffentlich
    assert(wiki.pagesOfSpace("DEV", Principal.anon).length == 3);
}

// ---------------------------------------------------------------- Seitenberechtigungen
private Principal addEditor(Fx f, string name)
{
    auto p = f.auth.register(name, "", "password1");
    f.wiki.setMember(f.admin, "DEV", name, Role.editor);
    return p;
}

unittest // Lesebeschränkung: wirkt auf Seite, Unterseiten, Listen, Suche, Export und Anhänge
{
    auto f = fixture();
    auto eve = addEditor(f, "eve");
    auto root = f.wiki.createPage(f.ed, "DEV", "", "Intern", "geheimtext");
    auto kid = f.wiki.createPage(f.ed, "DEV", root.id, "Kind", "geheimkind");
    f.wiki.createPage(f.ed, "DEV", "", "Offen", "für alle");
    ubyte[] data = [1];
    auto att = f.wiki.addAttachment(f.ed, root.id, "a.png", "image/png", data);

    f.wiki.setRestrictions(f.ed, root.id, ["vic"], []);
    assert(f.wiki.getPage(root.id, f.ed).restrictions.viewUsers == ["vic", "eddie"]); // Setzender bleibt Leser

    assert(f.wiki.getPage(root.id, f.viewer).id == root.id);
    assert(f.wiki.getPage(kid.id, f.viewer).id == kid.id);              // Unterseite erbt die Beschränkung
    assertThrown!ForbiddenException(f.wiki.getPage(root.id, eve));
    assertThrown!ForbiddenException(f.wiki.getPage(kid.id, eve));
    assertThrown!ForbiddenException(f.wiki.downloadAttachment(att.id, eve));
    assertThrown!ForbiddenException(f.wiki.updatePage(eve, root.id, "x", "y", ""));
    assertThrown!ForbiddenException(f.wiki.children(root.id, eve));
    assert(f.wiki.getPage(root.id, f.admin).id == root.id);             // globale Admins sind ausgenommen

    assert(f.wiki.pagesOfSpace("DEV", eve).map!(p => p.current.title).array == ["Offen"]);
    assert(f.wiki.pagesOfSpace("DEV", f.viewer).length == 3);
    assert(f.wiki.children(root.id, f.viewer).length == 1);
    assert(f.wiki.search("geheim", eve).length == 0);
    assert(f.wiki.search("geheim", f.viewer).length == 2);
    assert(f.wiki.exportSpace("DEV", eve).length == 1);
    assert(f.wiki.exportSpace("DEV", f.viewer).length == 3);
    assertThrown!UnauthorizedException(f.wiki.getPage(root.id, Principal.anon));
}

unittest // Bearbeitungsbeschränkung: lesen bleibt erlaubt, Unterseiten erben
{
    auto f = fixture();
    auto eve = addEditor(f, "eve");
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Richtlinie", "v1");
    f.wiki.setRestrictions(f.ed, p.id, [], ["eddie"]);

    assert(f.wiki.getPage(p.id, eve).id == p.id);
    assert(f.wiki.canEditPage(f.wiki.getPage(p.id, f.ed), f.ed));
    assert(!f.wiki.canEditPage(f.wiki.getPage(p.id, eve), eve));
    assert(!f.wiki.canEditPage(f.wiki.getPage(p.id, f.viewer), f.viewer));  // Space-Rolle reicht ohnehin nicht
    assertThrown!ForbiddenException(f.wiki.updatePage(eve, p.id, "X", "y", ""));
    assertThrown!ForbiddenException(f.wiki.createPage(eve, "DEV", p.id, "Kind", "x"));
    assertThrown!ForbiddenException(f.wiki.setRestrictions(eve, p.id, [], []));
    assertThrown!ForbiddenException(f.wiki.deletePage(eve, p.id));
    assertThrown!ForbiddenException(f.wiki.setLayout(eve, p.id, PageLayout.init));

    f.wiki.updatePage(f.ed, p.id, "Richtlinie", "v2", "");
    assert(f.wiki.getPage(p.id, f.ed).restrictions.editUsers == ["eddie"]);      // bleibt über Versionen erhalten
    auto kid = f.wiki.createPage(f.ed, "DEV", p.id, "Kind", "x");
    assertThrown!ForbiddenException(f.wiki.updatePage(eve, kid.id, "K", "y", "")); // geerbt

    f.wiki.setRestrictions(f.admin, p.id, [], []);                            // Space-Admin hebt auf
    f.wiki.updatePage(eve, p.id, "Richtlinie", "v3", "");
    f.wiki.updatePage(eve, kid.id, "Kind", "z", "");
}

unittest // Validierung, Normalisierung, Selbstschutz
{
    auto f = fixture();
    auto p = f.wiki.createPage(f.ed, "DEV", "", "Seite", "x");
    assertThrown!DomainException(f.wiki.setRestrictions(f.ed, p.id, ["gibtsnicht"], []));
    assertThrown!DomainException(f.wiki.setRestrictions(f.ed, p.id, ["vic"], ["olga"])); // Bearbeiter nicht in Leseliste
    f.wiki.setRestrictions(f.ed, p.id, [" VIC ", "vic", ""], []);
    assert(f.wiki.getPage(p.id, f.ed).restrictions.viewUsers == ["vic", "eddie"]);
    f.wiki.setRestrictions(f.ed, p.id, [], []);
    assert(f.wiki.getPage(p.id, f.admin).restrictions.viewUsers.length == 0);
    assertThrown!ForbiddenException(f.wiki.setRestrictions(f.viewer, p.id, ["vic"], [])); // nur Editoren
}

unittest // Seite mit Einschränkungen und Unterseiten kann erst nach Aufheben gelöscht werden
{
    auto f = fixture();
    auto root = f.wiki.createPage(f.ed, "DEV", "", "Wurzel", "x");
    auto kid = f.wiki.createPage(f.ed, "DEV", root.id, "Kind", "x");
    f.wiki.setRestrictions(f.ed, root.id, ["vic"], []);
    assertThrown!DomainException(f.wiki.deletePage(f.ed, root.id));
    f.wiki.setRestrictions(f.ed, root.id, [], []);
    f.wiki.deletePage(f.ed, root.id);
    assert(f.wiki.getPage(kid.id, f.ed).parentId == "");
}

// ---------------------------------------------------------------- Audit-Log
unittest // Änderungen und Anmeldungen werden protokolliert, nur globale Admins lesen
{
    auto users = new MemoryUserRepository;
    auto log = new MemoryAuditLog;
    auto auth = newAuth(users, true, log);
    auto wiki = newWiki(users, log);
    auto admin = auth.register("admin", "", "password1");
    auto bob = auth.register("bob", "", "password1");
    assertThrown!DomainException(auth.login("bob", "falsches-passwort"));
    wiki.createSpace(admin, "DEV", "Dev", "", false);
    auto p = wiki.createPage(admin, "DEV", "", "Start", "geheimer inhalt");
    wiki.updatePage(admin, p.id, "Start", "neu", "");
    wiki.deletePage(admin, p.id);

    auto actions = wiki.readAudit(admin, AuditFilter()).map!(a => a.action).array;
    foreach (expected; ["auth.register", "auth.login_failed", "space.create", "page.create", "page.update", "page.delete"])
        assert(actions.canFind(expected), expected);
    assert(actions[0] == "page.delete"); // neueste zuerst
    assert(wiki.readAudit(admin, AuditFilter("", "page.create", "DEV")).length == 1);
    foreach (a; log.entries) // weder Passwörter noch Seiteninhalte
        assert(!a.details.canFind("falsches-passwort") && !a.details.canFind("geheimer inhalt"));
    assertThrown!ForbiddenException(wiki.readAudit(bob, AuditFilter()));
    assertThrown!UnauthorizedException(wiki.readAudit(Principal.anon, AuditFilter()));
}
