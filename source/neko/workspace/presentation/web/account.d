/// Anmeldung, Registrierung, Konto, Sprachwahl, statische Assets und Health-Check.
module neko.workspace.presentation.web.account;

import std.array : appender;
import std.datetime : Clock, dur;

import vibe.http.common : Cookie;
import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.http.status : HTTPStatus;

import neko.workspace.application;
import neko.workspace.domain;
import neko.workspace.infrastructure.security : LoginThrottle;
import neko.workspace.presentation.web.base;
import neko.workspace.presentation.web.helpers;
import neko.workspace.presentation.web.i18n;

@safe:

private immutable string cssAsset = import("assets/workspace.css");
private immutable string jsAsset = import("assets/workspace.js");
private immutable string logoAsset = import("assets/logo.svg");
private immutable string wordmarkAsset = import("assets/logo-wordmark.svg");

class AccountController : WebBase
{
    private LoginThrottle throttle;

    this(URLRouter r, WebServices s)
    {
        super(s);
        throttle = new LoginThrottle;
        r.get("/healthz", (HTTPServerRequest req, HTTPServerResponse res) @safe { res.writeBody("ok", "text/plain"); });
        r.get("/assets/workspace.css", (HTTPServerRequest req, HTTPServerResponse res) @safe { asset(res, cssAsset, "text/css; charset=utf-8"); });
        r.get("/assets/workspace.js", (HTTPServerRequest req, HTTPServerResponse res) @safe { asset(res, jsAsset, "text/javascript; charset=utf-8"); });
        r.get("/assets/logo.svg", (HTTPServerRequest req, HTTPServerResponse res) @safe { asset(res, logoAsset, "image/svg+xml"); });
        r.get("/assets/logo-wordmark.svg", (HTTPServerRequest req, HTTPServerResponse res) @safe { asset(res, wordmarkAsset, "image/svg+xml"); });
        r.get("/favicon.ico", (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/assets/logo.svg", 301); });
        r.get("/lang/:code", wrap(&setLanguage));
        r.get("/login", wrap(&loginForm));
        r.post("/login", wrap(&doLogin));
        r.get("/register", wrap(&registerForm));
        r.post("/register", wrap(&doRegister));
        r.post("/logout", wrap(&doLogout));
        r.get("/account", wrap(&accountPage));
        r.post("/account/password", wrap(&changePassword));
    }

    private static void asset(HTTPServerResponse res, string content, string type)
    {
        res.headers["Cache-Control"] = "public, max-age=3600";
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.writeBody(content, type);
    }

    void setLanguage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto lang = parseLang(req.params["code"], s.defaultLang);
        auto ck = new Cookie;
        ck.value = code(lang);
        ck.path = "/";
        ck.maxAge = 365 * 24 * 3600;
        ck.httpOnly = true;
        ck.sameSite = Cookie.SameSite.lax;
        res.cookies["neko_lang"] = ck;
        res.redirect(safeBack(req.query.get("back", "/")), HTTPStatus.seeOther);
    }

    // ---- Anmeldung ----------------------------------------------------
    void loginForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        page(res, c, c.t("Anmelden"), authCard(c, false, safeBack(req.query.get("back", "/"))), PageOpts("", false, "", "", "", "", true));
    }

    void doLogin(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto user = req.form.get("username", "");
        auto key = user ~ "|" ~ req.clientAddress.toAddressString();
        if (throttle.blocked(key))
            throw new DomainException("Zu viele Fehlversuche – bitte in 15 Minuten erneut versuchen");
        Principal who;
        try
            who = s.auth.login(user, req.form.get("password", ""));
        catch (DomainException ex)
        {
            throttle.failure(key);
            throw ex;
        }
        throttle.success(key);
        startLoggedInSession(req, res, who.name);
        res.redirect(safeBack(req.form.get("back", "/")), HTTPStatus.seeOther);
    }

    void registerForm(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        page(res, c, c.t("Registrieren"), authCard(c, true, "/"), PageOpts("", false, "", "", "", "", true));
    }

    void doRegister(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto who = s.auth.register(req.form.get("username", ""), req.form.get("display", ""), req.form.get("password", ""));
        startLoggedInSession(req, res, who.name);
        res.redirect("/", HTTPStatus.seeOther);
    }

    void doLogout(HTTPServerRequest req, HTTPServerResponse res)
    {
        s.auth.logout(ctx(req, res).who);
        if (req.session)
            res.terminateSession();
        res.redirect("/", HTTPStatus.seeOther);
    }

    private string authCard(Ctx c, bool isRegister, string back)
    {
        auto title = isRegister ? c.t("Registrieren") : c.t("Anmelden");
        return `<div class="row justify-content-center"><div class="col-md-6 col-lg-5"><div class="text-center mb-4"><img src="/assets/logo.svg" width="72" height="72" alt=""><div class="h2 mt-2 mb-0 wk-brand-text"><b>Neko</b>-Workspace</div></div>`
            ~ `<div class="card card-md"><div class="card-body"><h2 class="h2 text-center mb-4">`
            ~ title ~ `</h2><form method="post" action="` ~ (isRegister ? "/register" : "/login") ~ `">` ~ csrfInput(c)
            ~ `<input type="hidden" name="back" value="` ~ e(back) ~ `">`
            ~ `<div class="mb-3"><label class="form-label" for="u">` ~ c.t("Benutzername") ~ `</label><input class="form-control" id="u" name="username" required autocomplete="username" autofocus></div>`
            ~ (isRegister ? `<div class="mb-3"><label class="form-label" for="d">` ~ c.t("Anzeigename (optional)") ~ `</label><input class="form-control" id="d" name="display" autocomplete="name"></div>` : "")
            ~ `<div class="mb-3"><label class="form-label" for="p">` ~ c.t("Passwort") ~ `</label><input class="form-control" id="p" type="password" name="password" required autocomplete="`
            ~ (isRegister ? "new-password" : "current-password") ~ `"` ~ (isRegister ? ` minlength="8"` : ``) ~ `></div>`
            ~ `<button class="btn btn-primary w-100">` ~ title ~ `</button></form></div></div>`
            ~ `<div class="text-center text-secondary mt-3">` ~ (isRegister ? `<a href="/login">` ~ c.t("Schon registriert? Anmelden") ~ `</a>`
                                                                        : `<a href="/register">` ~ c.t("Neu hier? Registrieren") ~ `</a>`)
            ~ `</div></div></div>`;
    }

    // ---- Konto ----------------------------------------------------------
    void accountPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        if (c.who.anonymous)
            throw new UnauthorizedException();
        auto o = appender!string;
        o.put(`<h2>` ~ c.t("Mein Konto") ~ `</h2><div class="row row-cards"><div class="col-lg-6"><div class="card"><div class="card-header"><h3 class="card-title">`
            ~ c.t("Profil") ~ `</h3></div><div class="card-body"><dl class="wk-meta"><dt>` ~ c.t("Benutzername") ~ `</dt><dd>` ~ e(c.who.name) ~ `</dd><dt>`
            ~ c.t("Anzeigename") ~ `</dt><dd>` ~ e(s.auth.displayName(c.who.name)) ~ `</dd><dt>` ~ c.t("Globale Rechte") ~ `</dt><dd>`);
        if (c.who.admin)
            o.put(`<span class="badge bg-red-lt">` ~ c.t("Vollzugriff (globaler Administrator)") ~ `</span>`);
        else if (c.who.permissions.length == 0)
            o.put(`<span class="text-secondary">` ~ c.t("keine") ~ `</span>`);
        foreach (p; c.who.permissions)
            if (p != Permission.systemAdmin)
                o.put(`<span class="badge bg-blue-lt me-1">` ~ e(c.t(label(p))) ~ `</span>`);
        o.put(`</dd></dl></div></div></div><div class="col-lg-6"><div class="card"><div class="card-header"><h3 class="card-title">` ~ c.t("Passwort ändern")
            ~ `</h3></div><form class="card-body" method="post" action="/account/password">` ~ csrfInput(c)
            ~ `<div class="mb-3"><label class="form-label" for="op">` ~ c.t("Bisheriges Passwort") ~ `</label><input class="form-control" id="op" type="password" name="old" required autocomplete="current-password"></div>`
            ~ `<div class="mb-3"><label class="form-label" for="np">` ~ c.t("Neues Passwort") ~ `</label><input class="form-control" id="np" type="password" name="new" required minlength="8" autocomplete="new-password"></div>`
            ~ `<button class="btn btn-primary">` ~ c.t("Passwort ändern") ~ `</button>`
            ~ (req.query.get("ok", "").length ? ` <span class="text-success ms-2">✓ ` ~ c.t("Gespeichert") ~ `</span>` : ``)
            ~ `</form></div></div></div>`);
        page(res, c, c.t("Mein Konto"), o.data);
    }

    void changePassword(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        s.auth.changePassword(c.who, req.form.get("old", ""), req.form.get("new", ""));
        res.redirect("/account?ok=1", HTTPStatus.seeOther);
    }
}
