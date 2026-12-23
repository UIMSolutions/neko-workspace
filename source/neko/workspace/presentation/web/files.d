/// Dateiablage: "Meine Dateien" und Space-Ablagen mit virtuellen Ordnern, Upload (auch per Drag & Drop),
/// Umbenennen/Verschieben, Löschen und sicherer Auslieferung.
module neko.workspace.presentation.web.files;

import std.algorithm : canFind, startsWith;
import std.array : appender, empty, join, split;
import std.conv : to;
import std.string : strip;
import std.uri : encodeComponent;

import vibe.core.file : readFile;
import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.http.status : HTTPStatus;

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.presentation.web.base;
import neko.workspace.presentation.web.helpers;
import neko.workspace.presentation.web.i18n;
import neko.workspace.presentation.web.wiki : jsq, sendBinary;
import neko.workspace.presentation.web.i18n : code;

@safe:

private string q(string s) @trusted { return encodeComponent(s); }

class FilesController : WebBase
{
    this(URLRouter r, WebServices s)
    {
        super(s);
        r.get("/files", wrap(&myFiles));
        r.post("/files", wrap(&uploadMine));
        r.get("/spaces/:key/files", wrap(&spaceFiles));
        r.post("/spaces/:key/files", wrap(&uploadSpace));
        r.post("/files/drawio", wrap(&newDiagramMine));
        r.post("/spaces/:key/files/drawio", wrap(&newDiagramSpace));
        r.get("/files/:id", wrap(&download));
        r.get("/files/:id/view", wrap(&view));
        r.get("/files/:id/drawio", wrap(&drawioEditor));
        r.post("/files/:id/content", wrap(&saveContent));
        r.post("/files/:id/rename", wrap(&rename));
        r.post("/files/:id/delete", wrap(&remove));
    }

    private static string baseUrl(FileScope sc, string owner)
    {
        return sc == FileScope.user ? "/files" : "/spaces/" ~ owner ~ "/files";
    }

    private static string folderUrl(FileScope sc, string owner, string folder)
    {
        return baseUrl(sc, owner) ~ (folder.length ? "?folder=" ~ q(folder) : "");
    }

    void myFiles(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        if (c.who.anonymous)
            throw new UnauthorizedException();
        render(req, res, c, FileScope.user, c.who.name, c.t("Meine Dateien"), "files", "");
    }

    void spaceFiles(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto sp = s.wiki.getSpace(req.params["key"], c.who);
        render(req, res, c, FileScope.space, sp.key, c.t("Dateiablage") ~ ": " ~ sp.name, "space.files", sp.key);
    }

    private void render(HTTPServerRequest req, HTTPServerResponse res, Ctx c, FileScope sc, string owner, string title,
                        string section, string spaceKey)
    {
        auto folderParam = req.query.get("folder", "");
        auto parentParam = req.query.get("base", ""); // "Neuer Ordner" relativ zum aktuellen Ordner
        if (parentParam.length && folderParam.length)
            folderParam = parentParam ~ "/" ~ folderParam;
        auto listing = s.files.browse(c.who, sc, owner, folderParam);
        bool canUpload = s.files.canUpload(c.who, sc, owner);
        auto base = baseUrl(sc, owner);
        auto o = appender!string;

        o.put(`<div class="d-flex flex-wrap justify-content-between gap-2 mb-2"><h2 class="mb-0">` ~ e(title) ~ `</h2>`
            ~ `<span class="text-secondary align-self-center">` ~ c.t("Belegt:") ~ ` ` ~ formatSize(listing.usage) ~ `</span></div>`);

        // Brotkrumen der Ordner
        o.put(`<ol class="breadcrumb mb-3"><li class="breadcrumb-item"><a href="` ~ e(base) ~ `">` ~ c.t("Alle Dateien") ~ `</a></li>`);
        string acc;
        auto segs = listing.folder.length ? listing.folder.split("/") : null;
        foreach (i, seg; segs)
        {
            acc ~= (acc.length ? "/" : "") ~ seg;
            o.put(i + 1 == segs.length ? `<li class="breadcrumb-item active" aria-current="page">📂 ` ~ e(seg) ~ `</li>`
                                       : `<li class="breadcrumb-item"><a href="` ~ e(folderUrl(sc, owner, acc)) ~ `">` ~ e(seg) ~ `</a></li>`);
        }
        o.put(`</ol>`);

        if (canUpload)
        {
            o.put(`<div class="row g-3 mb-3"><div class="col-lg-8"><form class="wk-dropzone" method="post" action="` ~ e(base) ~ `" enctype="multipart/form-data">`
                ~ csrfInput(c) ~ `<input type="hidden" name="folder" value="` ~ e(listing.folder) ~ `">`
                ~ `<div class="row g-2 align-items-center"><div class="col-md-8"><input class="form-control" type="file" name="file" multiple required aria-label="`
                ~ c.t("Datei") ~ `"></div><div class="col-md-4"><button class="btn btn-primary w-100">` ~ c.t("Hochladen") ~ `</button></div></div>`
                ~ `<div class="form-hint mt-1">` ~ e(c.tf("Dateien hierher ziehen oder auswählen · max. {0} je Datei", formatSize(s.files.maxFileBytes))) ~ `</div></form></div>`
                ~ `<div class="col-lg-4"><form class="d-flex gap-2" method="get" action="` ~ e(base) ~ `"><input type="hidden" name="base" value="` ~ e(listing.folder) ~ `">`
                ~ `<input class="form-control" name="folder" placeholder="` ~ c.t("Neuer Ordner") ~ `" aria-label="` ~ c.t("Neuer Ordner") ~ `" required>`
                ~ `<button class="btn">` ~ c.t("Öffnen") ~ `</button></form><div class="form-hint">` ~ c.t("Ordner entstehen, sobald eine Datei darin liegt.") ~ `</div>`
                ~ `<form class="d-flex gap-2 mt-2" method="post" action="` ~ e(base) ~ `/drawio">` ~ csrfInput(c) ~ `<input type="hidden" name="folder" value="` ~ e(listing.folder) ~ `">`
                ~ `<input class="form-control" name="name" placeholder="` ~ c.t("Name des Diagramms") ~ `" aria-label="` ~ c.t("Name des Diagramms") ~ `" required maxlength="80">`
                ~ `<button class="btn text-nowrap">🧩 ` ~ c.t("Neues Diagramm") ~ `</button></form></div></div>`);
        }

        o.put(`<div class="card"><div class="table-responsive"><table class="table table-vcenter card-table"><thead><tr><th>` ~ c.t("Name") ~ `</th><th>`
            ~ c.t("Größe") ~ `</th><th>` ~ c.t("Hochgeladen von") ~ `</th><th>` ~ c.t("Datum") ~ `</th><th></th></tr></thead><tbody>`);
        if (listing.folder.length)
        {
            auto parent = listing.folder.canFind("/") ? listing.folder[0 .. listing.folder.length - segs[$ - 1].length - 1] : "";
            o.put(`<tr><td colspan="5"><a href="` ~ e(folderUrl(sc, owner, parent)) ~ `">⬆️ ` ~ c.t("übergeordneter Ordner") ~ `</a></td></tr>`);
        }
        foreach (sub; listing.subfolders)
            o.put(`<tr><td colspan="5"><a href="` ~ e(folderUrl(sc, owner, (listing.folder.length ? listing.folder ~ "/" : "") ~ sub)) ~ `">📁 `
                ~ e(sub) ~ `</a></td></tr>`);
        if (listing.subfolders.empty && listing.files.empty)
            o.put(`<tr><td colspan="5" class="text-secondary"><em>` ~ c.t("Dieser Ordner ist leer.") ~ `</em></td></tr>`);
        foreach (f; listing.files)
        {
            auto id = e(f.id);
            o.put(`<tr><td>` ~ (isInlineImage(f.mime) ? `🖼️ ` : `📄 `) ~ `<a href="/files/` ~ id ~ `">` ~ e(f.filename) ~ `</a>`
                ~ (isInlineImage(f.mime) ? `<div class="text-secondary small">` ~ c.t("Einbetten:") ~ ` <code>![](/files/` ~ id ~ `)</code></div>`
                                         : viewerKind(f.mime, f.filename).length ? `<div class="text-secondary small">` ~ c.t("Einbetten:") ~ ` <code>::` ~ viewerKind(f.mime, f.filename) ~ ` /files/` ~ id ~ `</code></div>`
                : `<div class="text-secondary small">` ~ c.t("Verlinken:") ~ ` <code>[` ~ e(f.filename) ~ `](/files/` ~ id ~ `)</code></div>`)
                ~ `</td><td class="text-nowrap">` ~ formatSize(f.size) ~ `</td><td>` ~ e(f.uploader) ~ `</td><td class="text-nowrap">` ~ ts(f.createdAt)
                ~ `</td><td class="text-end text-nowrap">`);
            auto kind = viewerKind(f.mime, f.filename);
            if (kind.length)
                o.put(`<a class="btn btn-sm" href="/files/` ~ id ~ `/view">` ~ c.t("Ansehen") ~ `</a> `);
            bool mayEdit = s.files.canModify(c.who, f);
            if (kind == "drawio" && mayEdit)
                o.put(`<a class="btn btn-sm" href="/files/` ~ id ~ `/drawio">` ~ c.t("In draw.io bearbeiten") ~ `</a> `);
            if (mayEdit)
                o.put(`<details class="d-inline-block text-start"><summary class="btn btn-sm">` ~ c.t("Umbenennen") ~ `</summary>`
                    ~ `<form class="card card-body mt-1 p-2" style="min-width:18rem" method="post" action="/files/` ~ id ~ `/rename">` ~ csrfInput(c)
                    ~ `<label class="form-label small mb-1">` ~ c.t("Ordner") ~ `</label><input class="form-control form-control-sm mb-2" name="folder" value="` ~ e(f.folder) ~ `">`
                    ~ `<label class="form-label small mb-1">` ~ c.t("Dateiname") ~ `</label><input class="form-control form-control-sm mb-2" name="filename" value="` ~ e(f.filename)
                    ~ `" required><button class="btn btn-sm btn-primary">` ~ c.t("Speichern") ~ `</button></form></details> `
                    ~ `<form class="d-inline" method="post" action="/files/` ~ id ~ `/delete" onsubmit="return confirm('` ~ jsq(c.t("Datei löschen?")) ~ `')">`
                    ~ csrfInput(c) ~ `<button class="btn btn-sm btn-outline-danger">` ~ c.t("Löschen") ~ `</button></form>`);
            o.put(`</td></tr>`);
        }
        o.put(`</tbody></table></div></div>`);

        auto info = `<dl class="wk-meta"><dt>` ~ c.t("Ablage") ~ `</dt><dd>` ~ (sc == FileScope.user ? c.t("persönlich") : e(owner)) ~ `</dd><dt>`
            ~ c.t("Belegt") ~ `</dt><dd>` ~ formatSize(listing.usage) ~ `</dd><dt>` ~ c.t("Dateien in diesem Ordner") ~ `</dt><dd>`
            ~ listing.files.length.to!string ~ `</dd></dl><div class="text-secondary small">`
            ~ (sc == FileScope.user ? c.t("Persönliche Dateien sind nur für dich sichtbar. Bilder lassen sich trotzdem nur einbetten, wenn der Leser Zugriff hat.")
                                    : c.t("Space-Dateien sehen alle, die den Space lesen dürfen. Hochladen dürfen Bearbeiter mit dem Recht „Dateien hochladen“."))
            ~ `</div>`;
        page(res, c, title, o.data, PageOpts("", false, spaceKey, "", section, panel(c.t("Dateiablage"), info)));
    }

    private void doUpload(HTTPServerRequest req, HTTPServerResponse res, FileScope sc, string owner)
    {
        auto c = ctx(req, res);
        auto folder = req.form.get("folder", "");
        size_t n;
        foreach (name, part; req.files.byKeyValue)
        {
            if (name != "file" || !part.filename.name.length)
                continue;
            auto data = readFile(part.tempPath);
            s.files.upload(c.who, sc, owner, folder, part.filename.name, part.headers.get("Content-Type", "application/octet-stream"), data);
            n++;
        }
        if (n == 0)
            throw new DomainException("Keine Datei ausgewählt");
        string f;
        normalizeFolder(folder, f);
        res.redirect(folderUrl(sc, owner, f), HTTPStatus.seeOther);
    }

    void uploadMine(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        if (c.who.anonymous)
            throw new UnauthorizedException();
        doUpload(req, res, FileScope.user, c.who.name);
    }

    void uploadSpace(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto sp = s.wiki.getSpace(req.params["key"], c.who);
        doUpload(req, res, FileScope.space, sp.key);
    }

    // ---- Viewer und draw.io --------------------------------------------
    void view(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto f = s.files.get(c.who, req.params["id"]);
        auto kind = viewerKind(f.mime, f.filename);
        auto back = folderUrl(f.scope_, f.owner, f.folder);
        auto edit = kind == "drawio" && s.files.canModify(c.who, f) ? "/files/" ~ f.id ~ "/drawio" : "";
        page(res, c, f.filename, viewerHtml(c, kind, "/files/" ~ f.id, f.filename, edit, back),
             PageOpts("", true, f.scope_ == FileScope.space ? f.owner : "", "", f.scope_ == FileScope.space ? "space.files" : "files", "", true));
    }

    private void newDiagram(HTTPServerRequest req, HTTPServerResponse res, FileScope sc, string owner)
    {
        auto c = ctx(req, res);
        auto name = req.form.get("name", "").strip;
        if (!isDrawio(name))
            name ~= ".drawio";
        auto f = s.files.upload(c.who, sc, owner, req.form.get("folder", ""), name, "application/vnd.jgraph.mxfile",
                                cast(const(ubyte)[]) emptyDrawio);
        res.redirect("/files/" ~ f.id ~ "/drawio", HTTPStatus.seeOther);
    }

    void newDiagramMine(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        if (c.who.anonymous)
            throw new UnauthorizedException();
        newDiagram(req, res, FileScope.user, c.who.name);
    }

    void newDiagramSpace(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto sp = s.wiki.getSpace(req.params["key"], c.who);
        newDiagram(req, res, FileScope.space, sp.key);
    }

    /// Eingebetteter diagrams.net-Editor (embed.diagrams.net, Protokoll "json"). Das Diagramm wird im
    /// Browser zwischen Neko-Workspace und dem Editor-iframe ausgetauscht und per POST /files/:id/content gespeichert.
    void drawioEditor(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto f = s.files.get(c.who, req.params["id"]);
        if (!s.files.canModify(c.who, f))
            throw new ForbiddenException("Nur der Hochladende, Space-Admins oder Inhaber des Rechts files.manage dürfen diese Datei ändern");
        if (!isDrawio(f.filename))
            throw new DomainException("Keine draw.io-Datei");
        auto back = "/files/" ~ e(f.id) ~ "/view";
        auto o = `<div class="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2"><h2 class="mb-0">🧩 ` ~ e(f.filename) ~ `</h2>`
            ~ `<div class="d-flex align-items-center gap-2"><span id="wk-drawio-status" class="text-secondary small" aria-live="polite"></span>`
            ~ `<a class="btn" href="` ~ back ~ `">` ~ c.t("Schließen") ~ `</a></div></div>`
            ~ `<div class="alert alert-info py-2 small">` ~ c.t("Der Editor wird von diagrams.net geladen; das Diagramm bleibt im Browser und wird nur in Neko-Workspace gespeichert.") ~ `</div>`
            ~ `<iframe id="wk-drawio-editor" class="wk-drawio-frame" title="draw.io" data-src="/files/` ~ e(f.id) ~ `" data-save="/files/` ~ e(f.id) ~ `/content"`
            ~ ` data-back="` ~ back ~ `" data-csrf="` ~ e(c.csrf) ~ `" data-saved="` ~ c.t("Gespeichert") ~ `" data-error="` ~ c.t("Speichern fehlgeschlagen") ~ `"`
            ~ ` src="https://embed.diagrams.net/?embed=1&amp;proto=json&amp;spin=1&amp;saveAndExit=1&amp;noSaveBtn=0&amp;ui=kennedy&amp;lang=` ~ code(c.lang) ~ `"></iframe>`;
        page(res, c, f.filename, o, PageOpts("", true, f.scope_ == FileScope.space ? f.owner : "", "", "", "", true, true));
    }

    void saveContent(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto f = s.files.get(c.who, req.params["id"]);
        auto xml = req.form.get("xml", "");
        if (isDrawio(f.filename) && !looksLikeDrawio(xml))
            throw new DomainException("Keine draw.io-Datei");
        s.files.replaceContent(c.who, f.id, cast(const(ubyte)[]) xml);
        securityHeaders(res);
        res.writeBody(`{"ok":true}`, "application/json");
    }

    void download(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto f = s.files.download(c.who, req.params["id"]);
        sendBinary(res, f.meta.filename, f.meta.mime, f.data);
    }

    void rename(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto f = s.files.rename(c.who, req.params["id"], req.form.get("folder", ""), req.form.get("filename", ""));
        res.redirect(folderUrl(f.scope_, f.owner, f.folder), HTTPStatus.seeOther);
    }

    void remove(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        auto f = s.files.get(c.who, req.params["id"]);
        s.files.remove(c.who, f.id);
        res.redirect(folderUrl(f.scope_, f.owner, f.folder), HTTPStatus.seeOther);
    }
}

/// "pdf", "drawio", "image" oder "" (kein eingebauter Viewer).
string viewerKind(string mime, string filename) @safe
{
    if (isPdf(mime, filename))
        return "pdf";
    if (isDrawio(filename))
        return "drawio";
    if (isInlineImage(mime))
        return "image";
    return "";
}

/// Inhalt einer Viewer-Seite (PDF.js, diagrams.net-Viewer oder Bild).
string viewerHtml(Ctx c, string kind, string url, string filename, string editUrl, string backUrl) @safe
{
    auto head = `<div class="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-3"><h2 class="mb-0">` ~ e(filename) ~ `</h2><div class="btn-list">`
        ~ (editUrl.length ? `<a class="btn btn-primary" href="` ~ e(editUrl) ~ `">` ~ c.t("In draw.io bearbeiten") ~ `</a>` : ``)
        ~ `<a class="btn" href="` ~ e(url) ~ `">` ~ c.t("Herunterladen") ~ `</a>`
        ~ (backUrl.length ? `<a class="btn" href="` ~ e(backUrl) ~ `">` ~ c.t("Zurück") ~ `</a>` : ``) ~ `</div></div>`;
    final switch (kind)
    {
    case "pdf":
        return head ~ `<div class="wk-embed wk-pdf" data-src="` ~ e(url) ~ `" style="height:calc(100vh - 12rem)"><a href="` ~ e(url) ~ `">📄 PDF</a></div>`;
    case "drawio":
        return head ~ `<div class="wk-embed wk-drawio" data-src="` ~ e(url) ~ `"><a href="` ~ e(url) ~ `">🧩 draw.io</a></div>`;
    case "image":
        return head ~ `<div class="card"><div class="card-body text-center"><img src="` ~ e(url) ~ `" alt="` ~ e(filename) ~ `" style="max-width:100%"></div></div>`;
    case "":
        return head ~ `<div class="alert alert-secondary">` ~ c.t("Für diesen Dateityp gibt es keine Vorschau.") ~ `</div>`;
    }
}
