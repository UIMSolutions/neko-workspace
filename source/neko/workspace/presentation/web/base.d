/// Gemeinsame Basis aller Web-Controller: Anfragekontext, Sprache, CSRF, Fehlerbehandlung,
/// Seitenleisten und das Rendern des Diet-Layouts (views/layout.dt).
module neko.workspace.presentation.web.base;

import std.algorithm : canFind, filter;
import std.array : appender, Appender, array, empty;
import std.conv : to;
import std.uri : encodeComponent;

import vibe.http.common : HTTPMethod;
import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.http.session : Session;
import vibe.http.status : HTTPStatus;

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.infrastructure.security : randomHex;
import neko.workspace.presentation.web.helpers;
import neko.workspace.presentation.web.i18n;

alias Handler = void delegate(HTTPServerRequest, HTTPServerResponse) @safe;

/// Alle Anwendungsdienste, die die Weboberfläche nutzt.
struct WebServices
{
    WikiService wiki;
    AuthService auth;
    AdminService admin;
    FileService files;
    Lang defaultLang = Lang.de;
    string projectsOrigin;
    import neko.workspace.infrastructure.mail : MailFolders;
    MailFolders mail;
}

/// Pro Anfrage: wer ist angemeldet, CSRF-Token der Session, Sprache und Pfad.
struct Ctx
{
    Principal who;
    string csrf;
    Lang lang;
    string path;

    string t(string german) const @safe nothrow { return tr(lang, german); }
    string tf(string german, const string[] args...) const @safe { return trf(lang, german, args); }
}

/// Optionen für eine Seite im Layout.
struct PageOpts
{
    string q;              /// Suchbegriff in der Kopfzeile
    bool wide;             /// volle Breite
    string spaceKey;       /// aktiver Space (linke Seitenleiste zeigt dessen Seitenbaum)
    string activePage;     /// aktive Seite im Seitenbaum
    string section;        /// aktiver Menüpunkt, z. B. "home", "files", "admin.users"
    string right;          /// HTML der rechten Seitenleiste; leer -> "Zuletzt geändert"
    bool noRight;          /// rechte Seitenleiste ganz weglassen
    bool leftCollapsed;    /// linke Seitenleiste zu Beginn eingeklappt (Seitenlayout)
    bool rightCollapsed;   /// rechte Seitenleiste zu Beginn eingeklappt (Seitenlayout)
}

/// Daten für views/layout.dt.
struct LayoutView
{
    string title;
    string content;
    string leftNav;
    string rightPanel;
    string q;
    bool wide;
    bool leftCollapsed;
    bool rightCollapsed;
    Ctx c;
    string displayName;

    string t(string german) const @safe nothrow { return c.t(german); }
    @property string langCode() const @safe nothrow { return code(c.lang); }
    @property bool hasRight() const @safe nothrow { return rightPanel.length > 0; }
    string langUrl(string lang) const @safe { return "/lang/" ~ lang ~ "?back=" ~ (() @trusted => encodeComponent(c.path))(); }
}

abstract class WebBase
{
    protected WebServices s;

    this(WebServices s) @safe { this.s = s; }

    // ---- Fehlerbehandlung + CSRF-Prüfung ------------------------------
    protected HTTPServerRequestDelegate wrap(Handler h) @safe
    {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            try
            {
                if (req.method == HTTPMethod.POST)
                    checkCsrf(req);
                h(req, res);
            }
            catch (UnauthorizedException)
                res.redirect("/login?back=" ~ (() @trusted => encodeComponent(req.requestURI))(), HTTPStatus.seeOther);
            catch (ForbiddenException ex)
            {
                auto c = ctx(req, res);
                s.wiki.recordAccessDenied(c.who, req.requestURI);
                page(res, c, c.t("Verboten"), alertBox(c, c.tf(ex.messageTemplate, ex.args), "danger"), PageOpts.init, 403);
            }
            catch (NotFoundException ex)
            {
                auto c = ctx(req, res);
                page(res, c, c.t("Nicht gefunden"), alertBox(c, c.tf(ex.messageTemplate, ex.args), "warning"), PageOpts.init, 404);
            }
            catch (WikiException ex)
            {
                auto c = ctx(req, res);
                page(res, c, c.t("Fehler"), alertBox(c, c.tf(ex.messageTemplate, ex.args), "danger"), PageOpts.init, 400);
            }
        };
    }

    private void checkCsrf(HTTPServerRequest req) @safe
    {
        auto sess = req.session;
        auto expected = sess ? sess.get!string("csrf", "") : "";
        auto got = req.form.get("csrf", req.headers.get("X-CSRF-Token", ""));
        if (expected.empty || expected != got)
            throw new DomainException("Ungültiges oder fehlendes CSRF-Token – bitte Seite neu laden.");
    }

    protected Ctx ctx(HTTPServerRequest req, HTTPServerResponse res) @safe
    {
        Session sess = req.session;
        if (!sess)
        {
            sess = res.startSession();
            sess.set("csrf", randomHex(16));
        }
        auto user = sess.get!string("user", "");
        return Ctx(user.length ? s.auth.principalFor(user) : Principal.anon, sess.get!string("csrf", ""),
                   languageOf(req), req.requestURI);
    }

    /// Cookie "neko_lang" -> Accept-Language -> Konfiguration.
    protected Lang languageOf(HTTPServerRequest req) @safe
    {
        auto ck = req.cookies.get("neko_lang", "");
        if (ck.length)
            return parseLang(ck, s.defaultLang);
        return fromAcceptLanguage(req.headers.get("Accept-Language", ""), s.defaultLang);
    }

    protected void startLoggedInSession(HTTPServerRequest req, HTTPServerResponse res, string user) @safe
    {
        if (req.session)
            res.terminateSession(); // neue Session gegen Session-Fixation
        auto sess = res.startSession();
        sess.set("user", user);
        sess.set("csrf", randomHex(16));
    }

    protected static void securityHeaders(HTTPServerResponse res) @safe
    {
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["X-Frame-Options"] = "SAMEORIGIN";
        res.headers["Referrer-Policy"] = "same-origin";
    }

    // ---- Layout ---------------------------------------------------------
    protected void page(HTTPServerResponse res, Ctx c, string title, string content, PageOpts o = PageOpts.init,
                        int status = 200) @trusted
    {
        LayoutView vm;
        vm.title = title;
        vm.content = content;
        vm.q = o.q;
        vm.wide = o.wide;
        vm.c = c;
        vm.displayName = c.who.anonymous ? "" : s.auth.displayName(c.who.name);
        vm.leftNav = leftNav(c, o);
        vm.rightPanel = o.noRight ? "" : (o.right.length ? o.right : recentPanel(c));
        vm.leftCollapsed = o.leftCollapsed;
        vm.rightCollapsed = o.rightCollapsed;
        res.statusCode = status;
        securityHeaders(res);
        res.headers["Cache-Control"] = "no-store";
        res.render!("layout.dt", vm);
    }

    protected string csrfInput(Ctx c) @safe
    {
        return `<input type="hidden" name="csrf" value="` ~ e(c.csrf) ~ `">`;
    }

    protected string alertBox(Ctx c, string msg, string kind) @safe
    {
        return `<div class="alert alert-` ~ kind ~ `">` ~ e(msg) ~ `</div><a class="btn" href="/">` ~ c.t("Startseite") ~ `</a>`;
    }

    protected string roleLabel(Ctx c, Role r) @safe
    {
        final switch (r)
        {
        case Role.none:   return c.t("keine");
        case Role.viewer: return c.t("Betrachter");
        case Role.editor: return c.t("Bearbeiter");
        case Role.admin:  return c.t("Space-Admin");
        }
    }

    // ---- Linke Seitenleiste: Navigation ---------------------------------
    private static string navItem(string href, string icon, string label, bool active) @safe
    {
        return `<a class="wk-nav-link` ~ (active ? ` active" aria-current="page` : ``) ~ `" href="` ~ href ~ `"><span class="wk-nav-icon">`
            ~ icon ~ `</span><span>` ~ e(label) ~ `</span></a>`;
    }

    protected string leftNav(Ctx c, PageOpts o) @safe
    {
        auto n = appender!string;
        n.put(`<nav class="wk-nav">`);
        n.put(navItem("/", "🏠", c.t("Startseite"), o.section == "home"));
        n.put(navItem("/search", "🔎", c.t("Suche"), o.section == "search"));
        n.put(navItem("/help/macros", "❓", c.t("Makros & Diagramme"), o.section == "help"));
        if (!c.who.anonymous)
            n.put(navItem("/files", "🗂️", c.t("Meine Dateien"), o.section == "files"));

        if (s.mail.visible(c.who.name))
            n.put(navItem("/mail", "✉", c.t("Postfach"), o.section == "mail"));
        if (!c.who.anonymous && s.projectsOrigin.length)
            n.put(navItem("/calendar", "📅", c.t("Projektkalender"), o.section == "calendar"));

        Space[] spaces;
        try
            spaces = s.wiki.listSpaces(c.who);
        catch (WikiException)
        {
        }
        n.put(`<div class="wk-nav-heading">` ~ c.t("Spaces") ~ `</div>`);
        if (spaces.empty)
            n.put(`<div class="wk-nav-empty">` ~ c.t("Keine Spaces sichtbar") ~ `</div>`);
        foreach (sp; spaces)
        {
            bool active = sp.key == o.spaceKey;
            n.put(navItem("/spaces/" ~ e(sp.key), sp.publicRead ? "📘" : "🔒", sp.name, active && o.activePage.empty && o.section.empty));
            if (!active)
                continue;
            auto role = s.wiki.roleOf(sp, c.who);
            n.put(`<div class="wk-nav-sub">`);
            try
            {
                auto pgs = s.wiki.pagesOfSpace(sp.key, c.who);
                if (!pgs.empty)
                {
                    n.put(`<div class="wk-tree">`);
                    renderTree(n, pgs, "", o.activePage);
                    n.put(`</div>`);
                }
            }
            catch (WikiException)
            {
            }
            n.put(navItem("/spaces/" ~ e(sp.key) ~ "/files", "📁", c.t("Dateiablage"), o.section == "space.files"));
            if (role >= Role.editor)
                n.put(navItem("/spaces/" ~ e(sp.key) ~ "/templates", "🧩", c.t("Vorlagen"), o.section == "space.templates"));
            if (role >= Role.admin)
                n.put(navItem("/spaces/" ~ e(sp.key) ~ "/members", "👥", c.t("Mitglieder"), o.section == "space.members"));
            n.put(`</div>`);
        }

        bool users = c.who.can(Permission.userManage), roles = c.who.can(Permission.roleManage),
             audit = c.who.can(Permission.auditRead);
        if (users || roles || audit)
        {
            n.put(`<div class="wk-nav-heading">` ~ c.t("Verwaltung") ~ `</div>`);
            if (users)
                n.put(navItem("/admin/users", "👤", c.t("Benutzer"), o.section == "admin.users"));
            if (roles)
                n.put(navItem("/admin/roles", "🛡️", c.t("Rollen & Rechte"), o.section == "admin.roles"));
            if (audit)
                n.put(navItem("/admin/audit", "📜", c.t("Audit-Log"), o.section == "admin.audit"));
        }
        n.put(`</nav>`);
        return n.data;
    }

    protected void renderTree(ref Appender!string o, Page[] all, string parentId, string activeId) @safe
    {
        auto kids = all.filter!(p => p.parentId == parentId).array;
        if (kids.empty)
            return;
        o.put(`<ul>`);
        foreach (k; kids)
        {
            o.put(`<li><a href="/pages/` ~ e(k.id) ~ `"` ~ (k.id == activeId ? ` class="active" aria-current="page"` : "") ~ `>`
                ~ e(k.current.title) ~ `</a>`);
            renderTree(o, all, k.id, activeId);
            o.put(`</li>`);
        }
        o.put(`</ul>`);
    }

    // ---- Rechte Seitenleiste: Kontext -----------------------------------
    protected static string panel(string title, string body_) @safe
    {
        return `<section class="wk-panel"><h3 class="wk-panel-title">` ~ e(title) ~ `</h3>` ~ body_ ~ `</section>`;
    }

    protected string recentPanel(Ctx c) @safe
    {
        Page[] recent;
        try
            recent = s.wiki.recentPages(c.who, 8);
        catch (WikiException)
        {
        }
        auto o = appender!string;
        if (recent.empty)
            o.put(`<div class="text-secondary small">` ~ c.t("Noch keine Änderungen.") ~ `</div>`);
        else
        {
            o.put(`<ul class="wk-list">`);
            foreach (p; recent)
                o.put(`<li><a href="/pages/` ~ e(p.id) ~ `">` ~ e(p.current.title) ~ `</a><div class="text-secondary small">`
                    ~ e(p.spaceKey) ~ ` · ` ~ e(p.current.author) ~ ` · ` ~ ts(p.current.createdAt) ~ `</div></li>`);
            o.put(`</ul>`);
        }
        return panel(c.t("Zuletzt geändert"), o.data);
    }
}
