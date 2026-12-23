module neko.workspace.tests.macros_test;

version (unittest):

import neko.workspace.application.services.macros;

import std.algorithm : canFind;
import neko.workspace.application.services.templates : pageTemplates;


private MacroData sample()
{
    MacroData d;
    d.title = "Start";
    d.children = [MacroItem("2", "1", "Kind A", "/pages/2", "ed", "2026-12-01 10:00"),
                  MacroItem("3", "1", "Böse](javascript:x)", "/pages/3", "ed", "2026-12-02 10:00")];
    d.pages = [MacroItem("1", "", "Start", "/pages/1", "ed", "2026-11-01 10:00")] ~ d.children;
    return d;
}

unittest // eingebaute Makros, Variablen, Bedingungen, Schleifen
{
    auto d = sample();
    assert(expandMacros("Titel: {@title}", d) == "Titel: Start");
    assert(expandMacros("{@children}", d).canFind("[Kind A](/pages/2)"));
    assert(expandMacros(`{@set name="team" value="Alpha"}{@team}`, d) == "Alpha");
    assert(expandMacros(`{@if has="attachments"}ja{@else}nein{@end}`, d) == "nein");
    assert(expandMacros(`{@for in="children" limit="1"}<{@item.title}>{@end}`, d) == "<Kind A>");
    assert(expandMacros("{@tree}", d).canFind("    - [Kind A](/pages/2)"));
}

unittest // eigene Makros, auch aus der Bibliotheksseite
{
    auto d = sample();
    assert(expandMacros(`{@define name="hallo" params="wer"}Hallo {@wer}!{@end}{@hallo wer="Welt"}`, d) == "Hallo Welt!");
    d.library = `Doku {@define name="stempel" params=""}Stand {@title}{@end}`;
    assert(expandMacros("{@stempel}", d) == "Stand Start");
}

unittest // Code bleibt unangetastet, Daten werden escaped
{
    auto d = sample();
    assert(expandMacros("`{@title}`", d) == "`{@title}`");
    assert(expandMacros("```\n{@title}\n```", d) == "```\n{@title}\n```");
    assert(!expandMacros("{@children}", d).canFind("Böse]("));
}

unittest // Grenzen und Fehler
{
    auto d = sample();
    assert(expandMacros(`{@define name="r"}{@r}{@end}{@r}`, d).canFind("Makrofehler")); // Rekursion
    assert(expandMacros(`{@if var="x"}offen`, d).canFind("Makrofehler"));
    assert(expandMacros("{@gibtsnicht}", d).canFind("Unbekanntes Makro"));
    assert(expandMacros("{@end}", d).canFind("Makrofehler"));
}

private MacroData rich()
{
    auto d = sample();
    d.date = "2026-12-23";
    d.user = "anna";
    d.pages ~= [MacroItem("4", "", "ADR-002 Cache", "/pages/4", "ben", "2026-12-20 09:00"),
                MacroItem("5", "", "adr-001 DB", "/pages/5", "anna", "2026-11-15 09:00")];
    d.attachments = [MacroItem("7", "", "foto.png", "/attachments/7", "ed", "x", "image/png"),
                     MacroItem("8", "", "doc.pdf", "/attachments/8", "ed", "x", "application/pdf")];
    d.files = [MacroItem("1", "Verträge", "Vertrag.pdf", "/files/1", "anna", "x", "application/pdf"),
               MacroItem("2", "", "Plan.drawio", "/files/2", "ben", "x", "")];
    return d;
}

unittest // Tabellen, Zählen, Filtern, Sortieren, Wertelisten
{
    auto d = rich();
    auto t = expandMacros(`{@table in="children" columns="title,author" sort="-title"}`, d);
    assert(t.canFind("| Titel | Autor |") && t.canFind("|---|---|"));
    assert(expandMacros(`{@count in="pages"}`, d) == "5");
    assert(expandMacros(`{@count in="pages" filter="ADR"}`, d) == "2");
    assert(expandMacros(`{@for in="pages" filter="adr" sort="title"}{@item.index}:{@item.title};{@end}`, d) == "1:adr-001 DB;2:ADR-002 Cache;");
    assert(expandMacros(`{@for in="values" values="a, b,c"}[{@item.value}{@if var="item.last"}!{@end}]{@end}`, d) == "[a][b][c!]");
    assert(expandMacros(`{@count in="files" folder="Verträge"}`, d) == "1");
    assert(expandMacros(`{@table in="pages" columns="nope"}`, d).canFind("Makrofehler"));
    assert(expandMacros(`{@list in="pages" sort="quatsch"}`, d).canFind("Makrofehler"));
}

unittest // Datum, Benutzer, Status, Text
{
    auto d = rich();
    assert(expandMacros(`{@date}`, d) == "2026-12-23");
    assert(expandMacros(`{@date add="10" format="de"}`, d) == "02.01.2027");
    assert(expandMacros(`{@date format="long"}`, d) == "23. Dezember 2026");
    assert(expandMacros(`{@date add="x"}`, d).canFind("Makrofehler"));
    assert(expandMacros(`{@user}`, d) == "anna");
    d.user = "";
    assert(expandMacros(`{@if user="yes"}in{@else}out{@end}`, d) == "out");
    assert(expandMacros(`{@status color="green" text="OK]] <x"}`, d) == "[[green:OK <x]]");
    assert(expandMacros(`{@status color="pink"}`, d).canFind("Makrofehler"));
    assert(expandMacros(`{@upper text="abc"}`, d) == "ABC");
}

unittest // Bedingungen: count, not, contains
{
    auto d = rich();
    assert(expandMacros(`{@if count="pages" min="3"}ja{@else}nein{@end}`, d) == "ja");
    assert(expandMacros(`{@if count="pages" max="2"}ja{@else}nein{@end}`, d) == "nein");
    assert(expandMacros(`{@set name="p" value="Betrieb"}{@if var="p" not="Test"}x{@end}{@if var="p" contains="TRIEB"}y{@end}`, d) == "xy");
}

unittest // Blöcke: Panel, Mermaid, Einbettungen, Galerie, Dateien
{
    auto d = rich();
    auto p = expandMacros(`{@panel type="warning" title="Achtung"}Text {@title}{@end}`, d);
    assert(p.canFind(":::warning\n**Achtung**\n\nText Start\n:::"));
    assert(expandMacros(`{@panel type="expand" title="Mehr"}x{@end}`, d).canFind(":::expand Mehr\nx\n:::"));
    assert(expandMacros(`{@panel type="evil"}x{@end}`, d).canFind("Makrofehler"));
    auto m = expandMacros("{@mermaid}\ngraph TD\n  A-->{@title}\n{@end}", d);
    assert(m.canFind("```mermaid\ngraph TD\n  A-->Start\n```"));
    assert(expandMacros(`{@pdf src="/files/3" height="500"}`, d) == "\n::pdf /files/3 500\n");
    assert(expandMacros(`{@drawio src="/attachments/9"}`, d) == "\n::drawio /attachments/9\n");
    assert(expandMacros(`{@pdf src="https://evil.example/a.pdf"}`, d).canFind("Makrofehler"));
    assert(expandMacros(`{@pdf src="/files/3" height="1;x"}`, d).canFind("Makrofehler"));
    auto g = expandMacros(`{@gallery}`, d);
    assert(g.canFind("![foto.png](/attachments/7)") && !g.canFind("doc.pdf"));
    assert(expandMacros(`{@files}`, d).canFind("[Vertrag.pdf](/files/1) (Verträge)"));
    assert(isEmbedTarget("/files/12") && !isEmbedTarget("/files/12/x") && !isEmbedTarget("//evil/files/1"));
}

unittest // Einbinden anderer Seiten, mit Schutz vor Endlosschleifen
{
    auto d = rich();
    d.include = (string r) @safe => r == "Glossar" ? "Begriffe von {@title}" : r == "Loop" ? `{@include page="Loop"}` : cast(string) null;
    assert(expandMacros(`{@include page="Glossar"}`, d) == "Begriffe von Start");
    assert(expandMacros(`{@include page="Fehlt"}`, d).canFind("Seite nicht gefunden"));
    assert(expandMacros(`{@include page="Loop"}`, d).canFind("Makrofehler"));
    d.include = null;
    assert(expandMacros(`{@include page="Glossar"}`, d).canFind("nicht verfügbar"));
}

unittest // alle eingebauten Vorlagen expandieren fehlerfrei
{
    auto d = rich();
    d.include = (string r) @safe => cast(string) null;
    foreach (t; pageTemplates())
    {
        auto r = expandMacros(t.body, d);
        assert(!r.canFind("Makrofehler"), t.id ~ ": " ~ r);
    }
    assert(pageTemplates().length >= 17);
}

unittest // eingebaute Vorlagen-IDs: eindeutig und ohne das Präfix eigener Space-Vorlagen ("space-")
{
    import std.algorithm : startsWith;
    string[] seen;
    foreach (t; pageTemplates())
    {
        assert(!t.id.startsWith("space-"), t.id);
        assert(!seen.canFind(t.id), t.id);
        seen ~= t.id;
    }
}
