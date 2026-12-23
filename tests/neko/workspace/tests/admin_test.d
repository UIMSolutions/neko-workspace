module neko.workspace.tests.admin_test;

version (unittest):

import std.algorithm : canFind, map;
import std.array : array;
import std.exception : assertThrown;

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.persistence.repositories.memory;
import neko.workspace.tests.support;

private struct Fx
{
    AuthService auth;
    AdminService admin;
    WikiService wiki;
    MemoryRoleRepository roles;
    Principal root, bob, carol;
}

/// root = Superuser, bob/carol = Standardrolle "author".
private Fx fixture()
{
    Fx f;
    auto users = new MemoryUserRepository;
    f.roles = new MemoryRoleRepository;
    f.auth = newAuth(users, true, null, f.roles);
    f.admin = new AdminService(users, f.roles, new FakeHasher);
    f.wiki = newWiki(users);
    f.root = f.auth.register("root", "", "password1");
    f.bob = f.auth.register("bob", "", "password1");
    f.carol = f.auth.register("carol", "", "password1");
    return f;
}

unittest // eingebaute Rollen und Standardrolle
{
    auto f = fixture();
    assert(f.roles.all().map!(r => r.id).array == ["administrator", "author", "reader"]);
    assert(f.root.admin && f.root.can(Permission.userManage));
    assert(!f.bob.admin && f.bob.can(Permission.spaceCreate) && f.bob.can(Permission.fileUpload));
    assert(!f.bob.can(Permission.userManage) && !f.bob.can(Permission.auditRead));
    assert(!Principal.anon.can(Permission.spaceCreate));
}

unittest // Rechte wirken: ohne space.create kein Space, ohne audit.read kein Audit-Log
{
    auto f = fixture();
    f.admin.updateUser(f.root, "bob", ["reader"], false, false, "");
    auto bob = f.auth.principalFor("bob");
    assertThrown!ForbiddenException(f.wiki.createSpace(bob, "BOB", "Bob", "", false));
    assertThrown!ForbiddenException(f.wiki.readAudit(bob, AuditFilter()));
    f.admin.saveRole(f.root, "auditor", "Prüfer", "", [Permission.auditRead], true);
    f.admin.updateUser(f.root, "bob", ["reader", "auditor"], false, false, "");
    f.wiki.readAudit(f.auth.principalFor("bob"), AuditFilter()); // jetzt erlaubt
}

unittest // Rolle mit system.admin macht zum Administrator; Sperren entzieht alle Rechte
{
    auto f = fixture();
    f.admin.updateUser(f.root, "bob", ["administrator"], false, false, "");
    assert(f.auth.principalFor("bob").admin);
    f.admin.updateUser(f.root, "bob", ["author"], true, false, "");
    assert(f.auth.principalFor("bob").anonymous);
    assertThrown!DomainException(f.auth.login("bob", "password1")); // gesperrt
}

unittest // keine Rechteausweitung durch Benutzerverwalter
{
    auto f = fixture();
    f.admin.saveRole(f.root, "usermgr", "Benutzerverwaltung", "", [Permission.userManage], true);
    f.admin.updateUser(f.root, "bob", ["usermgr"], false, false, "");
    auto bob = f.auth.principalFor("bob");
    f.admin.listUsers(bob);
    // eigene Rechte darf er weitergeben ...
    f.admin.updateUser(bob, "carol", ["author", "usermgr"], false, false, "");
    // ... aber keine Rolle mit Rechten, die er nicht hat (author enthält space.create)
    assertThrown!ForbiddenException(f.admin.updateUser(bob, "carol", ["administrator"], false, false, ""));
    assertThrown!ForbiddenException(f.admin.updateUser(bob, "bob", ["usermgr", "author"], false, false, ""));
    // Superuser-Status und Administratoren sind tabu
    assertThrown!ForbiddenException(f.admin.updateUser(bob, "carol", ["author", "usermgr"], false, true, ""));
    assertThrown!ForbiddenException(f.admin.updateUser(bob, "root", [], true, true, ""));
    assertThrown!ForbiddenException(f.admin.resetPassword(bob, "root", "newpassword"));
    // Rollen verwalten darf er gar nicht
    assertThrown!ForbiddenException(f.admin.saveRole(bob, "x", "X", "", [], true));
}

unittest // Rollenverwalter dürfen nur eigene Rechte in Rollen packen
{
    auto f = fixture();
    f.admin.saveRole(f.root, "rolemgr", "Rollenverwaltung", "", [Permission.roleManage, Permission.fileUpload], true);
    f.admin.updateUser(f.root, "bob", ["rolemgr"], false, false, "");
    auto bob = f.auth.principalFor("bob");
    f.admin.saveRole(bob, "uploader", "Upload", "", [Permission.fileUpload], true);
    assertThrown!ForbiddenException(f.admin.saveRole(bob, "evil", "Evil", "", [Permission.systemAdmin], true));
    assertThrown!ForbiddenException(f.admin.saveRole(bob, "uploader", "Upload", "", [Permission.auditRead], false));
    assertThrown!WikiException(f.admin.deleteRole(bob, "administrator"));
}

unittest // Schutzregeln: letzter Administrator, Selbstsperre, eingebaute Rollen, Validierung
{
    auto f = fixture();
    assertThrown!DomainException(f.admin.updateUser(f.root, "root", [], false, false, "")); // letzter Admin
    assertThrown!DomainException(f.admin.updateUser(f.root, "root", [], true, true, ""));   // selbst sperren
    f.admin.updateUser(f.root, "bob", ["administrator"], false, false, "");
    f.admin.updateUser(f.root, "root", ["author"], false, false, ""); // jetzt ok: bob ist Admin
    assertThrown!DomainException(f.admin.deleteRole(f.auth.principalFor("bob"), "author"));   // eingebaut
    assertThrown!DomainException(f.admin.saveRole(f.root, "administrator", "A", "", [], false)); // Vollzugriff bleibt
    assertThrown!DomainException(f.admin.saveRole(f.root, "Bad ID", "x", "", [], true));
    assertThrown!DomainException(f.admin.saveRole(f.root, "author", "x", "", [], true));  // existiert
    assertThrown!DomainException(f.admin.updateUser(f.root, "carol", ["nope"], false, false, ""));
    assertThrown!NotFoundException(f.admin.getUser(f.root, "nobody"));
}

unittest // Rolle löschen entzieht sie allen Benutzern
{
    auto f = fixture();
    f.admin.saveRole(f.root, "team", "Team", "", [Permission.fileUpload], true);
    f.admin.updateUser(f.root, "carol", ["team"], false, false, "");
    assert(f.admin.roleUsage(f.root)["team"] == 1);
    f.admin.deleteRole(f.root, "team");
    assert(!f.admin.getUser(f.root, "carol").roles.canFind("team"));
    assertThrown!NotFoundException(f.admin.getRole(f.root, "team"));
}

unittest // Passwörter: eigenes ändern, durch Verwalter zurücksetzen
{
    auto f = fixture();
    assertThrown!DomainException(f.auth.changePassword(f.bob, "falsch", "newpassword"));
    assertThrown!DomainException(f.auth.changePassword(f.bob, "password1", "kurz"));
    f.auth.changePassword(f.bob, "password1", "newpassword");
    f.auth.login("bob", "newpassword");
    f.admin.resetPassword(f.root, "bob", "resetpass1");
    f.auth.login("bob", "resetpass1");
    assertThrown!UnauthorizedException(f.auth.changePassword(Principal.anon, "a", "b"));
}
