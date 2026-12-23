module neko.workspace.tests.files_test;

version (unittest):

import std.algorithm : canFind, map;
import std.array : array;
import std.exception : assertThrown;

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.persistence.repositories.memory;
import neko.workspace.persistence.storages.memory;
import neko.workspace.tests.support;

private struct Fx
{
    AuthService auth;
    AdminService admin;
    WikiService wiki;
    FileService files;
    MemoryBlobStorage blobs;
    Principal root, ed, vic, olga;
}

/// Space DEV (privat): ed = editor, vic = viewer, olga = kein Mitglied. Max. 1 KB je Datei, Kontingent 2 KB.
private Fx fixture()
{
    Fx f;
    auto users = new MemoryUserRepository;
    auto roles = new MemoryRoleRepository;
    f.auth = newAuth(users, true, null, roles);
    f.admin = new AdminService(users, roles, new FakeHasher);
    f.wiki = newWiki(users);
    f.blobs = new MemoryBlobStorage;
    f.files = new FileService(f.wiki, new MemoryFileRepository, f.blobs, null, 1024, 2048);
    f.root = f.auth.register("root", "", "password1");
    f.ed = f.auth.register("eddie", "", "password1");
    f.vic = f.auth.register("vic", "", "password1");
    f.olga = f.auth.register("olga", "", "password1");
    f.wiki.createSpace(f.root, "DEV", "Dev", "", false);
    f.wiki.setMember(f.root, "DEV", "eddie", Role.editor);
    f.wiki.setMember(f.root, "DEV", "vic", Role.viewer);
    return f;
}

private immutable ubyte[] data = [1, 2, 3, 4];

unittest // persönliche Ablage: nur der Besitzer (und Administratoren)
{
    auto f = fixture();
    auto x = f.files.upload(f.ed, FileScope.user, "eddie", "", "notiz.txt", "text/plain", data);
    assert(f.files.download(f.ed, x.id).data == data);
    assertThrown!ForbiddenException(f.files.get(f.vic, x.id));
    assertThrown!UnauthorizedException(f.files.get(Principal.anon, x.id));
    assertThrown!ForbiddenException(f.files.upload(f.ed, FileScope.user, "vic", "", "x.txt", "", data));
    f.files.get(f.root, x.id); // Administrator
    assert(f.files.browse(f.ed, FileScope.user, "eddie", "").files.length == 1);
}

unittest // Space-Ablage: Leser sehen, Bearbeiter laden hoch, Fremde nicht
{
    auto f = fixture();
    auto x = f.files.upload(f.ed, FileScope.space, "DEV", "docs", "plan.pdf", "application/pdf", data);
    assert(x.folder == "docs" && x.uploader == "eddie");
    f.files.download(f.vic, x.id);
    assertThrown!ForbiddenException(f.files.download(f.olga, x.id));
    assertThrown!ForbiddenException(f.files.upload(f.vic, FileScope.space, "DEV", "", "v.txt", "", data));
    assertThrown!ForbiddenException(f.files.remove(f.vic, x.id));
    assert(f.files.canUpload(f.ed, FileScope.space, "DEV") && !f.files.canUpload(f.vic, FileScope.space, "DEV"));
}

unittest // ohne Recht files.upload kein Hochladen; files.manage erlaubt Löschen fremder Dateien
{
    auto f = fixture();
    auto x = f.files.upload(f.ed, FileScope.space, "DEV", "", "a.txt", "", data);
    f.admin.updateUser(f.root, "eddie", ["reader"], false, false, "");
    auto ed = f.auth.principalFor("eddie");
    assertThrown!ForbiddenException(f.files.upload(ed, FileScope.space, "DEV", "", "b.txt", "", data));
    f.files.rename(ed, x.id, "", "a2.txt"); // eigene Datei bleibt änderbar

    f.wiki.setMember(f.root, "DEV", "vic", Role.editor);
    assertThrown!ForbiddenException(f.files.remove(f.vic, x.id)); // fremde Datei
    f.admin.saveRole(f.root, "filemgr", "Dateiverwaltung", "", [Permission.fileManage], true);
    f.admin.updateUser(f.root, "vic", ["author", "filemgr"], false, false, "");
    f.files.remove(f.auth.principalFor("vic"), x.id);
    assert(!f.blobs.exists(x.storageKey)); // Inhalt mitgelöscht
}

unittest // Ordner, eindeutige Namen, Umbenennen/Verschieben
{
    auto f = fixture();
    f.files.upload(f.ed, FileScope.space, "DEV", "a/b", "x.txt", "", data);
    auto y = f.files.upload(f.ed, FileScope.space, "DEV", " a / b ", "x.txt", "", data);
    assert(y.folder == "a/b" && y.filename == "x (2).txt");
    f.files.upload(f.ed, FileScope.space, "DEV", "", "root.txt", "", data);
    auto top = f.files.browse(f.ed, FileScope.space, "DEV", "");
    assert(top.subfolders == ["a"] && top.files.map!(z => z.filename).array == ["root.txt"]);
    assert(f.files.browse(f.ed, FileScope.space, "DEV", "a").subfolders == ["b"]);
    assert(f.files.browse(f.ed, FileScope.space, "DEV", "a/b").files.length == 2);
    auto moved = f.files.rename(f.ed, y.id, "archiv", "y.txt");
    assert(moved.folder == "archiv" && moved.filename == "y.txt");
    assertThrown!DomainException(f.files.browse(f.ed, FileScope.space, "DEV", "../etc"));
    assertThrown!DomainException(f.files.upload(f.ed, FileScope.space, "DEV", "a/<x>", "z.txt", "", data));
}

unittest // Größenlimit und Kontingent
{
    auto f = fixture();
    auto big = new ubyte[1025];
    assertThrown!DomainException(f.files.upload(f.ed, FileScope.user, "eddie", "", "big.bin", "", big));
    assertThrown!DomainException(f.files.upload(f.ed, FileScope.user, "eddie", "", "empty.bin", "", []));
    f.files.upload(f.ed, FileScope.user, "eddie", "", "1.bin", "", new ubyte[1000]);
    f.files.upload(f.ed, FileScope.user, "eddie", "", "2.bin", "", new ubyte[1000]);
    assertThrown!DomainException(f.files.upload(f.ed, FileScope.user, "eddie", "", "3.bin", "", new ubyte[100]));
    assert(f.files.browse(f.ed, FileScope.user, "eddie", "").usage == 2000);
}

unittest // Inhalt ersetzen (draw.io speichern): Rechte, Größe, Kontingent
{
    auto f = fixture();
    auto x = f.files.upload(f.ed, FileScope.space, "DEV", "", "Plan.drawio", "application/vnd.jgraph.mxfile", cast(const(ubyte)[]) emptyDrawio);
    auto y = f.files.replaceContent(f.ed, x.id, [9, 9]);
    assert(y.size == 2 && f.files.download(f.vic, x.id).data == [9, 9]);
    assertThrown!ForbiddenException(f.files.replaceContent(f.vic, x.id, [1]));
    assertThrown!DomainException(f.files.replaceContent(f.ed, x.id, []));
    assertThrown!DomainException(f.files.replaceContent(f.ed, x.id, new ubyte[1025]));
    assert(f.files.listAll(f.vic, FileScope.space, "DEV").length == 1);
    assertThrown!ForbiddenException(f.files.listAll(f.olga, FileScope.space, "DEV"));
}
