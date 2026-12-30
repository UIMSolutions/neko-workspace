/// Spaces, Seiten, Versionen, Kommentare, Anhänge, Vorlagen, Layout, Berechtigungen, Export, Suche.
module neko.workspace.presentation.web.wiki;

import std.algorithm : canFind, filter, startsWith;
import std.array : appender, array, empty, join;
import std.conv : ConvException, to;
import std.datetime : Clock;
import std.string : replace, strip;
import std.uni : toLower;

import vibe.core.file : readFile;
import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.http.status : HTTPStatus;

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.presentation.web.base;
import neko.workspace.presentation.web.helpers;
import neko.workspace.presentation.web.i18n;
import neko.workspace.presentation.web.markdown;
import neko.workspace.presentation.web.files : viewerHtml, viewerKind;

@safe:

class WikiController : WebBase
{
    this(URLRouter r, WebServices s)
    {
        super(s);
        r.get("/", wrap(&index));
        // Keep authentication, access checks and navigation on the canonical home page.
        foreach (path; ["/apps/wiki", "/apps/wiki/"])
            r.get(path, (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/"); });
        foreach (path; ["/apps/calendar", "/apps/calendar/"])
            r.get(path, (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/calendar"); });
        foreach (path; ["/apps/emails", "/apps/emails/"])
            r.get(path, (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/mail"); });
        r.get("/mail", wrap(&mailbox));
        r.get("/calendar", wrap(&calendar));
        r.post("/spaces", wrap(&createSpace));
        r.get("/spaces/:key", wrap(&spaceHome));
        r.get("/spaces/:key/new", wrap(&newPageForm));
        r.post("/spaces/:key/pages", wrap(&createPage));
        r.get("/spaces/:key/members", wrap(&membersPage));
        r.post("/spaces/:key/members", wrap(&setMember));
        r.post("/spaces/:key/visibility", wrap(&setVisibility));
        r.get("/spaces/:key/templates", wrap(&templatesPage));
        r.get("/spaces/:key/export.zip", wrap(&exportSpaceZip));
        r.get("/pages/:id", wrap(&viewPage));
        r.get("/pages/:id/edit", wrap(&editForm));
        r.post("/pages/:id", wrap(&savePage));
        r.post("/pages/:id/delete", wrap(&deletePage));
        r.get("/pages/:id/history", wrap(&history));
        r.get("/pages/:id/layout", wrap(&layoutForm));
        r.post("/pages/:id/layout", wrap(&saveLayout));
        r.get("/pages/:id/restrictions", wrap(&restrictionsForm));
        r.post("/pages/:id/restrictions", wrap(&saveRestrictions));
        r.get("/pages/:id/save-template", wrap(&saveTemplateForm));
        r.post("/pages/:id/save-template", wrap(&saveTemplateFromPage));
        r.get("/pages/:id/export.md", wrap(&exportMarkdown));
        r.get("/pages/:id/print", wrap(&printView));
        r.get("/pages/:id/versions/:n", wrap(&viewVersion));
        r.post("/pages/:id/restore/:n", wrap(&restore));
        r.post("/pages/:id/comments", wrap(&addComment));
        r.post("/pages/:id/attachments", wrap(&upload));
        r.post("/templates/:id/delete", wrap(&removeTemplate));
        r.get("/attachments/:id", wrap(&download));
        r.get("/attachments/:id/view", wrap(&viewAttachment));
        r.post("/attachments/:id/delete", wrap(&deleteAttachment));
        r.post("/preview", wrap(&preview));
        r.get("/search", wrap(&search));
    }

    void mailbox(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        if (c.who.anonymous) throw new UnauthorizedException();
        if (!s.mail.visible(c.who.name))
        {
            res.headers["Cache-Control"] = "no-store";
            res.writeBody("Not found", HTTPStatus.notFound, "text/plain");
            return;
        }
        auto title = c.t("Postfach");
        auto body = `<h2 class="page-title">` ~ title ~ `</h2><p>` ~ c.t("Stand") ~ " " ~
            e(s.mail.captured) ~ `</p><div class="card"><table class="table"><thead><tr><th>` ~
            title ~ `</th><th>` ~ c.t("Nachrichten") ~ `</th></tr></thead><tbody>`;
        foreach (i, label; ["Posteingang", "Gesendet", "Entwürfe", "Papierkorb"])
            if (s.mail.counts[i] >= 0)
                body ~= `<tr><th scope="row">` ~ c.t(label) ~ "</th><td>" ~ s.mail.counts[i].to!string ~ "</td></tr>";
        PageOpts opts;
        opts.section = "mail";
        opts.noRight = true;
        page(res, c, title, body ~ "</tbody></table></div>", opts);
    }

    void calendar(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        if (c.who.anonymous) throw new UnauthorizedException();
        auto title = c.t("Projektkalender");
        auto body = `<h2 class="page-title mb-3">` ~ title ~ `</h2>`;
        if (!s.projectsOrigin.length)
            body ~= alertBox(c, c.t("Neko Projects ist nicht verbunden."), "info");
        else
        {
            auto origin = e(s.projectsOrigin);
            body ~= `<p><a target="_blank" rel="noopener noreferrer" href="` ~ origin ~ `/">`
                ~ c.t("In Projects anmelden") ~ `</a> · `
                ~ c.t("Eigene offene Aufgaben der aktuellen Projects-Sitzung. Nach der Anmeldung diese Seite neu laden.")
                ~ `</p><iframe class="w-100 border-0" height="680" referrerpolicy="no-referrer" title="`
                ~ title ~ `" src="` ~ origin ~ `/calendar?lang=` ~ code(c.lang) ~ `"></iframe>`;
        }
        PageOpts opts;
        opts.section = "calendar";
        opts.noRight = true;
        page(res, c, title, body, opts);
    }

    // ---- Spaces -------------------------------------------------------
    void index(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto o = appender!string;
        o.put(`<div class="page-header mb-3"><h2 class="page-title">` ~ c.t("Spaces") ~ `</h2></div><div class="row row-cards">`);
        auto list = s.wiki.listSpaces(c.who);
        if (list.empty)
            o.put(`<div class="col-12"><div class="empty"><p class="empty-title">` ~ c.t("Keine Spaces sichtbar") ~ `</p></div></div>`);
        foreach (sp; list)
            o.put(`<div class="col-md-6 col-xl-4"><div class="card card-link"><div class="card-body"><h3 class="card-title"><a href="/spaces/`
                ~ e(sp.key) ~ `">` ~ e(sp.name) ~ `</a> <span class="badge bg-blue-lt">` ~ e(sp.key) ~ `</span> `
                ~ (sp.publicRead ? `<span class="badge bg-green-lt">` ~ c.t("öffentlich") ~ `</span>`
                                 : `<span class="badge bg-yellow-lt">` ~ c.t("privat") ~ `</span>`)
                ~ `</h3><p class="text-secondary mb-0">` ~ e(sp.description) ~ `</p></div></div></div>`);
        o.put(`</div>`);
        if (c.who.anonymous)
            o.put(`<div class="alert alert-info mt-4">` ~ c.t("Bitte anmelden, um Spaces anzulegen oder Seiten zu bearbeiten.")
                ~ ` <a href="/login">` ~ c.t("Anmelden") ~ `</a></div>`);
        else if (c.who.can(Permission.spaceCreate))
            o.put(`<div class="card mt-4"><div class="card-header"><h3 class="card-title">` ~ c.t("Neuen Space anlegen") ~ `</h3></div>
<form class="card-body" method="post" action="/spaces">` ~ csrfInput(c) ~ `<div class="row g-2">
<div class="col-md-2"><input class="form-control" name="key" placeholder="KEY" aria-label="Key" required maxlength="10"></div>
<div class="col-md-3"><input class="form-control" name="name" placeholder="` ~ c.t("Name") ~ `" aria-label="` ~ c.t("Name") ~ `" required></div>
<div class="col-md-3"><input class="form-control" name="description" placeholder="` ~ c.t("Beschreibung") ~ `" aria-label="` ~ c.t("Beschreibung") ~ `"></div>
<div class="col-md-2"><label class="form-check mt-2"><input class="form-check-input" type="checkbox" name="public"><span class="form-check-label">`
                ~ c.t("öffentlich lesbar") ~ `</span></label></div>
<div class="col-md-2"><button class="btn btn-primary w-100">` ~ c.t("Anlegen") ~ `</button></div></div></form></div>`);
        page(res, c, c.t("Spaces"), o.data, PageOpts("", false, "", "", "home"));
    }

    void createSpace(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto sp = s.wiki.createSpace(c.who, req.form.get("key", ""), req.form.get("name", ""),
                                     req.form.get("description", ""), req.form.get("public", "").length > 0);
        res.redirect("/spaces/" ~ sp.key, HTTPStatus.seeOther);
    }

    void spaceHome(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto sp = s.wiki.getSpace(req.params["key"], c.who);
        auto role = s.wiki.roleOf(sp, c.who);
        auto pgs = s.wiki.pagesOfSpace(sp.key, c.who);
        auto o = appender!string;
        o.put(`<div class="d-flex flex-wrap justify-content-between gap-2 mb-3"><h2 class="mb-0">` ~ e(sp.name)
            ~ ` <span class="badge bg-blue-lt">` ~ roleLabel(c, role) ~ `</span></h2><div class="btn-list">`);
        o.put(`<a class="btn" href="/spaces/` ~ e(sp.key) ~ `/files">` ~ c.t("Dateiablage") ~ `</a>`);
        o.put(`<a class="btn" href="/spaces/` ~ e(sp.key) ~ `/export.zip">` ~ c.t("Export (ZIP)") ~ `</a>`);
        if (role == Role.admin)
            o.put(`<a class="btn" href="/spaces/` ~ e(sp.key) ~ `/members">` ~ c.t("Mitglieder") ~ `</a>`);
        if (role >= Role.editor)
            o.put(`<a class="btn btn-primary" href="/spaces/` ~ e(sp.key) ~ `/new">` ~ c.t("+ Neue Seite") ~ `</a>`);
        o.put(`</div></div><p class="text-secondary">` ~ e(sp.description) ~ `</p><div class="card"><div class="card-body wk-tree">`);
        if (pgs.empty)
            o.put(`<em>` ~ c.t("Noch keine Seiten.") ~ `</em>`);
        renderTree(o, pgs, "", "");
        o.put(`</div></div>`);

        auto info = `<dl class="wk-meta"><dt>Key</dt><dd>` ~ e(sp.key) ~ `</dd><dt>` ~ c.t("Sichtbarkeit") ~ `</dt><dd>`
            ~ (sp.publicRead ? c.t("öffentlich lesbar") : c.t("privat")) ~ `</dd><dt>` ~ c.t("Deine Rolle") ~ `</dt><dd>` ~ roleLabel(c, role)
            ~ `</dd><dt>` ~ c.t("Seiten") ~ `</dt><dd>` ~ pgs.length.to!string ~ `</dd><dt>` ~ c.t("Mitglieder") ~ `</dt><dd>`
            ~ sp.members.length.to!string ~ `</dd></dl>`;
        page(res, c, sp.name, o.data, PageOpts("", false, sp.key, "", "", panel(c.t("Space"), info) ~ recentPanel(c)));
    }

    void membersPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto sp = s.wiki.requireRole(req.params["key"], c.who, Role.admin);
        auto o = appender!string;
        o.put(`<h2>` ~ c.t("Mitglieder") ~ `: <a href="/spaces/` ~ e(sp.key) ~ `">` ~ e(sp.name) ~ `</a></h2>`);
        o.put(`<div class="card mb-3"><table class="table card-table"><thead><tr><th>` ~ c.t("Benutzer") ~ `</th><th>` ~ c.t("Rolle")
            ~ `</th></tr></thead><tbody>`);
        foreach (user, role; sp.members)
            o.put(`<tr><td>` ~ e(user) ~ `</td><td>` ~ roleLabel(c, role) ~ `</td></tr>`);
        o.put(`</tbody></table></div>`);
        o.put(`<div class="card mb-3"><div class="card-header"><h3 class="card-title">` ~ c.t("Rolle setzen / entfernen") ~ `</h3></div>
<form class="card-body" method="post" action="/spaces/` ~ e(sp.key) ~ `/members">` ~ csrfInput(c) ~ `<div class="row g-2">
<div class="col-md-5"><input class="form-control" name="username" placeholder="` ~ c.t("Benutzername") ~ `" aria-label="` ~ c.t("Benutzername") ~ `" required></div>
<div class="col-md-4"><select class="form-select" name="role" aria-label="` ~ c.t("Rolle") ~ `"><option value="viewer">` ~ roleLabel(c, Role.viewer)
            ~ `</option><option value="editor">` ~ roleLabel(c, Role.editor) ~ `</option><option value="admin">` ~ roleLabel(c, Role.admin)
            ~ `</option><option value="none">` ~ c.t("entfernen") ~ `</option></select></div>
<div class="col-md-3"><button class="btn btn-primary w-100">` ~ c.t("Speichern") ~ `</button></div></div></form></div>`);
        o.put(`<form method="post" action="/spaces/` ~ e(sp.key) ~ `/visibility">` ~ csrfInput(c)
            ~ `<input type="hidden" name="public" value="` ~ (sp.publicRead ? "" : "1") ~ `">`
            ~ `<button class="btn">` ~ (sp.publicRead ? c.t("Auf privat stellen") : c.t("Öffentlich lesbar machen")) ~ `</button></form>`);
        page(res, c, c.t("Mitglieder"), o.data, PageOpts("", false, sp.key, "", "space.members"));
    }

    void setMember(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        Role role;
        try
            role = req.form.get("role", "").to!Role;
        catch (ConvException)
            throw new DomainException("Ungültige Rolle");
        s.wiki.setMember(c.who, req.params["key"], req.form.get("username", ""), role);
        res.redirect("/spaces/" ~ req.params["key"] ~ "/members", HTTPStatus.seeOther);
    }

    void setVisibility(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        s.wiki.setPublicRead(c.who, req.params["key"], req.form.get("public", "").length > 0);
        res.redirect("/spaces/" ~ req.params["key"] ~ "/members", HTTPStatus.seeOther);
    }

    // ---- Seiten -------------------------------------------------------
    void newPageForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto sp = s.wiki.requireRole(req.params["key"], c.who, Role.editor);
        auto parent = req.query.get("parent", "");
        auto tid = req.query.get("template", "");
        if (tid.empty)
        {
            auto o = appender!string;
            o.put(`<h2 class="mb-3">` ~ c.t("Vorlage wählen") ~ `</h2><div class="row row-cards">`);
            foreach (t; pageTemplates())
                o.put(`<div class="col-md-6 col-xl-4"><div class="card"><div class="card-body"><h3 class="card-title"><a href="/spaces/` ~ e(sp.key)
                    ~ `/new?template=` ~ e(t.id) ~ `&amp;parent=` ~ e(parent) ~ `">` ~ e(c.t(t.name)) ~ `</a></h3><p class="text-secondary mb-0">`
                    ~ e(c.t(t.description)) ~ `</p></div></div></div>`);
            o.put(`</div>`);
            auto custom = s.wiki.listTemplates(sp.key, c.who);
            o.put(`<div class="d-flex justify-content-between mt-4 mb-2"><h3>` ~ c.t("Vorlagen dieses Spaces") ~ `</h3><a class="btn btn-sm" href="/spaces/`
                ~ e(sp.key) ~ `/templates">` ~ c.t("Verwalten") ~ `</a></div>`);
            if (custom.empty)
                o.put(`<p class="text-secondary">` ~ c.t("Noch keine eigenen Vorlagen. Öffne eine Seite und wähle „Als Vorlage“.") ~ `</p>`);
            else
            {
                o.put(`<div class="row row-cards">`);
                foreach (t; custom)
                    o.put(`<div class="col-md-6 col-xl-4"><div class="card"><div class="card-body"><h3 class="card-title"><a href="/spaces/` ~ e(sp.key)
                        ~ `/new?template=space-` ~ e(t.id) ~ `&amp;parent=` ~ e(parent) ~ `">` ~ e(t.name) ~ `</a></h3><p class="text-secondary mb-0">`
                        ~ e(t.description) ~ `</p></div></div></div>`);
                o.put(`</div>`);
            }
            page(res, c, c.t("Neue Seite"), o.data, PageOpts("", false, sp.key, parent));
            return;
        }
        PageTemplate t;
        auto today = Clock.currTime.toISOExtString()[0 .. 10];
        if (tid.startsWith("space-"))
        {
            auto st = s.wiki.getTemplate(tid["space-".length .. $], c.who);
            if (st.spaceKey != sp.key)
                throw new NotFoundException("Vorlage nicht gefunden");
            t = PageTemplate(tid, st.name, st.description, st.title, st.body);
        }
        else if (!findTemplate(tid, today, t))
            throw new NotFoundException("Vorlage nicht gefunden");
        t.title = fillPlaceholders(t.title, today, c.who.name);
        t.body = fillPlaceholders(t.body, today, c.who.name);
        page(res, c, c.t("Neue Seite"), editor(c, "/spaces/" ~ sp.key ~ "/pages", t.title, t.body, parent, false),
             PageOpts("", true, sp.key, parent, "", "", true));
    }

    void createPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.createPage(c.who, req.params["key"], req.form.get("parent", ""),
                                   req.form.get("title", ""), req.form.get("body", ""));
        res.redirect("/pages/" ~ p.id, HTTPStatus.seeOther);
    }

    void viewPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        auto sp = s.wiki.getSpace(p.spaceKey, c.who);
        bool canEdit = s.wiki.canEditPage(p, c.who);
        auto cur = p.current;
        auto rendered = renderWithToc(expandFor(p, cur.body, c.who));
        auto atts = s.wiki.listAttachments(p.id, c.who);
        auto pid = e(p.id);
        auto o = appender!string;

        o.put(`<ol class="breadcrumb mb-2"><li class="breadcrumb-item"><a href="/spaces/` ~ e(sp.key) ~ `">` ~ e(sp.name) ~ `</a></li>`);
        foreach (a; s.wiki.ancestors(p.id, c.who))
            o.put(`<li class="breadcrumb-item"><a href="/pages/` ~ e(a.id) ~ `">` ~ e(a.current.title) ~ `</a></li>`);
        o.put(`<li class="breadcrumb-item active" aria-current="page">` ~ e(cur.title) ~ `</li></ol>`);

        string cover = p.layout.coverId.length
            ? `<img class="card-img-top" style="max-height:260px;object-fit:cover" alt="" src="/attachments/` ~ e(p.layout.coverId) ~ `">` : "";
        string icon = p.layout.icon.length ? e(p.layout.icon) ~ " " : "";
        o.put(`<div class="card">` ~ cover ~ `<div class="card-body"><div class="d-flex flex-wrap justify-content-between gap-2"><h1>` ~ icon ~ e(cur.title)
            ~ `</h1><div class="btn-list">`);
        if (canEdit)
            o.put(`<a class="btn btn-primary" href="/pages/` ~ pid ~ `/edit">` ~ c.t("Bearbeiten") ~ `</a>`
                ~ `<a class="btn" href="/spaces/` ~ e(sp.key) ~ `/new?parent=` ~ pid ~ `">` ~ c.t("+ Unterseite") ~ `</a>`);
        // Weitere Aktionen im Menü, damit die Kopfzeile schmal bleibt
        o.put(`<div class="dropdown"><button class="btn dropdown-toggle" type="button" data-bs-toggle="dropdown" aria-expanded="false">`
            ~ c.t("Mehr") ~ `</button><div class="dropdown-menu dropdown-menu-end">`);
        if (canEdit)
            o.put(`<a class="dropdown-item" href="/pages/` ~ pid ~ `/layout">` ~ c.t("Layout") ~ `</a>`
                ~ `<a class="dropdown-item" href="/pages/` ~ pid ~ `/restrictions">` ~ c.t("Berechtigungen") ~ `</a>`
                ~ `<a class="dropdown-item" href="/pages/` ~ pid ~ `/save-template">` ~ c.t("Als Vorlage") ~ `</a><div class="dropdown-divider"></div>`);
        o.put(`<a class="dropdown-item" href="/pages/` ~ pid ~ `/history">` ~ c.t("Verlauf") ~ `</a>`
            ~ `<a class="dropdown-item" href="/pages/` ~ pid ~ `/export.md">` ~ c.t("Markdown") ~ `</a>`
            ~ `<a class="dropdown-item" href="/pages/` ~ pid ~ `/print" target="_blank" rel="noopener">` ~ c.t("PDF / Drucken") ~ `</a>`);
        if (canEdit)
            o.put(`<div class="dropdown-divider"></div><form method="post" action="/pages/` ~ pid ~ `/delete" onsubmit="return confirm('`
                ~ jsq(c.t("Seite löschen?")) ~ `')">` ~ csrfInput(c) ~ `<button class="dropdown-item text-danger">` ~ c.t("Löschen") ~ `</button></form>`);
        o.put(`</div></div></div></div>`);
        o.put(`<div class="markdown">` ~ rendered.html ~ `</div></div></div>`);

        auto kids = s.wiki.children(p.id, c.who);
        if (!kids.empty)
        {
            o.put(`<div class="card mt-3"><div class="card-header"><h3 class="card-title">` ~ c.t("Unterseiten") ~ `</h3></div><div class="list-group list-group-flush">`);
            foreach (k; kids)
                o.put(`<a class="list-group-item" href="/pages/` ~ e(k.id) ~ `">` ~ e(k.current.title) ~ `</a>`);
            o.put(`</div></div>`);
        }

        // Anhänge
        o.put(`<div class="card mt-3" id="attachments"><div class="card-header"><h3 class="card-title">` ~ c.t("Anhänge") ~ ` (` ~ atts.length.to!string
            ~ `)</h3></div><div class="card-body">`);
        foreach (a; atts)
        {
            auto kind = viewerKind(a.mime, a.filename);
            auto snippet = kind == "image" ? `![](/attachments/` ~ e(a.id) ~ `)` : kind.length ? `::` ~ kind ~ ` /attachments/` ~ e(a.id) : ``;
            o.put(`<div class="d-flex justify-content-between gap-2 mb-2"><span><a href="/attachments/` ~ e(a.id) ~ `">` ~ e(a.filename)
                ~ `</a> <span class="text-secondary small">` ~ formatSize(a.size) ~ ` · ` ~ e(a.uploader)
                ~ (snippet.length ? ` · ` ~ c.t("Einbetten:") ~ ` <code>` ~ snippet ~ `</code>` : ``) ~ `</span></span><span class="d-flex gap-1">`
                ~ (kind == "pdf" || kind == "drawio" ? `<a class="btn btn-sm" href="/attachments/` ~ e(a.id) ~ `/view">` ~ c.t("Ansehen") ~ `</a>` : ``));
            if (canEdit)
                o.put(`<form method="post" action="/attachments/` ~ e(a.id) ~ `/delete" onsubmit="return confirm('` ~ jsq(c.t("Anhang löschen?")) ~ `')">`
                    ~ csrfInput(c) ~ `<button class="btn btn-sm btn-outline-danger">` ~ c.t("Löschen") ~ `</button></form>`);
            o.put(`</span></div>`);
        }
        if (canEdit)
            o.put(`<form method="post" action="/pages/` ~ pid ~ `/attachments" enctype="multipart/form-data">` ~ csrfInput(c)
                ~ `<div class="row g-2"><div class="col-md-9"><input class="form-control" type="file" name="file" required aria-label="` ~ c.t("Datei") ~ `"></div>`
                ~ `<div class="col-md-3"><button class="btn btn-primary w-100">` ~ c.t("Hochladen (max. 10 MB)") ~ `</button></div></div></form>`);
        o.put(`</div></div>`);

        // Kommentare
        o.put(`<div class="card mt-3" id="comments"><div class="card-header"><h3 class="card-title">` ~ c.t("Kommentare") ~ ` (` ~ p.comments.length.to!string
            ~ `)</h3></div><div class="card-body">`);
        foreach (cm; p.comments)
            o.put(`<div class="mb-3"><strong>` ~ e(cm.author) ~ `</strong> <span class="text-secondary small">` ~ ts(cm.createdAt)
                ~ `</span><div>` ~ e(cm.text) ~ `</div></div>`);
        if (c.who.anonymous)
            o.put(`<em><a href="/login">` ~ c.t("Anmelden") ~ `</a>, ` ~ c.t("um zu kommentieren.") ~ `</em>`);
        else
            o.put(`<form method="post" action="/pages/` ~ pid ~ `/comments">` ~ csrfInput(c) ~ `<div class="row g-2">
<div class="col-md-10"><input class="form-control" name="text" placeholder="` ~ c.t("Kommentar…") ~ `" aria-label="` ~ c.t("Kommentar…") ~ `" required></div>
<div class="col-md-2"><button class="btn btn-primary w-100">` ~ c.t("Senden") ~ `</button></div></div></form>`);
        o.put(`</div></div>`);

        // Rechte Seitenleiste: Inhaltsverzeichnis + Seiteninfo
        auto right = appender!string;
        if (rendered.toc.length)
            right.put(panel(c.t("Inhalt"), `<nav class="wk-toc" aria-label="` ~ c.t("Inhalt") ~ `">` ~ rendered.toc ~ `</nav>`));
        right.put(panel(c.t("Seiteninfo"), `<dl class="wk-meta"><dt>` ~ c.t("Version") ~ `</dt><dd><a href="/pages/` ~ pid ~ `/history">`
            ~ cur.number.to!string ~ `</a></dd><dt>` ~ c.t("Zuletzt geändert") ~ `</dt><dd>` ~ ts(cur.createdAt) ~ `</dd><dt>` ~ c.t("Autor")
            ~ `</dt><dd>` ~ e(cur.author) ~ `</dd><dt>` ~ c.t("Anhänge") ~ `</dt><dd><a href="#attachments">` ~ atts.length.to!string
            ~ `</a></dd><dt>` ~ c.t("Kommentare") ~ `</dt><dd><a href="#comments">` ~ p.comments.length.to!string ~ `</a></dd>`
            ~ (p.restrictions.any ? `<dt>` ~ c.t("Zugriff") ~ `</dt><dd><span class="badge bg-yellow-lt">🔒 ` ~ c.t("eingeschränkt") ~ `</span></dd>` : ``)
            ~ `</dl>`));
        page(res, c, cur.title, o.data, PageOpts("", p.layout.fullWidth, sp.key, p.id, "", right.data, false,
                                                 p.layout.hideSidebar, p.layout.hideToc));
    }

    void editForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        s.wiki.requireEditPage(p, c.who);
        page(res, c, c.t("Bearbeiten"), editor(c, "/pages/" ~ p.id, p.current.title, p.current.body, "", true),
             PageOpts("", true, p.spaceKey, p.id, "", "", true));
    }

    void savePage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.updatePage(c.who, req.params["id"], req.form.get("title", ""), req.form.get("body", ""),
                                   req.form.get("note", ""));
        res.redirect("/pages/" ~ p.id, HTTPStatus.seeOther);
    }

    void deletePage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        s.wiki.deletePage(c.who, p.id);
        res.redirect("/spaces/" ~ p.spaceKey, HTTPStatus.seeOther);
    }

    void history(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        bool canEdit = s.wiki.canEditPage(p, c.who);
        auto o = appender!string;
        o.put(`<h2>` ~ c.t("Verlauf") ~ `: <a href="/pages/` ~ e(p.id) ~ `">` ~ e(p.current.title) ~ `</a></h2><div class="card"><div class="table-responsive">`
            ~ `<table class="table card-table"><thead><tr><th>` ~ c.t("Version") ~ `</th><th>` ~ c.t("Titel") ~ `</th><th>` ~ c.t("Autor") ~ `</th><th>`
            ~ c.t("Zeit") ~ `</th><th>` ~ c.t("Notiz") ~ `</th><th></th></tr></thead><tbody>`);
        foreach_reverse (v; p.versions)
        {
            auto n = v.number.to!string;
            o.put(`<tr><td><a href="/pages/` ~ e(p.id) ~ `/versions/` ~ n ~ `">` ~ n ~ `</a></td><td>` ~ e(v.title) ~ `</td><td>` ~ e(v.author)
                ~ `</td><td>` ~ ts(v.createdAt) ~ `</td><td>` ~ e(v.note) ~ `</td><td>`);
            if (canEdit && v.number != p.current.number)
                o.put(`<form method="post" action="/pages/` ~ e(p.id) ~ `/restore/` ~ n ~ `">` ~ csrfInput(c) ~ `<button class="btn btn-sm">`
                    ~ c.t("Wiederherstellen") ~ `</button></form>`);
            o.put(`</td></tr>`);
        }
        o.put(`</tbody></table></div></div>`);
        page(res, c, c.t("Verlauf"), o.data, PageOpts("", false, p.spaceKey, p.id));
    }

    void viewVersion(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        int n;
        try
            n = req.params["n"].to!int;
        catch (ConvException)
            throw new NotFoundException("Version existiert nicht");
        if (n < 1 || n > p.versions.length)
            throw new NotFoundException("Version existiert nicht");
        auto v = p.versions[n - 1];
        page(res, c, v.title, `<div class="alert alert-info">` ~ e(c.tf("Ältere Version {0} vom {1}", n.to!string, ts(v.createdAt))) ~ `</div>`
            ~ `<div class="card"><div class="card-body"><h1>` ~ e(v.title) ~ `</h1><div class="markdown">` ~ renderBody(expandFor(p, v.body, c.who)) ~ `</div>`
            ~ `</div></div><a class="btn mt-3" href="/pages/` ~ e(p.id) ~ `/history">` ~ c.t("Zurück zum Verlauf") ~ `</a>`,
            PageOpts("", false, p.spaceKey, p.id));
    }

    void restore(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        int n;
        try
            n = req.params["n"].to!int;
        catch (ConvException)
            throw new DomainException("Version existiert nicht");
        auto p = s.wiki.restoreVersion(c.who, req.params["id"], n);
        res.redirect("/pages/" ~ p.id, HTTPStatus.seeOther);
    }

    void addComment(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        s.wiki.addComment(c.who, req.params["id"], req.form.get("text", ""));
        res.redirect("/pages/" ~ req.params["id"] ~ "#comments", HTTPStatus.seeOther);
    }

    void preview(HTTPServerRequest req, HTTPServerResponse res)
    {
        securityHeaders(res);
        auto c = ctx(req, res);
        MacroData d;
        d.user = c.who.name;
        d.date = Clock.currTime.toISOExtString()[0 .. 10];
        res.writeBody(`<div class="markdown">` ~ renderBody(expandMacros(req.form.get("body", ""), d)) ~ `</div>`,
                      "text/html; charset=utf-8");
    }

    // ---- Anhänge ------------------------------------------------------
    void upload(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto part = "file" in req.files;
        if (part is null)
            throw new DomainException("Keine Datei ausgewählt");
        auto data = readFile(part.tempPath);
        s.wiki.addAttachment(c.who, req.params["id"], part.filename.name,
                             part.headers.get("Content-Type", "application/octet-stream"), data);
        res.redirect("/pages/" ~ req.params["id"] ~ "#attachments", HTTPStatus.seeOther);
    }

    void download(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto f = s.wiki.downloadAttachment(req.params["id"], c.who);
        sendBinary(res, f.meta.filename, f.meta.mime, f.data);
    }

    void viewAttachment(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto meta = s.wiki.downloadAttachment(req.params["id"], c.who).meta;
        auto p = s.wiki.getPage(meta.pageId, c.who);
        page(res, c, meta.filename, viewerHtml(c, viewerKind(meta.mime, meta.filename), "/attachments/" ~ meta.id, meta.filename, "",
                                               "/pages/" ~ meta.pageId ~ "#attachments"),
             PageOpts("", true, p.spaceKey, p.id, "", "", true));
    }

    void deleteAttachment(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto meta = s.wiki.downloadAttachment(req.params["id"], c.who).meta;
        s.wiki.deleteAttachment(c.who, meta.id);
        res.redirect("/pages/" ~ meta.pageId ~ "#attachments", HTTPStatus.seeOther);
    }

    // ---- Eigene Vorlagen ----------------------------------------------
    void templatesPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto sp = s.wiki.requireRole(req.params["key"], c.who, Role.editor);
        auto list = s.wiki.listTemplates(sp.key, c.who);
        auto o = appender!string;
        o.put(`<h2>` ~ c.t("Vorlagen") ~ `: <a href="/spaces/` ~ e(sp.key) ~ `">` ~ e(sp.name) ~ `</a></h2>`
            ~ `<p class="text-secondary">` ~ c.t("Neue Vorlagen entstehen über „Als Vorlage“ auf einer Seite. Platzhalter im Text:")
            ~ ` <code>{{datum}}</code>, <code>{{autor}}</code>.</p>`);
        if (list.empty)
            o.put(`<em>` ~ c.t("Noch keine eigenen Vorlagen.") ~ `</em>`);
        else
        {
            o.put(`<div class="card"><div class="table-responsive"><table class="table card-table"><thead><tr><th>` ~ c.t("Name") ~ `</th><th>`
                ~ c.t("Beschreibung") ~ `</th><th>` ~ c.t("Autor") ~ `</th><th>` ~ c.t("Erstellt") ~ `</th><th></th></tr></thead><tbody>`);
            foreach (t; list)
                o.put(`<tr><td><a href="/spaces/` ~ e(sp.key) ~ `/new?template=space-` ~ e(t.id) ~ `">` ~ e(t.name) ~ `</a></td><td>` ~ e(t.description)
                    ~ `</td><td>` ~ e(t.author) ~ `</td><td>` ~ ts(t.createdAt) ~ `</td><td><form method="post" action="/templates/` ~ e(t.id)
                    ~ `/delete" onsubmit="return confirm('` ~ jsq(c.t("Vorlage löschen?")) ~ `')">` ~ csrfInput(c)
                    ~ `<button class="btn btn-sm btn-outline-danger">` ~ c.t("Löschen") ~ `</button></form></td></tr>`);
            o.put(`</tbody></table></div></div>`);
        }
        page(res, c, c.t("Vorlagen"), o.data, PageOpts("", false, sp.key, "", "space.templates"));
    }

    void removeTemplate(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto t = s.wiki.getTemplate(req.params["id"], c.who);
        s.wiki.deleteTemplate(c.who, t.id);
        res.redirect("/spaces/" ~ t.spaceKey ~ "/templates", HTTPStatus.seeOther);
    }

    void saveTemplateForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        s.wiki.requireEditPage(p, c.who);
        page(res, c, c.t("Als Vorlage speichern"), `<h2>` ~ c.t("Als Vorlage speichern") ~ `</h2><div class="card"><form class="card-body" method="post" action="/pages/`
            ~ e(p.id) ~ `/save-template">` ~ csrfInput(c)
            ~ `<p class="text-secondary">` ~ e(c.tf("Titel und Inhalt der aktuellen Version von „{0}“ werden als Vorlage dieses Spaces gespeichert.", p.current.title))
            ~ ` ` ~ c.t("Platzhalter:") ~ ` <code>{{datum}}</code>, <code>{{autor}}</code>.</p>`
            ~ `<div class="mb-3"><label class="form-label" for="tname">` ~ c.t("Name der Vorlage") ~ `</label><input class="form-control" id="tname" name="name" maxlength="80" value="`
            ~ e(p.current.title) ~ `" required></div>`
            ~ `<div class="mb-3"><label class="form-label" for="tdesc">` ~ c.t("Kurzbeschreibung (optional)") ~ `</label><input class="form-control" id="tdesc" name="description" maxlength="200"></div>`
            ~ `<button class="btn btn-primary">` ~ c.t("Speichern") ~ `</button> <a class="btn" href="/pages/` ~ e(p.id) ~ `">` ~ c.t("Abbrechen") ~ `</a></form></div>`,
            PageOpts("", false, p.spaceKey, p.id));
    }

    void saveTemplateFromPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto t = s.wiki.saveTemplateFromPage(c.who, req.params["id"], req.form.get("name", ""), req.form.get("description", ""));
        res.redirect("/spaces/" ~ t.spaceKey ~ "/templates", HTTPStatus.seeOther);
    }

    // ---- Seitenberechtigungen -------------------------------------------
    void restrictionsForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        s.wiki.requireEditPage(p, c.who);
        auto o = appender!string;
        o.put(`<h2>` ~ c.t("Berechtigungen") ~ `: <a href="/pages/` ~ e(p.id) ~ `">` ~ e(p.current.title) ~ `</a></h2>`);
        o.put(`<div class="alert alert-info">` ~ c.t("Einschränkungen gelten für diese Seite und alle Unterseiten und verengen nur den Zugriff – Space-Rollen werden dadurch nicht vergeben. Space-Admins und globale Admins sind ausgenommen. Leer = keine Einschränkung.") ~ `</div>`);
        foreach (a; s.wiki.ancestors(p.id, c.who))
            if (a.restrictions.any)
                o.put(`<div class="alert alert-secondary">` ~ c.t("Geerbt von") ~ ` <a href="/pages/` ~ e(a.id) ~ `">` ~ e(a.current.title) ~ `</a>: `
                    ~ c.t("Lesen") ~ ` ` ~ (a.restrictions.viewUsers.empty ? c.t("alle") : e(a.restrictions.viewUsers.join(", ")))
                    ~ ` · ` ~ c.t("Bearbeiten") ~ ` ` ~ (a.restrictions.editUsers.empty ? c.t("alle") : e(a.restrictions.editUsers.join(", "))) ~ `</div>`);
        o.put(`<div class="card"><form class="card-body" method="post" action="/pages/` ~ e(p.id) ~ `/restrictions">` ~ csrfInput(c)
            ~ `<div class="mb-3"><label class="form-label" for="rview">` ~ c.t("Lesen nur für (Benutzernamen, durch Komma oder Zeilenumbruch getrennt)") ~ `</label>`
            ~ `<textarea class="form-control" id="rview" name="view" rows="2">` ~ e(p.restrictions.viewUsers.join(", ")) ~ `</textarea></div>`
            ~ `<div class="mb-3"><label class="form-label" for="redit">` ~ c.t("Bearbeiten nur für") ~ `</label>`
            ~ `<textarea class="form-control" id="redit" name="edit" rows="2">` ~ e(p.restrictions.editUsers.join(", ")) ~ `</textarea>`
            ~ `<div class="form-hint">` ~ c.t("Bearbeiter müssen auch Leseberechtigte sein, wenn „Lesen“ eingeschränkt ist. Du selbst wirst automatisch ergänzt, sofern du kein Space-Admin bist.") ~ `</div></div>`
            ~ `<button class="btn btn-primary">` ~ c.t("Speichern") ~ `</button> <a class="btn" href="/pages/` ~ e(p.id) ~ `">` ~ c.t("Abbrechen") ~ `</a></form></div>`);
        page(res, c, c.t("Berechtigungen"), o.data, PageOpts("", false, p.spaceKey, p.id));
    }

    void saveRestrictions(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        s.wiki.setRestrictions(c.who, req.params["id"], parseUsers(req.form.get("view", "")), parseUsers(req.form.get("edit", "")));
        res.redirect("/pages/" ~ req.params["id"], HTTPStatus.seeOther);
    }

    // ---- Layout -------------------------------------------------------
    void layoutForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        s.wiki.requireEditPage(p, c.who);
        auto imgs = s.wiki.listAttachments(p.id, c.who).filter!(a => isInlineImage(a.mime)).array;
        auto l = p.layout;
        auto o = appender!string;
        o.put(`<h2>` ~ c.t("Layout") ~ `: <a href="/pages/` ~ e(p.id) ~ `">` ~ e(p.current.title) ~ `</a></h2><div class="card"><form class="card-body" method="post" action="/pages/`
            ~ e(p.id) ~ `/layout">` ~ csrfInput(c));
        o.put(`<div class="mb-3"><label class="form-label" for="lwidth">` ~ c.t("Breite") ~ `</label><select class="form-select" id="lwidth" name="width">`
            ~ `<option value="normal"` ~ (l.fullWidth ? "" : " selected") ~ `>` ~ c.t("Normal (zentriert)") ~ `</option>`
            ~ `<option value="full"` ~ (l.fullWidth ? " selected" : "") ~ `>` ~ c.t("Volle Breite") ~ `</option></select></div>`);
        o.put(`<div class="mb-3"><label class="form-check"><input class="form-check-input" type="checkbox" name="hide_sidebar"` ~ (l.hideSidebar ? " checked" : "")
            ~ `><span class="form-check-label">` ~ c.t("Linke Seitenleiste (Navigation) zu Beginn einklappen") ~ `</span></label>`
            ~ `<label class="form-check"><input class="form-check-input" type="checkbox" name="hide_toc"` ~ (l.hideToc ? " checked" : "")
            ~ `><span class="form-check-label">` ~ c.t("Rechte Seitenleiste (Inhaltsverzeichnis) zu Beginn einklappen") ~ `</span></label></div>`);
        o.put(`<div class="mb-3"><label class="form-label" for="icon">` ~ c.t("Icon (Emoji vor dem Titel)") ~ `</label><input class="form-control mb-2" id="icon" name="icon" maxlength="16" value="` ~ e(l.icon) ~ `">`);
        foreach (em; ["📄", "📘", "📝", "🚀", "⚙️", "🔒", "💡", "✅", "⚠️", "📊"])
            o.put(`<button type="button" class="btn btn-sm me-1" onclick="document.getElementById('icon').value='` ~ em ~ `'">` ~ em ~ `</button>`);
        o.put(`<button type="button" class="btn btn-sm" onclick="document.getElementById('icon').value=''">` ~ c.t("kein Icon") ~ `</button></div>`);
        o.put(`<div class="mb-3"><label class="form-label" for="lcover">` ~ c.t("Titelbild") ~ `</label><select class="form-select" id="lcover" name="cover"><option value="">`
            ~ c.t("Kein Titelbild") ~ `</option>`);
        foreach (a; imgs)
            o.put(`<option value="` ~ e(a.id) ~ `"` ~ (a.id == l.coverId ? " selected" : "") ~ `>` ~ e(a.filename) ~ `</option>`);
        o.put(`</select>`);
        if (imgs.empty)
            o.put(`<div class="form-hint">` ~ c.t("Lade zuerst ein Bild (PNG, JPEG, GIF oder WebP) als Anhang an dieser Seite hoch.") ~ `</div>`);
        o.put(`</div><button class="btn btn-primary">` ~ c.t("Speichern") ~ `</button> <a class="btn" href="/pages/` ~ e(p.id) ~ `">` ~ c.t("Abbrechen") ~ `</a></form></div>`);
        page(res, c, c.t("Layout"), o.data, PageOpts("", false, p.spaceKey, p.id));
    }

    void saveLayout(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        PageLayout l;
        l.fullWidth = req.form.get("width", "") == "full";
        l.hideSidebar = req.form.get("hide_sidebar", "").length > 0;
        l.hideToc = req.form.get("hide_toc", "").length > 0;
        l.icon = req.form.get("icon", "").strip;
        l.coverId = req.form.get("cover", "");
        s.wiki.setLayout(c.who, req.params["id"], l);
        res.redirect("/pages/" ~ req.params["id"], HTTPStatus.seeOther);
    }

    // ---- Export -------------------------------------------------------
    void exportMarkdown(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto x = s.wiki.exportPage(req.params["id"], c.who);
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["Content-Disposition"] = contentDisposition("attachment", x.path);
        res.writeBody(x.content, "text/markdown; charset=utf-8");
    }

    void exportSpaceZip(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto key = req.params["key"];
        auto entries = s.wiki.exportSpace(key, c.who);
        res.headers["Content-Disposition"] = contentDisposition("attachment", "neko-workspace-" ~ key ~ ".zip");
        res.writeBody(zipEntries(entries), "application/zip");
    }

    /// Druckansicht: im Browser "Drucken -> Als PDF speichern".
    void printView(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto p = s.wiki.getPage(req.params["id"], c.who);
        auto cur = p.current;
        auto r = renderWithToc(expandFor(p, cur.body, c.who));
        securityHeaders(res);
        res.writeBody(`<!doctype html><html lang="` ~ code(c.lang) ~ `"><head><meta charset="utf-8"><title>` ~ e(cur.title) ~ `</title><style>
body{font-family:system-ui,sans-serif;max-width:800px;margin:2rem auto;padding:0 1rem;line-height:1.55;color:#111}
pre{background:#f4f4f4;padding:.75rem;overflow:auto}code{background:#f4f4f4;padding:0 .2rem}
table{border-collapse:collapse}td,th{border:1px solid #ccc;padding:.3rem .6rem}img{max-width:100%}
.meta{color:#666;font-size:.9em;margin-bottom:1rem}nav ul{list-style:none;padding-left:0}
.alert{border:1px solid #bbb;border-left-width:4px;padding:.5rem .75rem;margin:1rem 0}.badge{border:1px solid #999;padding:0 .3rem;border-radius:3px;font-size:.85em}
.row{display:flex;gap:1rem}.col-md{flex:1}details>summary{font-weight:bold}
@media print{.noprint{display:none}body{margin:0}}</style></head><body>
<p class="noprint"><button onclick="window.print()">` ~ c.t("Drucken / Als PDF speichern") ~ `</button></p>
<h1>` ~ e(cur.title) ~ `</h1><div class="meta">` ~ c.t("Version") ~ ` ` ~ cur.number.to!string ~ ` · ` ~ e(cur.author) ~ ` · ` ~ ts(cur.createdAt) ~ `</div>`
            ~ (r.toc.length ? `<nav>` ~ r.toc ~ `</nav><hr>` : ``) ~ r.html ~ `</body></html>`, "text/html; charset=utf-8");
    }

    // ---- Suche --------------------------------------------------------
    void search(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto q = req.query.get("q", "");
        auto o = appender!string;
        auto hits = s.wiki.search(q, c.who);
        if (hits.empty)
            o.put(`<em>` ~ (q.strip.length ? c.t("Keine Treffer.") : c.t("Suchbegriff eingeben.")) ~ `</em>`);
        else
        {
            o.put(`<div class="list-group">`);
            foreach (p; hits)
                o.put(`<a class="list-group-item" href="/pages/` ~ e(p.id) ~ `"><strong>` ~ e(p.current.title)
                    ~ `</strong> <span class="badge bg-blue-lt">` ~ e(p.spaceKey) ~ `</span></a>`);
            o.put(`</div>`);
        }
        if (req.headers.get("HX-Request", "").length)
        {
            securityHeaders(res);
            res.writeBody(o.data, "text/html; charset=utf-8");
            return;
        }
        page(res, c, c.t("Suche"), `<h2>` ~ c.t("Suche") ~ `</h2><input class="form-control mb-3" type="search" name="q" value="` ~ e(q)
            ~ `" hx-get="/search" hx-trigger="keyup changed delay:300ms, search" hx-target="#results" hx-push-url="false" placeholder="`
            ~ c.t("Suchbegriff…") ~ `" aria-label="` ~ c.t("Suchbegriff…") ~ `" autofocus>`
            ~ `<div id="results" aria-live="polite">` ~ o.data ~ `</div>`, PageOpts(q, false, "", "", "search"));
    }

    // ---- Makros -------------------------------------------------------
    /// Füllt die Makrodaten mit dem, was der aktuelle Benutzer sehen darf.
    private string expandFor(Page p, string source, Principal who)
    {
        if (!source.canFind("{@"))
            return source;
        static MacroItem item(Page x) @safe
        {
            auto v = x.current;
            return MacroItem(x.id, x.parentId, v.title, "/pages/" ~ x.id, v.author, ts(v.createdAt));
        }
        MacroData d;
        auto cur = p.current;
        d.title = cur.title;
        d.space = p.spaceKey;
        d.author = cur.author;
        d.updated = ts(cur.createdAt);
        d.versionNo = cur.number.to!string;
        d.date = Clock.currTime.toISOExtString()[0 .. 10];
        foreach (x; s.wiki.children(p.id, who))
            d.children ~= item(x);
        foreach (x; s.wiki.pagesOfSpace(p.spaceKey, who))
        {
            d.pages ~= item(x);
            if ((x.current.title == "Makros" || x.current.title == "Macros") && x.id != p.id)
                d.library = x.current.body;
        }
        foreach (a; s.wiki.listAttachments(p.id, who))
            d.attachments ~= MacroItem(a.id, "", a.filename, "/attachments/" ~ a.id, a.uploader, ts(a.createdAt), a.mime);
        d.user = who.name;
        if (source.canFind("files"))
        {
            try
                foreach (f; s.files.listAll(who, FileScope.space, p.spaceKey))
                    d.files ~= MacroItem(f.id, f.folder, f.filename, "/files/" ~ f.id, f.uploader, ts(f.createdAt), f.mime);
            catch (WikiException)
            {
            }
        }
        // {@include page="ID oder Titel"}: nur Seiten desselben Spaces, die der Leser sehen darf
        auto spaceKey = p.spaceKey;
        d.include = (string pageRef) @safe {
            try
            {
                foreach (x; s.wiki.pagesOfSpace(spaceKey, who))
                    if (x.id == pageRef || x.current.title == pageRef)
                        return s.wiki.getPage(x.id, who).current.body;
            }
            catch (WikiException)
            {
            }
            return cast(string) null;
        };
        return expandMacros(source, d);
    }

    // ---- Editor -------------------------------------------------------
    private string editor(Ctx c, string action, string title, string body_, string parent, bool isEdit)
    {
        string b(string label, string pre, string post, string ph, string cls = "")
        {
            // pre/post/ph enthalten bewusst JS-Escapes wie \n; nur Anführungszeichen und HTML maskieren
            return `<button type="button" class="btn btn-sm` ~ (cls.length ? " " ~ cls : "") ~ `" onclick="fmt('` ~ e(pre) ~ `','` ~ e(post) ~ `','`
                ~ e(ph.replace("'", "\\'")) ~ `')">` ~ label ~ `</button>`;
        }
        auto col1 = c.t("Spalte A"), col2 = c.t("Spalte B");
        return `<h2>` ~ (isEdit ? c.t("Seite bearbeiten") : c.t("Neue Seite")) ~ `</h2>
<form method="post" action="` ~ e(action) ~ `">` ~ csrfInput(c) ~ `<input type="hidden" name="parent" value="` ~ e(parent) ~ `">
<div class="row g-3"><div class="col-12"><input class="form-control form-control-lg" name="title" placeholder="` ~ c.t("Titel") ~ `" aria-label="` ~ c.t("Titel")
            ~ `" value="` ~ e(title) ~ `" required></div>
<div class="col-12"><div class="btn-list mb-1" role="toolbar" aria-label="` ~ c.t("Formatierung") ~ `">`
            ~ b(`<b>B</b>`, `**`, `**`, c.t("fett")) ~ b(`<i>I</i>`, `*`, `*`, c.t("kursiv"))
            ~ b(`H2`, `\n## `, ``, c.t("Überschrift")) ~ b(`H3`, `\n### `, ``, c.t("Überschrift"))
            ~ b(`• ` ~ c.t("Liste"), `\n* `, ``, c.t("Listenpunkt")) ~ b(`1. ` ~ c.t("Liste"), `\n1. `, ``, c.t("Schritt"))
            ~ b(c.t("Zitat"), `\n> `, ``, c.t("Zitat")) ~ b(`&lt;/&gt;`, `\u0060`, `\u0060`, `code`)
            ~ b(c.t("Codeblock"), `\n\u0060\u0060\u0060\n`, `\n\u0060\u0060\u0060\n`, `Code`)
            ~ b(c.t("Link"), `[`, `](https://)`, c.t("Linktext"))
            ~ b(c.t("Tabelle"), ``, ``, `\n| ` ~ col1 ~ ` | ` ~ col2 ~ ` |\n|---|---|\n|  |  |\n`)
            ~ `</div><div class="btn-list mb-2">`
            ~ b(c.t("Info"), `\n:::info\n`, `\n:::\n`, c.t("Information"), "btn-info")
            ~ b(c.t("Warnung"), `\n:::warning\n`, `\n:::\n`, c.t("Achtung"), "btn-warning")
            ~ b(c.t("Erfolg"), `\n:::success\n`, `\n:::\n`, c.t("Erledigt"), "btn-success")
            ~ b(c.t("Gefahr"), `\n:::danger\n`, `\n:::\n`, c.t("Kritisch"), "btn-danger")
            ~ b(c.t("Notiz"), `\n:::note\n`, `\n:::\n`, c.t("Notiz"))
            ~ b(c.t("Karte"), `\n:::card\n`, `\n:::\n`, c.t("Inhalt"))
            ~ b(c.t("2 Spalten"), `\n:::columns\n`, `\n|||\n` ~ c.t("Spalte 2") ~ `\n:::\n`, c.t("Spalte 1"))
            ~ b(c.t("Aufklappbar"), `\n:::expand ` ~ c.t("Titel") ~ `\n`, `\n:::\n`, c.t("Versteckter Inhalt"))
            ~ b(c.t("Status"), `[[green:`, `]]`, c.t("FERTIG"))
            ~ `</div><div class="btn-list mb-2">`
            ~ b(`◇ Mermaid`, `\n\u0060\u0060\u0060mermaid\n`, `\n\u0060\u0060\u0060\n`, `flowchart LR\n  A[Start] --> B{OK?}\n  B -- ` ~ c.t("ja") ~ ` --> C[` ~ c.t("Fertig") ~ `]\n  B -- ` ~ c.t("nein") ~ ` --> A`)
            ~ b(`📄 PDF`, `\n::pdf `, `\n`, `/files/ID`)
            ~ b(`🧩 draw.io`, `\n::drawio `, `\n`, `/files/ID`)
            ~ b(`{@} ` ~ c.t("Tabelle der Unterseiten"), `\n{@table in="children" columns="title,author,updated" sort="title"}\n`, ``, ``)
            ~ b(`{@} ` ~ c.t("Seite einbinden"), `{@include page="`, `"}`, c.t("Seitentitel"))
            ~ `<a class="btn btn-sm btn-ghost-primary" href="/help/macros" target="_blank" rel="noopener">❓ ` ~ c.t("Makros & Diagramme – Beispiele") ~ `</a>`
            ~ `</div>
<details class="mb-2"><summary class="text-secondary small">` ~ c.t("Syntax-Hilfe") ~ `</summary><pre class="small mb-0">:::info | warning | success | danger | note | card
Text (Markdown)
:::

:::columns
` ~ c.t("Spalte 1") ~ `
|||
` ~ c.t("Spalte 2") ~ `
:::

:::expand ` ~ c.t("Titel") ~ `
` ~ c.t("Aufklappbarer Inhalt") ~ `
:::

[[green:` ~ c.t("FERTIG") ~ `]]  [[yellow:` ~ c.t("IN ARBEIT") ~ `]]  [[red:` ~ c.t("OFFEN") ~ `]]  [[blue:INFO]]  [[gray:` ~ c.t("ENTWURF") ~ `]]

` ~ "```" ~ `mermaid
flowchart LR
  A --> B
` ~ "```" ~ `

::pdf /files/ID 600
::drawio /files/ID

` ~ c.t("Makros (Daten erst nach dem Speichern):") ~ `
{@title} {@author} {@updated} {@version} {@date}
{@children} {@tree} {@recent limit="5"} {@attachments}
{@set name="team" value="Alpha"} {@team}
{@if has="children"} ... {@else} ... {@end}
{@for in="children"} {@item.link} {@end}
{@define name="hint" params="text"} ... {@text} ... {@end}
{@table in="children" columns="title,author,updated" sort="-updated" limit="10"}
{@count in="pages"}  {@date add="7" format="de"}  {@user}  {@status color="green" text="OK"}
{@panel type="warning" title="..."} ... {@end}   {@include page="..."}   {@files folder="..."}</pre></details>
<script>function fmt(pre,post,ph){var t=document.getElementById('body');var s=t.selectionStart,e=t.selectionEnd,v=t.value;var sel=v.substring(s,e)||ph;t.value=v.substring(0,s)+pre+sel+post+v.substring(e);t.focus();t.selectionStart=s+pre.length;t.selectionEnd=s+pre.length+sel.length;t.dispatchEvent(new Event('keyup'));}</script>
</div>
<div class="col-lg-6"><textarea id="body" class="form-control font-monospace" name="body" rows="24" placeholder="Markdown…" aria-label="Markdown" hx-post="/preview" hx-trigger="load, keyup changed delay:400ms" hx-target="#preview" hx-vals='{"csrf": "` ~ e(c.csrf) ~ `"}'>` ~ e(body_) ~ `</textarea></div>
<div class="col-lg-6"><div class="card"><div class="card-header"><h3 class="card-title">` ~ c.t("Vorschau") ~ `</h3></div><div class="card-body markdown" id="preview" aria-live="polite"></div></div></div>
<div class="col-md-9"><input class="form-control" name="note" placeholder="` ~ c.t("Änderungsnotiz (optional)") ~ `" aria-label="` ~ c.t("Änderungsnotiz (optional)") ~ `"></div>
<div class="col-md-3"><button class="btn btn-primary w-100">` ~ c.t("Speichern") ~ `</button></div></div></form>`;
    }
}

/// Für JavaScript-Strings in einfachen Anführungszeichen innerhalb von HTML-Attributen.
string jsq(string s) @safe
{
    return e(s.replace(`\`, `\\`).replace(`'`, `\'`));
}

/// Liefert Binärinhalte sicher aus: nur bekannte Bildtypen inline, alles andere als Download.
void sendBinary(HTTPServerResponse res, string filename, string mime, const(ubyte)[] data) @safe
{
    auto m = toLower(mime.strip);
    bool inlineOk = isInlineImage(m);
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["Content-Security-Policy"] = "default-src 'none'; sandbox";
    res.headers["Cache-Control"] = "private, max-age=300";
    res.headers["Content-Disposition"] = contentDisposition(inlineOk ? "inline" : "attachment", filename);
    res.writeBody(data, inlineOk ? m : "application/octet-stream");
}
