module neko.workspace.application.services.auth;

import std.algorithm : all, canFind, sort, uniq;
import std.array : array;
import std.ascii : isAlphaNum;
import std.conv : to;
import std.range : take;
import std.string : strip;
import std.uni : toLower;

import neko.workspace.application.dtos;
import neko.workspace.application.services.audit;
import neko.workspace.domain;
import neko.workspace.ports;

@safe:

/// Registrierung, Anmeldung und Auflösung der Rechte eines Benutzers.
class AuthService
{
    private UserRepository users;
    private RoleRepository roles;
    private PasswordHasher hasher;
    private bool openRegistration;
    private AuditLog auditLog;
    private string defaultRole;

    this(UserRepository users, RoleRepository roles, PasswordHasher hasher, bool openRegistration,
         AuditLog auditLog = null, string defaultRole = "author")
    {
        this.users = users;
        this.roles = roles;
        this.hasher = hasher;
        this.openRegistration = openRegistration;
        this.auditLog = auditLog;
        this.defaultRole = defaultRole;
    }

    /// Legt fehlende eingebaute Rollen an (bestehende werden nicht verändert).
    void ensureBuiltinRoles()
    {
        foreach (r; builtinRoles())
            if (!roles.exists(r.id))
                roles.save(r);
    }

    static bool validUsername(string n)
    {
        return n.length >= 3 && n.length <= 32 && n.all!(c => isAlphaNum(c) || c == '_' || c == '-' || c == '.');
    }

    /// Der erste registrierte Benutzer wird Superuser. Neue Benutzer erhalten die Standardrolle.
    Principal register(string username, string displayName, string password)
    {
        username = toLower(username.strip);
        requireThat(validUsername(username), "Benutzername: 3–32 Zeichen (a–z, 0–9, _ - .)");
        requirePassword(password);
        bool first = users.count() == 0;
        requireThat(first || openRegistration, "Registrierung ist deaktiviert");
        requireThat(!users.exists(username), "Benutzername bereits vergeben");
        auto dn = displayName.strip;
        auto u = User(username, dn.length ? dn : username, hasher.hash(password), first,
                      roles.exists(defaultRole) ? [defaultRole] : null);
        users.save(u);
        writeAudit(auditLog, u.name, "auth.register", "", u.name, first ? "Superuser" : "");
        return principalFor(u.name);
    }

    Principal login(string username, string password)
    {
        username = toLower(username.strip);
        if (!users.exists(username) || !hasher.verify(password, users.get(username).passwordHash))
        {
            writeAudit(auditLog, "", "auth.login_failed", "", username.take(32).to!string);
            throw new DomainException("Benutzername oder Passwort falsch");
        }
        if (users.get(username).disabled)
        {
            writeAudit(auditLog, username, "auth.login_blocked", "", username);
            throw new DomainException("Dieses Benutzerkonto ist gesperrt");
        }
        writeAudit(auditLog, username, "auth.login", "", username);
        return principalFor(username);
    }

    void logout(Principal who)
    {
        if (!who.anonymous)
            writeAudit(auditLog, who.name, "auth.logout", "", who.name);
    }

    /// Ändert das eigene Passwort (altes Passwort erforderlich).
    void changePassword(Principal who, string oldPassword, string newPassword)
    {
        if (who.anonymous)
            throw new UnauthorizedException();
        auto u = users.get(who.name);
        requireThat(hasher.verify(oldPassword, u.passwordHash), "Das bisherige Passwort ist falsch");
        requirePassword(newPassword);
        u.passwordHash = hasher.hash(newPassword);
        users.save(u);
        writeAudit(auditLog, who.name, "auth.password_change", "", who.name);
    }

    string displayName(string username)
    {
        return users.exists(username) ? users.get(username).displayName : username;
    }

    /// Effektive Rechte; gesperrte oder unbekannte Benutzer werden anonym.
    Principal principalFor(string username)
    {
        if (!users.exists(username))
            return Principal.anon;
        auto u = users.get(username);
        if (u.disabled)
            return Principal.anon;
        auto p = Principal(u.name, u.admin);
        foreach (id; u.roles)
        {
            if (!roles.exists(id))
                continue;
            foreach (perm; roles.get(id).permissions)
                if (!p.permissions.canFind(perm))
                    p.permissions ~= perm;
        }
        if (p.permissions.canFind(Permission.systemAdmin))
            p.admin = true;
        p.permissions = p.permissions.sort.uniq.array;
        return p;
    }
}

package void requirePassword(string password)
{
    requireThat(password.length >= 8 && password.length <= 200, "Passwort: mindestens 8 Zeichen");
}
