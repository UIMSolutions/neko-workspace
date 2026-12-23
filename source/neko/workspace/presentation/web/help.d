/// Hilfeseite "Makros & Diagramme": jedes Beispiel zeigt den Quelltext und das live gerenderte Ergebnis
/// (mit Beispieldaten). Texte liegen zweisprachig vor.
module neko.workspace.presentation.web.help;

import std.array : appender;
import std.string : replace;

import vibe.http.router : URLRouter;
import vibe.http.server;

import neko.workspace.application;
import neko.workspace.presentation.web.base;
import neko.workspace.presentation.web.helpers;
import neko.workspace.presentation.web.i18n;
import neko.workspace.presentation.web.markdown;

@safe:

private struct Example
{
    string titleDe, titleEn;
    string descDe, descEn;
    string source;
    bool live = true; // false: nur Quelltext (braucht echte Dateien)
}

private struct Section
{
    string id, titleDe, titleEn;
    Example[] examples;
}

private Section[] sections()
{
    return [
        Section("basics", "Grundlagen", "Basics", [
            Example("Seitenangaben", "Page facts", "Titel, Space, Autor, Version, Datum und der aktuelle Leser.",
                    "Title, space, author, version, date and the current reader.",
                    "**{@title}** im Space {@space} – Version {@version} von {@author}, geändert {@updated}.\nHeute: {@date} · Leser: {@user}"),
            Example("Datum rechnen und formatieren", "Date arithmetic and formats", "`add` addiert Tage, `format` ist iso, de, us oder long.",
                    "`add` adds days, `format` is iso, de, us or long.",
                    "- Heute: {@date format=\"de\"}\n- In einer Woche: {@date add=\"7\" format=\"long\"}\n- Vor 30 Tagen: {@date add=\"-30\"}"),
            Example("Variablen", "Variables", "`{@set}` legt Werte fest, `$name` übernimmt eine Variable.",
                    "`{@set}` defines values, `$name` copies a variable.",
                    "{@set name=\"team\" value=\"Plattform\"}{@set name=\"chef\" value=\"$team\"}\nTeam: **{@team}** · Kopie: {@chef} · laut: {@upper text=\"$team\"}"),
            Example("Status-Marken", "Status lozenges", "Farben: green, yellow, red, blue, gray.", "Colors: green, yellow, red, blue, gray.",
                    "{@status color=\"green\" text=\"FERTIG\"} {@status color=\"yellow\" text=\"IN ARBEIT\"} {@status color=\"red\" text=\"BLOCKIERT\"}"),
        ]),
        Section("lists", "Listen und Tabellen", "Lists and tables", [
            Example("Unterseiten und Seitenbaum", "Child pages and page tree", "", "",
                    "Unterseiten:\n{@children}\nGanzer Space:\n{@tree}"),
            Example("Tabelle mit Sortierung", "Sorted table", "Spalten: title, link, author, updated, folder. `sort`: title, -title, updated, -updated, author.",
                    "Columns: title, link, author, updated, folder. `sort`: title, -title, updated, -updated, author.",
                    "{@table in=\"pages\" columns=\"title,author,updated\" sort=\"-updated\" limit=\"4\"}"),
            Example("Filtern und zählen", "Filter and count", "`filter` sucht im Titel (ohne Groß-/Kleinschreibung).", "`filter` searches the title (case-insensitive).",
                    "Der Space hat {@count in=\"pages\"} Seiten, davon {@count in=\"pages\" filter=\"adr\"} ADRs:\n{@list in=\"pages\" filter=\"adr\" sort=\"title\"}"),
            Example("Zuletzt geändert", "Recently changed", "", "", "{@recent limit=\"3\"}"),
            Example("Dateiablage des Spaces", "Space file storage", "`folder` schränkt auf einen Ordner ein.", "`folder` limits to one folder.",
                    "{@files}\nNur Ordner *Verträge*: {@count in=\"files\" folder=\"Verträge\"} Datei(en)"),
            Example("Bildergalerie", "Image gallery", "Alle Bild-Anhänge der Seite.", "All image attachments of the page.", "{@gallery}", false),
        ]),
        Section("logic", "Bedingungen und Schleifen", "Conditions and loops", [
            Example("Schleife mit Index", "Loop with index", "Variablen: item.index, item.title, item.link, item.author, item.updated, item.first, item.last.",
                    "Variables: item.index, item.title, item.link, item.author, item.updated, item.first, item.last.",
                    "{@for in=\"children\" sort=\"title\"}{@item.index}. {@item.link} – {@item.author}\n{@end}"),
            Example("Schleife über eigene Werte", "Loop over own values", "", "",
                    "| Phase | Status |\n|---|---|\n{@for in=\"values\" values=\"Konzept,Umsetzung,Test,Betrieb\"}| {@item.value} | {@if var=\"item.first\"}{@status color=\"green\" text=\"OK\"}{@else}{@status color=\"gray\" text=\"OFFEN\"}{@end} |\n{@end}"),
            Example("Bedingungen", "Conditions", "has, count + min/max/equals, var + equals/not/contains, user=\"yes\".",
                    "has, count + min/max/equals, var + equals/not/contains, user=\"yes\".",
                    "{@if has=\"children\"}Es gibt Unterseiten.{@else}Keine Unterseiten.{@end}\n{@if count=\"pages\" min=\"5\"}Großer Space (mind. 5 Seiten).{@end}\n{@if user=\"yes\"}Hallo {@user}!{@else}Bitte anmelden.{@end}\n{@set name=\"phase\" value=\"Betrieb\"}{@if var=\"phase\" contains=\"trieb\"}Phase enthält „trieb“.{@end}"),
        ]),
        Section("reuse", "Wiederverwenden", "Reuse", [
            Example("Eigene Makros", "Custom macros", "Space-weit verfügbar, wenn sie auf einer Seite namens **Makros** stehen.",
                    "Available space-wide when defined on a page titled **Makros** (or **Macros**).",
                    "{@define name=\"hinweis\" params=\"text,farbe\"}{@status color=\"$farbe\" text=\"HINWEIS\"} {@text}{@end}\n{@hinweis text=\"Wartung am Freitag\" farbe=\"yellow\"}\n\n{@hinweis text=\"Alles läuft\" farbe=\"green\"}"),
            Example("Seite einbinden", "Include a page", "Bindet den Inhalt einer anderen Seite desselben Spaces ein (ID oder Titel), mit den Rechten des Lesers.",
                    "Includes another page of the same space (ID or title), with the reader's permissions.",
                    "{@include page=\"Glossar\"}"),
            Example("Panels als Makro", "Panels as macros", "type: info, warning, success, danger, note, card, expand.",
                    "type: info, warning, success, danger, note, card, expand.",
                    "{@panel type=\"warning\" title=\"Achtung\"}Vor dem Update **Backup** erstellen.{@end}\n{@panel type=\"expand\" title=\"Details anzeigen\"}Versteckter Inhalt mit {@count in=\"pages\"} Seiten.{@end}"),
        ]),
        Section("diagrams", "Diagramme und Dokumente", "Diagrams and documents", [
            Example("Mermaid-Flussdiagramm", "Mermaid flowchart", "Ein Codeblock mit der Sprache `mermaid` wird als Diagramm gezeichnet.",
                    "A code block with the language `mermaid` is drawn as a diagram.",
                    "```mermaid\nflowchart LR\n  A[Antrag] --> B{Geprüft?}\n  B -- ja --> C[Freigabe]\n  B -- nein --> D[Rückfrage]\n  D --> A\n```"),
            Example("Mermaid-Sequenzdiagramm", "Mermaid sequence diagram", "", "",
                    "```mermaid\nsequenceDiagram\n  actor U as Benutzer\n  participant N as Neko-Workspace\n  U->>N: Seite öffnen\n  N->>DB: Seite laden\n  DB-->>N: Inhalt\n  N-->>U: HTML\n```"),
            Example("Mermaid als Makro mit Daten", "Mermaid as a macro with data", "Im Makro-Block lassen sich Daten einsetzen, z. B. die Unterseiten.",
                    "Inside the macro block data can be used, e.g. the child pages.",
                    "{@mermaid}\nmindmap\n  root(({@title}))\n{@for in=\"children\"}    {@item.index}[\"{@item.value}\"]\n{@end}{@end}"),
            Example("Mermaid-Gantt", "Mermaid Gantt", "", "",
                    "```mermaid\ngantt\n  dateFormat YYYY-MM-DD\n  title Release 2.0\n  section Umsetzung\n  Konzept   :done, k, 2026-01-05, 10d\n  Entwicklung :active, e, after k, 20d\n  section Test\n  Abnahme   :t, after e, 5d\n```"),
            Example("PDF anzeigen", "Show a PDF", "PDF aus der Dateiablage oder als Anhang; optional Höhe in Pixeln. Viewer mit Blättern, Zoom und Download (PDF.js).",
                    "PDF from file storage or an attachment; optional height in pixels. Viewer with paging, zoom and download (PDF.js).",
                    "::pdf /files/12 600\n\n{@pdf src=\"/attachments/7\" height=\"400\"}", false),
            Example("draw.io-Diagramm anzeigen", "Show a draw.io diagram", "Neue Diagramme in der Dateiablage über „Neues Diagramm“ anlegen und dort bearbeiten.",
                    "Create new diagrams in file storage with “New diagram” and edit them there.",
                    "::drawio /files/15\n\n{@drawio src=\"/attachments/9\"}", false),
        ]),
    ];
}

/// Beispieldaten, damit jedes Beispiel ein sichtbares Ergebnis hat.
private MacroData sampleData(Ctx c)
{
    MacroData d;
    d.title = "Projekt Atlas";
    d.space = "DEV";
    d.author = "anna";
    d.updated = "2026-12-20 09:15";
    d.versionNo = "7";
    d.date = "2026-12-23";
    d.user = c.who.name;
    d.children = [MacroItem("11", "10", "Anforderungen", "#", "anna", "2026-12-18 10:00"),
                  MacroItem("12", "10", "ADR-001 Datenbank", "#", "ben", "2026-12-21 14:30"),
                  MacroItem("13", "10", "Betriebshandbuch", "#", "carla", "2026-12-10 08:00")];
    d.pages = [MacroItem("10", "", "Projekt Atlas", "#", "anna", "2026-12-20 09:15")] ~ d.children
            ~ [MacroItem("14", "12", "ADR-002 Caching", "#", "ben", "2026-12-22 16:45"),
               MacroItem("15", "", "Glossar", "#", "carla", "2026-11-30 12:00")];
    d.files = [MacroItem("1", "Verträge", "Rahmenvertrag.pdf", "#", "anna", "2026-12-01 09:00", "application/pdf"),
               MacroItem("2", "", "Architektur.drawio", "#", "ben", "2026-12-12 11:00", "application/vnd.jgraph.mxfile")];
    d.include = (string pageRef) @safe => pageRef == "Glossar"
        ? ":::note\n**Glossar** (eingebunden): *ADR* = Architecture Decision Record · *SLA* = Service Level Agreement\n:::" : cast(string) null;
    return d;
}

class HelpController : WebBase
{
    this(URLRouter r, WebServices s)
    {
        super(s);
        r.get("/help/macros", wrap(&macrosPage));
    }

    void macrosPage(HTTPServerRequest req, HTTPServerResponse res)
    {
        auto c = ctx(req, res);
        bool en = c.lang == Lang.en;
        auto data = sampleData(c);
        auto o = appender!string;
        auto toc = appender!string;
        o.put(`<h2>` ~ c.t("Makros & Diagramme – Beispiele") ~ `</h2><p class="text-secondary">`
            ~ (en ? "Macros are written as <code>{@name key=\"value\"}</code> and evaluated when the page is shown, with the reader's permissions. "
                    ~ "Inside code blocks nothing happens. The results below use sample data (project “Projekt Atlas”)."
                  : "Makros werden als <code>{@name schlüssel=\"wert\"}</code> geschrieben und beim Anzeigen mit den Rechten des Lesers ausgewertet. "
                    ~ "In Codeblöcken passiert nichts. Die Ergebnisse unten verwenden Beispieldaten (Projekt „Projekt Atlas“).")
            ~ `</p>`);
        toc.put(`<nav class="wk-toc"><ul>`);
        foreach (sec; sections())
        {
            auto title = en ? sec.titleEn : sec.titleDe;
            toc.put(`<li><a href="#help-` ~ sec.id ~ `">` ~ e(title) ~ `</a></li>`);
            o.put(`<h3 class="mt-4" id="help-` ~ sec.id ~ `">` ~ e(title) ~ `</h3>`);
            foreach (ex; sec.examples)
            {
                auto desc = en ? ex.descEn : ex.descDe;
                o.put(`<div class="card mb-3"><div class="card-header"><h4 class="card-title">` ~ e(en ? ex.titleEn : ex.titleDe) ~ `</h4></div>`
                    ~ (desc.length ? `<div class="card-body pb-0 text-secondary">` ~ renderBody(desc) ~ `</div>` : ``)
                    ~ `<div class="card-body"><div class="row g-3"><div class="col-lg-6"><div class="d-flex justify-content-between align-items-center mb-1">`
                    ~ `<span class="text-secondary small">` ~ c.t("Quelltext") ~ `</span><button type="button" class="btn btn-sm btn-ghost-secondary wk-copy">`
                    ~ c.t("Kopieren") ~ `</button></div><pre class="mb-0 wk-src">` ~ e(ex.source) ~ `</pre></div>`
                    ~ `<div class="col-lg-6"><div class="text-secondary small mb-1">` ~ c.t("Ergebnis") ~ `</div><div class="markdown border rounded p-2">`
                    ~ (ex.live ? renderBody(expandMacros(ex.source, data))
                               : `<em class="text-secondary">` ~ c.t("Braucht eine echte Datei – Quelltext kopieren und die ID anpassen.") ~ `</em>`)
                    ~ `</div></div></div></div></div>`);
            }
        }
        toc.put(`</ul></nav>`);
        auto right = panel(c.t("Inhalt"), toc.data)
            ~ panel(c.t("Grenzen"), `<div class="small text-secondary">` ~ (en
                ? "Nesting depth 8, 5,000 steps, 200 kB output, include depth 3. Errors are shown above the unchanged source."
                : "Verschachtelung 8, 5.000 Schritte, 200 kB Ausgabe, Einbinden 3 Ebenen tief. Fehler erscheinen über dem unveränderten Quelltext.")
                ~ `</div>`);
        page(res, c, c.t("Makros & Diagramme – Beispiele"), o.data, PageOpts("", false, "", "", "help", right));
    }
}
