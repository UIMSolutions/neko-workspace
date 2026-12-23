/// Vollständigkeit der Übersetzungen: jeder t("…")/tf("…")-Text der Weboberfläche und jede
/// fachliche Fehlermeldung braucht einen englischen Eintrag in i18n_en.d.
module neko.workspace.tests.i18n_test;

version (unittest):

import std.algorithm : canFind;
import std.regex : matchAll, regex;

import neko.workspace.domain.entities.accessrole : builtinRoles;
import neko.workspace.domain.enumerations.permission : allPermissions, label;
import neko.workspace.application.services.templates : pageTemplates;
import neko.workspace.presentation.web.i18n;

private enum sources = [
    import("neko/workspace/presentation/web/account.d"),
    import("neko/workspace/presentation/web/admin.d"),
    import("neko/workspace/presentation/web/base.d"),
    import("neko/workspace/presentation/web/files.d"),
    import("neko/workspace/presentation/web/help.d"),
    import("neko/workspace/presentation/web/wiki.d"),
    import("neko/workspace/application/services/admin.d"),
    import("neko/workspace/application/services/auth.d"),
    import("neko/workspace/application/services/files.d"),
    import("neko/workspace/application/services/wiki.d"),
];

unittest
{
    string[] missing;
    void check(string s)
    {
        if (!hasTranslation(s) && !missing.canFind(s))
            missing ~= s;
    }
    auto lit = `"((?:[^"\\]|\\.)*)"`;
    auto uiCall = regex(`\bt[f]?\(` ~ lit);
    auto thrown = regex(`(?:DomainException|NotFoundException|ForbiddenException)\(\s*(?:[a-zA-Z]+\s*\?\s*)?` ~ lit);
    auto required = regex(`requireThat\([^;]*?,\s*` ~ lit);
    foreach (src; sources)
    {
        foreach (m; matchAll(src, uiCall))
            check(m[1]);
        foreach (m; matchAll(src, thrown))
            check(m[1]);
        foreach (m; matchAll(src, required))
            check(m[1]);
    }
    foreach (m; matchAll(import("layout.dt"), regex(`vm\.t\(` ~ lit)))
        check(m[1]);
    foreach (p; allPermissions())
        check(label(p));
    foreach (r; builtinRoles())
    {
        check(r.name);
        check(r.description);
    }
    foreach (t; pageTemplates())
    {
        check(t.name);
        check(t.description);
    }
    assert(missing.length == 0, "Fehlende englische Übersetzungen: " ~ (() { string r; foreach (x; missing) r ~= "\n  " ~ x; return r; })());
}
