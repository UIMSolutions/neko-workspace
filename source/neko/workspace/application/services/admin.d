/// Rollen- und Rechteverwaltung: Benutzer, Zugriffsrollen, Rechtezuordnung.
module neko.workspace.application.services.admin;

import std.algorithm : all, any, canFind, filter, map, sort, uniq;
import std.array : array, join;
import std.ascii : isAlphaNum, isLower, isDigit;
import std.conv : to;
import std.string : strip;
import std.uni : toLower;

import neko.workspace.application.dtos;
import neko.workspace.application.services.audit;
import neko.workspace.application.services.auth : requirePassword;
import neko.workspace.domain;
import neko.workspace.ports;

@safe:

class AdminService
{
    private UserRepository users;
    private RoleRepository roles;
    private PasswordHasher hasher;
    private AuditLog auditLog;

    this(UserRepository users, RoleRepository roles, PasswordHasher hasher, AuditLog auditLog = null)
    {
        this.users = users;
        this.roles = roles;
        this.hasher = hasher;
        this.auditLog = auditLog;
    }

    private void require(Principal who, Permission p)
    {
        if (who.anonymous)
            throw new UnauthorizedException();
        if (!who.can(p))
            throw new ForbiddenException("Fehlendes Recht: {0}", key(p));
    }

    /// Ein Nicht-Administrator darf nur Rechte weitergeben, die er selbst besitzt.
    private bool mayGrant(Principal who, const Permission[] perms)
    {
        return who.admin || perms.all!(p => p != Permission.systemAdmin && who.permissions.canFind(p));
    }

    // ---- Benutzer --------------------------------------------------------
    UserSummary[] listUsers(Principal who)
    {
        require(who, Permission.userManage);
        return users.all().map!(u => summary(u)).array;
    }

    UserSummary getUser(Principal who, string name)
    {
        require(who, Permission.userManage);
        if (!users.exists(name))
            throw new NotFoundException("Benutzer '{0}' existiert nicht", name);
        return summary(users.get(name));
    }

    private static UserSummary summary(User u)
    {
        return UserSummary(u.name, u.displayName, u.admin, u.disabled, u.roles.dup);
    }

    private bool hasAdminPowers(User u)
    {
        return !u.disabled && (u.admin || u.roles.any!(id => roles.exists(id) && roles.get(id).grants(Permission.systemAdmin)));
    }

    /// Rollen, Sperre und Superuser-Status eines Benutzers setzen.
    void updateUser(Principal who, string name, string[] roleIds, bool disabled, bool superuser, string displayName)
    {
        require(who, Permission.userManage);
        if (!users.exists(name))
            throw new NotFoundException("Benutzer '{0}' existiert nicht", name);
        auto u = users.get(name);
        auto before = u;

        roleIds = roleIds.map!(r => r.strip).filter!(r => r.length).array.sort.uniq.array;
        foreach (id; roleIds)
            requireThat(roles.exists(id), "Rolle '{0}' existiert nicht", id);

        // Rollen, die hinzukommen oder wegfallen, muss der Handelnde selbst vergeben dürfen.
        foreach (id; roleIds.filter!(r => !u.roles.canFind(r)).array ~ u.roles.filter!(r => !roleIds.canFind(r)).array)
            if (roles.exists(id) && !mayGrant(who, roles.get(id).permissions))
                throw new ForbiddenException("Die Rolle '{0}' enthält Rechte, die du selbst nicht besitzt", id);
        if (superuser != u.admin && !who.admin)
            throw new ForbiddenException("Nur Administratoren können den Superuser-Status ändern");
        if (u.admin && !who.admin)
            throw new ForbiddenException("Nur Administratoren können Administratoren bearbeiten");
        requireThat(!(name == who.name && disabled), "Du kannst dich nicht selbst sperren");

        u.roles = roleIds;
        u.disabled = disabled;
        u.admin = superuser;
        auto dn = displayName.strip;
        if (dn.length)
        {
            requireThat(dn.length <= 80, "Anzeigename: höchstens 80 Zeichen");
            u.displayName = dn;
        }
        requireThat(users.all().any!(x => hasAdminPowers(x.name == u.name ? u : x)),
                    "Mindestens ein aktiver Administrator ist nötig");
        users.save(u);
        writeAudit(auditLog, who.name, "user.update", "", name,
                   "rollen: " ~ u.roles.join(",") ~ (u.disabled ? " | gesperrt" : "") ~ (u.admin ? " | superuser" : "")
                   ~ (before.roles != u.roles || before.disabled != u.disabled || before.admin != u.admin ? "" : " | unverändert"));
    }

    void resetPassword(Principal who, string name, string newPassword)
    {
        require(who, Permission.userManage);
        if (!users.exists(name))
            throw new NotFoundException("Benutzer '{0}' existiert nicht", name);
        auto u = users.get(name);
        if (hasAdminPowers(u) && !who.admin)
            throw new ForbiddenException("Nur Administratoren können Administratoren bearbeiten");
        requirePassword(newPassword);
        u.passwordHash = hasher.hash(newPassword);
        users.save(u);
        writeAudit(auditLog, who.name, "user.password_reset", "", name);
    }

    // ---- Rollen ----------------------------------------------------------
    /// Lesen dürfen alle, die Rollen verwalten oder zuweisen.
    AccessRole[] listRoles(Principal who)
    {
        if (who.anonymous)
            throw new UnauthorizedException();
        if (!who.can(Permission.roleManage) && !who.can(Permission.userManage))
            throw new ForbiddenException("Fehlendes Recht: {0}", key(Permission.roleManage));
        return roles.all();
    }

    AccessRole getRole(Principal who, string id)
    {
        require(who, Permission.roleManage);
        if (!roles.exists(id))
            throw new NotFoundException("Rolle '{0}' existiert nicht", id);
        return roles.get(id);
    }

    /// Anzahl Benutzer je Rolle.
    size_t[string] roleUsage(Principal who)
    {
        listRoles(who);
        size_t[string] r;
        foreach (u; users.all())
            foreach (id; u.roles)
                r[id]++;
        return r;
    }

    static bool validRoleId(string id)
    {
        return id.length >= 2 && id.length <= 32 && id.all!(c => isLower(c) || isDigit(c) || c == '-');
    }

    AccessRole saveRole(Principal who, string id, string name, string description, Permission[] perms, bool isNew)
    {
        require(who, Permission.roleManage);
        id = toLower(id.strip);
        name = name.strip;
        description = description.strip;
        perms = perms.dup.sort.uniq.array;
        requireThat(validRoleId(id), "Rollen-ID: 2–32 Zeichen (a–z, 0–9, -)");
        requireThat(name.length >= 1 && name.length <= 60, "Name der Rolle: 1–60 Zeichen");
        requireThat(description.length <= 200, "Beschreibung: höchstens 200 Zeichen");
        AccessRole r;
        if (isNew)
        {
            requireThat(!roles.exists(id), "Eine Rolle mit dieser ID existiert bereits");
            r = AccessRole(id);
        }
        else
        {
            if (!roles.exists(id))
                throw new NotFoundException("Rolle '{0}' existiert nicht", id);
            r = roles.get(id);
            if (id == "administrator")
                requireThat(perms.canFind(Permission.systemAdmin),
                            "Die Rolle 'administrator' behält immer den Vollzugriff");
        }
        auto changed = perms.filter!(p => !r.permissions.canFind(p)).array
                     ~ r.permissions.filter!(p => !perms.canFind(p)).array;
        if (!mayGrant(who, changed))
            throw new ForbiddenException("Du kannst nur Rechte vergeben oder entziehen, die du selbst besitzt");
        r.name = name;
        r.description = description;
        r.permissions = perms;
        roles.save(r);
        writeAudit(auditLog, who.name, isNew ? "role.create" : "role.update", "", id,
                   perms.map!(p => key(p)).join(","));
        return r;
    }

    void deleteRole(Principal who, string id)
    {
        auto r = getRole(who, id);
        requireThat(!r.builtin, "Eingebaute Rollen können nicht gelöscht werden");
        if (!mayGrant(who, r.permissions))
            throw new ForbiddenException("Du kannst nur Rechte vergeben oder entziehen, die du selbst besitzt");
        requireThat(users.all().any!(x => x.admin && !x.disabled) || !r.grants(Permission.systemAdmin)
                    || users.all().any!(x => !x.disabled && x.roles.any!(rid => rid != id && roles.exists(rid)
                                                   && roles.get(rid).grants(Permission.systemAdmin))),
                    "Mindestens ein aktiver Administrator ist nötig");
        foreach (u; users.all())
            if (u.roles.canFind(id))
            {
                u.roles = u.roles.filter!(x => x != id).array;
                users.save(u);
            }
        roles.remove(id);
        writeAudit(auditLog, who.name, "role.delete", "", id, r.name);
    }
}
