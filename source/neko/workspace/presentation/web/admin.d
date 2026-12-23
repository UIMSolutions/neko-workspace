/// Verwaltung: Benutzer, Zugriffsrollen mit Rechte-Matrix, Audit-Log.
module neko.workspace.presentation.web.admin;

import std.algorithm : canFind, map;
import std.array : appender, array, join;
import std.conv : to;
import std.string : strip;

import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.http.status : HTTPStatus;

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.presentation.web.base;
import neko.workspace.presentation.web.helpers;
import neko.workspace.presentation.web.i18n;
import neko.workspace.presentation.web.wiki : jsq;

@safe:

class AdminController : WebBase
{
    this(URLRouter r, WebServices s)
    {
        super(s);
        r.get("/admin", (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/admin/users", HTTPStatus.seeOther); });
        r.get("/admin/users", wrap(&usersPage));
        r.get("/admin/users/:name", wrap(&userForm));
        r.post("/admin/users/:name", wrap(&saveUser));
        r.post("/admin/users/:name/password", wrap(&resetPassword));
        r.get("/admin/roles", wrap(&rolesPage));
        r.get("/admin/roles/new", wrap(&newRoleForm));
        r.post("/admin/roles", wrap(&createRole));
        r.get("/admin/roles/:id", wrap(&roleForm));
        r.post("/admin/roles/:id", wrap(&updateRole));
        r.post("/admin/roles/:id/delete", wrap(&deleteRole));
        r.get("/admin/audit", wrap(&auditPage));
        r.get("/admin/audit.csv", wrap(&auditCsv));
    }

    private PageOpts opts(string section) { return PageOpts("", true, "", "", section, "", true); }

    // ---- Benutzer --------------------------------------------------------
    void usersPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto users = s.admin.listUsers(c.who);
        string[string] roleNames;
        foreach (r; s.admin.listRoles(c.who))
            roleNames[r.id] = roleName(c, r);
        auto filter = req.query.get("q", "").strip;
        auto o = appender!string;
        o.put(`<div class="d-flex flex-wrap justify-content-between gap-2 mb-3"><h2 class="mb-0">` ~ c.t("Benutzer") ~ ` <span class="text-secondary">(`
            ~ users.length.to!string ~ `)</span></h2><form method="get" action="/admin/users" class="d-flex gap-2"><input class="form-control" type="search" name="q" value="`
            ~ e(filter) ~ `" placeholder="` ~ c.t("Benutzer suchen…") ~ `" aria-label="` ~ c.t("Benutzer suchen…") ~ `"><button class="btn">` ~ c.t("Filtern")
            ~ `</button></form></div>`);
        o.put(`<div class="card"><div class="table-responsive"><table class="table table-vcenter card-table"><thead><tr><th>` ~ c.t("Benutzername") ~ `</th><th>`
            ~ c.t("Anzeigename") ~ `</th><th>` ~ c.t("Rollen") ~ `</th><th>` ~ c.t("Status") ~ `</th><th></th></tr></thead><tbody>`);
        foreach (u; users)
        {
            if (filter.length && !u.name.canFind(filter) && !u.displayName.canFind(filter))
                continue;
            o.put(`<tr><td><a href="/admin/users/` ~ e(u.name) ~ `">` ~ e(u.name) ~ `</a></td><td>` ~ e(u.displayName) ~ `</td><td>`);
            if (u.admin)
                o.put(`<span class="badge bg-red-lt me-1">Superuser</span>`);
            foreach (id; u.roles)
                o.put(`<span class="badge bg-blue-lt me-1">` ~ e(roleNames.get(id, id)) ~ `</span>`);
            o.put(`</td><td>` ~ (u.disabled ? `<span class="badge bg-secondary-lt">` ~ c.t("gesperrt") ~ `</span>`
                                            : `<span class="badge bg-green-lt">` ~ c.t("aktiv") ~ `</span>`)
                ~ `</td><td class="text-end"><a class="btn btn-sm" href="/admin/users/` ~ e(u.name) ~ `">` ~ c.t("Bearbeiten") ~ `</a></td></tr>`);
        }
        o.put(`</tbody></table></div></div>`);
        page(res, c, c.t("Benutzer"), o.data, opts("admin.users"));
    }

    void userForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto u = s.admin.getUser(c.who, req.params["name"]);
        auto roles = s.admin.listRoles(c.who);
        auto n = e(u.name);
        auto o = appender!string;
        o.put(`<ol class="breadcrumb mb-2"><li class="breadcrumb-item"><a href="/admin/users">` ~ c.t("Benutzer") ~ `</a></li><li class="breadcrumb-item active">`
            ~ n ~ `</li></ol><h2>` ~ c.t("Benutzer bearbeiten") ~ `: ` ~ n ~ `</h2>`);
        o.put(`<div class="row row-cards"><div class="col-lg-7"><div class="card"><form class="card-body" method="post" action="/admin/users/` ~ n ~ `">` ~ csrfInput(c));
        o.put(`<div class="mb-3"><label class="form-label" for="dn">` ~ c.t("Anzeigename") ~ `</label><input class="form-control" id="dn" name="display" maxlength="80" value="`
            ~ e(u.displayName) ~ `"></div>`);
        o.put(`<fieldset class="mb-3"><legend class="form-label">` ~ c.t("Rollen") ~ `</legend>`);
        foreach (r; roles)
            o.put(`<label class="form-check"><input class="form-check-input" type="checkbox" name="role" value="` ~ e(r.id) ~ `"`
                ~ (u.roles.canFind(r.id) ? " checked" : "") ~ `><span class="form-check-label"><strong>` ~ e(roleName(c, r)) ~ `</strong> <span class="text-secondary">– `
                ~ e(roleDescription(c, r)) ~ `</span></span></label>`);
        o.put(`</fieldset>`);
        if (c.who.admin)
            o.put(`<label class="form-check mb-2"><input class="form-check-input" type="checkbox" name="superuser"` ~ (u.admin ? " checked" : "")
                ~ `><span class="form-check-label">` ~ c.t("Superuser (unabhängig von Rollen alle Rechte)") ~ `</span></label>`);
        else if (u.admin)
            o.put(`<input type="hidden" name="superuser" value="1">`);
        o.put(`<label class="form-check mb-3"><input class="form-check-input" type="checkbox" name="disabled"` ~ (u.disabled ? " checked" : "")
            ~ `><span class="form-check-label">` ~ c.t("Konto sperren (keine Anmeldung möglich)") ~ `</span></label>`);
        o.put(`<button class="btn btn-primary">` ~ c.t("Speichern") ~ `</button> <a class="btn" href="/admin/users">` ~ c.t("Abbrechen") ~ `</a></form></div></div>`);
        o.put(`<div class="col-lg-5"><div class="card"><div class="card-header"><h3 class="card-title">` ~ c.t("Passwort zurücksetzen") ~ `</h3></div>`
            ~ `<form class="card-body" method="post" action="/admin/users/` ~ n ~ `/password">` ~ csrfInput(c)
            ~ `<div class="mb-3"><label class="form-label" for="np">` ~ c.t("Neues Passwort") ~ `</label><input class="form-control" id="np" type="password" name="password" minlength="8" required autocomplete="new-password"></div>`
            ~ `<button class="btn">` ~ c.t("Passwort setzen") ~ `</button>`
            ~ (req.query.get("pw", "").length ? ` <span class="text-success ms-2">✓ ` ~ c.t("Gespeichert") ~ `</span>` : ``) ~ `</form></div>`);
        // Effektive Rechte
        auto eff = s.auth.principalFor(u.name);
        o.put(`<div class="card mt-3"><div class="card-header"><h3 class="card-title">` ~ c.t("Effektive Rechte") ~ `</h3></div><div class="card-body">`);
        if (u.disabled)
            o.put(`<span class="text-secondary">` ~ c.t("Gesperrt – keine Rechte") ~ `</span>`);
        else if (eff.admin)
            o.put(`<span class="badge bg-red-lt">` ~ c.t("Vollzugriff (globaler Administrator)") ~ `</span>`);
        else if (eff.permissions.length == 0)
            o.put(`<span class="text-secondary">` ~ c.t("keine") ~ `</span>`);
        else
            foreach (p; eff.permissions)
                o.put(`<span class="badge bg-blue-lt me-1 mb-1">` ~ e(c.t(label(p))) ~ `</span>`);
        o.put(`<div class="form-hint mt-2">` ~ c.t("Space-Rollen (Betrachter, Bearbeiter, Space-Admin) werden je Space unter „Mitglieder“ vergeben.") ~ `</div></div></div></div></div>`);
        page(res, c, u.name, o.data, opts("admin.users"));
    }

    void saveUser(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        string[] roles;
        foreach (k, v; req.form.byKeyValue)
            if (k == "role")
                roles ~= v;
        s.admin.updateUser(c.who, req.params["name"], roles, req.form.get("disabled", "").length > 0,
                           req.form.get("superuser", "").length > 0, req.form.get("display", ""));
        res.redirect("/admin/users", HTTPStatus.seeOther);
    }

    void resetPassword(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        s.admin.resetPassword(c.who, req.params["name"], req.form.get("password", ""));
        res.redirect("/admin/users/" ~ req.params["name"] ~ "?pw=1", HTTPStatus.seeOther);
    }

    // ---- Rollen ----------------------------------------------------------
    /// Eingebaute Rollen haben deutsche Standardbeschreibungen, die übersetzt werden.
    private string roleDescription(Ctx c, AccessRole r) { return r.builtin ? c.t(r.description) : r.description; }
    private string roleName(Ctx c, AccessRole r) { return r.builtin ? c.t(r.name) : r.name; }

    void rolesPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto roles = s.admin.listRoles(c.who);
        auto usage = s.admin.roleUsage(c.who);
        bool canEdit = c.who.can(Permission.roleManage);
        auto perms = allPermissions();
        auto o = appender!string;
        o.put(`<div class="d-flex flex-wrap justify-content-between gap-2 mb-3"><h2 class="mb-0">` ~ c.t("Rollen & Rechte") ~ `</h2>`
            ~ (canEdit ? `<a class="btn btn-primary" href="/admin/roles/new">` ~ c.t("+ Neue Rolle") ~ `</a>` : ``) ~ `</div>`);
        o.put(`<p class="text-secondary">` ~ c.t("Globale Rollen bündeln Rechte und werden Benutzern zugewiesen. Zugriff auf Inhalte steuern zusätzlich die Space-Rollen und Seitenberechtigungen.") ~ `</p>`);
        o.put(`<div class="card"><div class="table-responsive"><table class="table table-vcenter card-table wk-perm-grid"><thead><tr><th>` ~ c.t("Rolle") ~ `</th>`);
        foreach (p; perms)
            o.put(`<th title="` ~ e(key(p)) ~ `"><span class="small">` ~ e(c.t(label(p))) ~ `</span></th>`);
        o.put(`<th>` ~ c.t("Benutzer") ~ `</th><th></th></tr></thead><tbody>`);
        foreach (r; roles)
        {
            o.put(`<tr><td><strong>` ~ (canEdit ? `<a href="/admin/roles/` ~ e(r.id) ~ `">` ~ e(roleName(c, r)) ~ `</a>` : e(roleName(c, r))) ~ `</strong>`
                ~ (r.builtin ? ` <span class="badge bg-secondary-lt">` ~ c.t("eingebaut") ~ `</span>` : ``)
                ~ `<div class="text-secondary small">` ~ e(r.id) ~ ` · ` ~ e(roleDescription(c, r)) ~ `</div></td>`);
            foreach (p; perms)
                o.put(`<td>` ~ (r.permissions.canFind(p) ? `<span class="text-success" title="` ~ c.t("ja") ~ `">✔</span>`
                              : r.grants(p) ? `<span class="text-success opacity-50" title="` ~ c.t("über Vollzugriff") ~ `">✔</span>`
                              : `<span class="text-secondary" title="` ~ c.t("nein") ~ `">–</span>`) ~ `</td>`);
            o.put(`<td>` ~ usage.get(r.id, 0).to!string ~ `</td><td class="text-end">` ~ (canEdit ? `<a class="btn btn-sm" href="/admin/roles/` ~ e(r.id) ~ `">`
                ~ c.t("Bearbeiten") ~ `</a>` : ``) ~ `</td></tr>`);
        }
        o.put(`</tbody></table></div></div>`);
        o.put(`<div class="card mt-3"><div class="card-header"><h3 class="card-title">` ~ c.t("Rechte") ~ `</h3></div><div class="list-group list-group-flush">`);
        foreach (p; perms)
            o.put(`<div class="list-group-item"><code>` ~ e(key(p)) ~ `</code> – ` ~ e(c.t(label(p))) ~ `</div>`);
        o.put(`</div></div>`);
        page(res, c, c.t("Rollen & Rechte"), o.data, opts("admin.roles"));
    }

    private string roleEditor(Ctx c, AccessRole r, bool isNew)
    {
        auto o = appender!string;
        o.put(`<ol class="breadcrumb mb-2"><li class="breadcrumb-item"><a href="/admin/roles">` ~ c.t("Rollen & Rechte") ~ `</a></li><li class="breadcrumb-item active">`
            ~ (isNew ? c.t("Neue Rolle") : e(roleName(c, r))) ~ `</li></ol><h2>` ~ (isNew ? c.t("Neue Rolle") : c.t("Rolle bearbeiten") ~ `: ` ~ e(roleName(c, r))) ~ `</h2>`);
        o.put(`<div class="card"><form class="card-body" method="post" action="` ~ (isNew ? "/admin/roles" : "/admin/roles/" ~ e(r.id)) ~ `">` ~ csrfInput(c));
        o.put(`<div class="row g-3"><div class="col-md-4"><label class="form-label" for="rid">` ~ c.t("ID") ~ `</label><input class="form-control" id="rid" name="id" value="`
            ~ e(r.id) ~ `" pattern="[a-z0-9\-]{2,32}" required` ~ (isNew ? `` : ` readonly`) ~ `><div class="form-hint">a–z, 0–9, -</div></div>`
            ~ `<div class="col-md-8"><label class="form-label" for="rname">` ~ c.t("Name") ~ `</label><input class="form-control" id="rname" name="name" maxlength="60" value="`
            ~ e(r.name) ~ `" required></div><div class="col-12"><label class="form-label" for="rdesc">` ~ c.t("Beschreibung") ~ `</label><input class="form-control" id="rdesc" name="description" maxlength="200" value="`
            ~ e(r.description) ~ `"></div></div>`);
        o.put(`<fieldset class="mt-3 mb-3"><legend class="form-label">` ~ c.t("Rechte") ~ `</legend>`);
        foreach (p; allPermissions())
        {
            bool mine = c.who.admin || (p != Permission.systemAdmin && c.who.permissions.canFind(p));
            o.put(`<label class="form-check"><input class="form-check-input" type="checkbox" name="perm" value="` ~ e(key(p)) ~ `"`
                ~ (r.permissions.canFind(p) ? " checked" : "") ~ (mine ? "" : " disabled") ~ `><span class="form-check-label">` ~ e(c.t(label(p)))
                ~ ` <code class="small">` ~ e(key(p)) ~ `</code></span></label>`);
            if (!mine && r.permissions.canFind(p)) // nicht veränderbar -> mitsenden
                o.put(`<input type="hidden" name="perm" value="` ~ e(key(p)) ~ `">`);
        }
        o.put(`<div class="form-hint">` ~ c.t("Du kannst nur Rechte vergeben oder entziehen, die du selbst besitzt.") ~ `</div></fieldset>`);
        o.put(`<button class="btn btn-primary">` ~ c.t("Speichern") ~ `</button> <a class="btn" href="/admin/roles">` ~ c.t("Abbrechen") ~ `</a></form>`);
        if (!isNew && !r.builtin)
            o.put(`<div class="card-footer"><form method="post" action="/admin/roles/` ~ e(r.id) ~ `/delete" onsubmit="return confirm('` ~ jsq(c.t("Rolle löschen? Sie wird allen Benutzern entzogen."))
                ~ `')">` ~ csrfInput(c) ~ `<button class="btn btn-outline-danger">` ~ c.t("Rolle löschen") ~ `</button></form></div>`);
        o.put(`</div>`);
        return o.data;
    }

    void newRoleForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        if (!c.who.can(Permission.roleManage))
        {
            if (c.who.anonymous)
                throw new UnauthorizedException();
            throw new ForbiddenException("Fehlendes Recht: {0}", key(Permission.roleManage));
        }
        page(res, c, c.t("Neue Rolle"), roleEditor(c, AccessRole.init, true), opts("admin.roles"));
    }

    void roleForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto r = s.admin.getRole(c.who, req.params["id"]);
        page(res, c, roleName(c, r), roleEditor(c, r, false), opts("admin.roles"));
    }

    private Permission[] formPermissions(HTTPServerRequest req)
    {
        Permission[] r;
        foreach (k, v; req.form.byKeyValue)
        {
            Permission p;
            if (k == "perm" && parsePermission(v, p))
                r ~= p;
        }
        return r;
    }

    void createRole(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        s.admin.saveRole(c.who, req.form.get("id", ""), req.form.get("name", ""), req.form.get("description", ""), formPermissions(req), true);
        res.redirect("/admin/roles", HTTPStatus.seeOther);
    }

    void updateRole(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        s.admin.saveRole(c.who, req.params["id"], req.form.get("name", ""), req.form.get("description", ""), formPermissions(req), false);
        res.redirect("/admin/roles", HTTPStatus.seeOther);
    }

    void deleteRole(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        s.admin.deleteRole(c.who, req.params["id"]);
        res.redirect("/admin/roles", HTTPStatus.seeOther);
    }

    // ---- Audit-Log -------------------------------------------------------
    private AuditFilter auditFilter(HTTPServerRequest req)
    {
        return AuditFilter(req.query.get("actor", "").strip, req.query.get("action", "").strip, req.query.get("space", "").strip);
    }

    void auditPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto f = auditFilter(req);
        auto list = s.wiki.readAudit(c.who, f);
        auto o = appender!string;
        o.put(`<h2>` ~ c.t("Audit-Log") ~ `</h2><form class="row g-2 mb-3" method="get" action="/admin/audit">`
            ~ `<div class="col-md-3"><input class="form-control" name="actor" placeholder="` ~ c.t("Benutzer") ~ `" aria-label="` ~ c.t("Benutzer") ~ `" value="` ~ e(f.actor) ~ `"></div>`
            ~ `<div class="col-md-3"><input class="form-control" name="action" placeholder="` ~ c.t("Aktion, z. B. page.update") ~ `" aria-label="` ~ c.t("Aktion") ~ `" value="` ~ e(f.action) ~ `"></div>`
            ~ `<div class="col-md-2"><input class="form-control" name="space" placeholder="` ~ c.t("Space-Key") ~ `" aria-label="` ~ c.t("Space-Key") ~ `" value="` ~ e(f.spaceKey) ~ `"></div>`
            ~ `<div class="col-md-2"><button class="btn btn-primary w-100">` ~ c.t("Filtern") ~ `</button></div>`
            ~ `<div class="col-md-2"><button class="btn w-100" formaction="/admin/audit.csv">CSV</button></div></form>`);
        o.put(`<div class="card"><div class="table-responsive"><table class="table card-table"><thead><tr><th>` ~ c.t("Zeit") ~ `</th><th>` ~ c.t("Benutzer")
            ~ `</th><th>` ~ c.t("Aktion") ~ `</th><th>Space</th><th>` ~ c.t("Ziel") ~ `</th><th>` ~ c.t("Details") ~ `</th></tr></thead><tbody>`);
        foreach (a; list)
            o.put(`<tr><td>` ~ ts(a.at) ~ `</td><td>` ~ e(a.actor.length ? a.actor : c.t("anonym")) ~ `</td><td><code>` ~ e(a.action) ~ `</code></td><td>`
                ~ e(a.spaceKey) ~ `</td><td>` ~ e(a.target) ~ `</td><td>` ~ e(a.details) ~ `</td></tr>`);
        o.put(`</tbody></table></div></div><p class="text-secondary mt-2">` ~ c.t("Neueste zuerst, höchstens 500 Einträge.") ~ `</p>`);
        page(res, c, c.t("Audit-Log"), o.data, opts("admin.audit"));
    }

    void auditCsv(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto list = s.wiki.readAudit(c.who, auditFilter(req), 10_000);
        auto o = appender!string;
        o.put(c.lang == Lang.en ? "time;user;action;space;target;details\r\n" : "zeit;benutzer;aktion;space;ziel;details\r\n");
        foreach (a; list)
            o.put([a.at.toISOExtString(), a.actor, a.action, a.spaceKey, a.target, a.details].csvLine);
        res.headers["Content-Disposition"] = `attachment; filename="neko-workspace-audit.csv"`;
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.writeBody(o.data, "text/csv; charset=utf-8");
    }
}
