/// Markdown-Rendering: Panels, Spalten, Aufklappbares, Status-Marken, Inhaltsverzeichnis, URL-Filter.
/// Rohes HTML im Markdown bleibt gesperrt.
module neko.workspace.presentation.web.markdown;

import std.algorithm : canFind, startsWith;
import std.array : appender, empty, join;
import std.conv : to;
import std.regex : matchAll, matchFirst, regex, replaceAll;
import std.string : splitLines, strip;
import std.uni : isAlphaNum, toLower;

import vibe.textfilter.html : htmlEscape;
import vibe.textfilter.markdown : filterMarkdown, MarkdownFlags;

import neko.workspace.application.services.macros : isEmbedTarget;

@safe:

struct Rendered
{
    string html; // Markdown als HTML, Überschriften mit id
    string toc;  // Inhaltsverzeichnis (leer bei < 2 Überschriften)
}

string slugify(string s) @trusted
{
    auto o = appender!string;
    bool dash = true;
    foreach (dchar ch; toLower(s))
    {
        if (isAlphaNum(ch))
        {
            o.put(ch);
            dash = false;
        }
        else if (!dash)
        {
            o.put('-');
            dash = true;
        }
    }
    auto r = o.data;
    while (r.length && r[$ - 1] == '-')
        r = r[0 .. $ - 1];
    return r.length ? r : "abschnitt";
}

/// Rendert Markdown, setzt Anker-IDs auf <h1>–<h6> und baut daraus das Inhaltsverzeichnis.
Rendered renderWithToc(string markdown) @trusted
{
    auto html = renderBody(markdown);
    // vibe.d erzeugt bereits <hN id="...">; die IDs werden durch eindeutige, präfixierte ersetzt.
    auto re = regex(`<h([1-6])(?:\s+id="[^"]*")?>(.*?)</h[1-6]>`, "s");
    auto tagRe = regex(`<[^>]+>`, "g");
    struct Item { int level; string id; string text; }
    Item[] items;
    int[string] seen;
    auto o = appender!string;
    size_t last = 0;
    foreach (m; matchAll(html, re))
    {
        auto inner = m[2].strip;
        auto text = replaceAll(inner, tagRe, "");
        auto slug = slugify(text);
        auto n = seen.get(slug, 0);
        seen[slug] = n + 1;
        auto id = "h-" ~ slug ~ (n ? "-" ~ n.to!string : "");
        o.put(html[last .. m.pre.length]);
        o.put(`<h` ~ m[1] ~ ` id="` ~ id ~ `">` ~ inner ~ `</h` ~ m[1] ~ `>`);
        last = m.pre.length + m.hit.length;
        items ~= Item(m[1].to!int, id, text);
    }
    o.put(html[last .. $]);

    string toc;
    if (items.length >= 2)
    {
        int minLevel = 7;
        foreach (it; items)
            if (it.level < minLevel)
                minLevel = it.level;
        auto t = appender!string;
        t.put(`<ul class="list-unstyled mb-0">`);
        foreach (it; items)
            t.put(`<li style="margin-left:` ~ (it.level - minLevel).to!string ~ `rem"><a href="#` ~ it.id ~ `">` ~ it.text ~ `</a></li>`);
        t.put(`</ul>`);
        toc = t.data;
    }
    return Rendered(o.data, toc);
}


private enum panelKinds = ["info", "warning", "success", "danger", "note", "card", "expand", "columns"];

private string alertDiv(string cls, string text) @trusted
{
    return `<div class="alert alert-` ~ cls ~ `" role="alert">` ~ md(text) ~ `</div>`;
}

private string panelHtml(string kind, string arg, string[] inner) @trusted
{
    auto text = inner.join("\n");
    switch (kind)
    {
    case "info":    return alertDiv("info", text);
    case "warning": return alertDiv("warning", text);
    case "success": return alertDiv("success", text);
    case "danger":  return alertDiv("danger", text);
    case "note":    return alertDiv("secondary", text);
    case "card":
        return `<div class="card my-3"><div class="card-body">` ~ md(text) ~ `</div></div>`;
    case "expand":
        return `<details class="card my-3"><summary class="card-header" style="cursor:pointer">` ~ htmlEscape(arg.length ? arg : "Details")
            ~ `</summary><div class="card-body">` ~ md(text) ~ `</div></details>`;
    case "columns":
    {
        string[] parts;
        string[] cur;
        foreach (l; inner)
        {
            if (l.strip == "|||")
            {
                parts ~= cur.join("\n");
                cur = null;
            }
            else
                cur ~= l;
        }
        parts ~= cur.join("\n");
        string h = `<div class="row my-3">`;
        foreach (p; parts)
            h ~= `<div class="col-md">` ~ md(p) ~ `</div>`;
        return h ~ `</div>`;
    }
    default:
        return md(text);
    }
}

/// Nur http(s)/mailto/relative Links; Bilder ausschließlich von diesem Server (keine externen "Zählpixel").
private string sanitizeUrls(string html) @trusted
{
    auto re = regex(`(href|src)="([^"]*)"`);
    auto o = appender!string;
    size_t last = 0;
    foreach (m; matchAll(html, re))
    {
        auto url = m[2];
        auto lower = toLower(url);
        bool clean = !url.canFind('\\') && !url.canFind!(ch => ch < 0x20);
        bool relative = !lower.canFind(':') && !lower.canFind("&#");
        bool ok = m[1] == "src"
            ? clean && url.startsWith("/") && !url.startsWith("//") && !url.canFind("&#")
            : clean && (relative || lower.startsWith("http://") || lower.startsWith("https://") || lower.startsWith("mailto:"));
        o.put(html[last .. m.pre.length]);
        o.put(ok ? m.hit : m[1] ~ `="#"`);
        last = m.pre.length + m.hit.length;
    }
    o.put(html[last .. $]);
    return o.data;
}

/// Status-Marken [[green:TEXT]] im bereits gerenderten (und escapten) HTML ersetzen.
private string applyStatus(string html) @trusted
{
    auto re = regex(`\[\[(green|red|yellow|blue|gray):([^\]<]+)\]\]`);
    auto o = appender!string;
    size_t last = 0;
    foreach (m; matchAll(html, re))
    {
        string cls = m[1] == "gray" ? "bg-secondary-lt" : "bg-" ~ m[1] ~ "-lt";
        o.put(html[last .. m.pre.length]);
        o.put(`<span class="badge ` ~ cls ~ `">` ~ m[2] ~ `</span>`);
        last = m.pre.length + m.hit.length;
    }
    o.put(html[last .. $]);
    return o.data;
}

/// Markdown + Panels (:::kind ... :::), Spalten, Aufklappbares und Status-Marken -> HTML.
/// Rohes HTML im Markdown bleibt deaktiviert; Panel-Typen sind eine feste Whitelist.
string renderBody(string src) @trusted
{
    auto o = appender!string;
    string[] buf;
    string[] inner;
    string kind, arg;
    bool fence = false;
    auto panelRe = regex(`^:::([a-z]+)(?:\s+(.*))?$`);

    void flush()
    {
        if (buf.length)
        {
            o.put(md(buf.join("\n")));
            buf = null;
        }
    }
    void closePanel()
    {
        o.put(panelHtml(kind, arg, inner));
        kind = "";
        arg = "";
        inner = null;
    }

    bool mermaid;
    string[] diagram;
    auto embedRe = regex(`^::(pdf|drawio)(?:\s+(.*))?$`);
    auto embedArgs = regex(`^(\S+)(?:\s+([0-9]{2,4}))?$`);
    void closeMermaid()
    {
        // Mermaid rendert im Browser (securityLevel "strict"); hier nur escapter Quelltext.
        o.put(`<pre class="mermaid">` ~ htmlEscape(diagram.join("\n")) ~ `</pre>`);
        mermaid = false;
        diagram = null;
    }

    foreach (line; src.splitLines())
    {
        if (mermaid)
        {
            if (line.strip == "```")
                closeMermaid();
            else
                diagram ~= line;
            continue;
        }
        if (kind.length)
        {
            if (line.strip == ":::")
                closePanel();
            else
                inner ~= line;
            continue;
        }
        auto t = line.strip;
        if (!fence && t == "```mermaid")
        {
            flush();
            mermaid = true;
            continue;
        }
        if (t.startsWith("```"))
            fence = !fence;
        if (!fence)
        {
            auto em = matchFirst(t, embedRe);
            if (!em.empty)
            {
                flush();
                auto a = matchFirst(em[2].strip, embedArgs);
                o.put(a.empty ? embedHtml(em[1], "", "") : embedHtml(em[1], a[1], a[2]));
                continue;
            }
            auto m = matchFirst(t, panelRe);
            if (!m.empty && panelKinds[].canFind(m[1]))
            {
                flush();
                kind = m[1];
                arg = m[2];
                continue;
            }
        }
        buf ~= line;
    }
    if (mermaid)
        closeMermaid();
    if (kind.length)
        closePanel();
    flush();
    return sanitizeUrls(applyStatus(o.data));
}

/// Platzhalter für PDF- und draw.io-Viewer; workspace.js ersetzt ihn im Browser. Ohne JavaScript bleibt ein Link.
private string embedHtml(string kind, string url, string height) @safe
{
    if (!isEmbedTarget(url))
        return `<div class="alert alert-danger">⚠ ::` ~ kind ~ ` – /files/ID | /attachments/ID</div>`;
    auto h = height.length ? height : (kind == "pdf" ? "640" : "");
    return `<div class="wk-embed wk-` ~ kind ~ `" data-src="` ~ url ~ `"` ~ (h.length ? ` style="height:` ~ h ~ `px"` : ``) ~ `><a href="` ~ url ~ `">`
        ~ (kind == "pdf" ? "📄 PDF" : "🧩 draw.io") ~ `</a></div>`;
}

private string md(string s) @safe
{
    return filterMarkdown(s, MarkdownFlags.noInlineHtml | MarkdownFlags.backtickCodeBlocks | MarkdownFlags.tables);
}

// ======================================================================
// ======================================================================
// Unit-Tests für Rendering-Helfer (privat, daher im selben Modul)
// ======================================================================
version (unittest)
{
    unittest // Panels
    {
        auto h = renderBody(":::info\nHinweis\n:::\n\nDanach");
        assert(h.canFind("alert alert-info") && h.canFind("Hinweis") && h.canFind("Danach"));
        assert(renderBody(":::warning\nx\n:::").canFind("alert-warning"));
        assert(renderBody(":::danger\nx\n:::").canFind("alert-danger"));
        assert(renderBody(":::note\nx\n:::").canFind("alert-secondary"));
        assert(renderBody(":::card\nx\n:::").canFind(`class="card my-3"`));
    }

    unittest // Spalten und aufklappbare Bereiche
    {
        auto h = renderBody(":::columns\nlinks\n|||\nrechts\n:::");
        assert(h.canFind(`class="row my-3"`));
        size_t n = 0;
        foreach (m; matchAll(h, regex(`class="col-md"`)))
            n++;
        assert(n == 2);
        auto d = renderBody(":::expand Mehr <b>\nVersteckt\n:::");
        assert(d.canFind("<details") && d.canFind("Mehr &lt;b&gt;") && d.canFind("Versteckt"));
    }

    unittest // unbekannte Typen, Codeblöcke und offene Panels
    {
        assert(!renderBody(":::foo\nx\n:::").canFind("alert"));
        assert(!renderBody("```\n:::info\nx\n:::\n```").canFind("alert-info")); // im Codeblock wirkungslos
        assert(renderBody(":::info\nunvollständig").canFind("alert-info"));     // ohne Abschluss wird trotzdem gerendert
    }

    unittest // Sicherheit: rohes HTML bleibt gesperrt
    {
        auto h = renderBody("<script>alert(1)</script>\n\n:::info\n<img src=x onerror=alert(1)>\n:::");
        assert(!h.canFind("<script>") && !h.canFind("<img"));
    }

    unittest // gefährliche Links und externe Bilder
    {
        assert(!renderBody("[x](javascript:alert(1))").canFind("javascript:"));
        assert(!renderBody("![x](https://example.org/p.png)").canFind("example.org"));
        assert(renderBody("![x](/attachments/1)").canFind(`src="/attachments/1"`));
        assert(renderBody("[x](https://example.org/)").canFind("https://example.org/"));
        assert(!renderBody(`[x](https://a.example/" onmouseover="alert(1))`).canFind(`" onmouseover="`));
    }

    unittest // Status-Marken
    {
        assert(renderBody("Status: [[green:FERTIG]]").canFind(`badge bg-green-lt">FERTIG`));
        assert(renderBody("[[gray:ENTWURF]]").canFind("bg-secondary-lt"));
        assert(!renderBody("[[pink:X]]").canFind("badge")); // nur bekannte Farben
    }

    unittest // Mermaid, PDF- und draw.io-Einbettungen
    {
        auto m = renderBody("Text\n\n```mermaid\ngraph TD\n  A-->B<script>\n```\n\nDanach");
        assert(m.canFind(`<pre class="mermaid">graph TD`) && m.canFind("A--&gt;B&lt;script&gt;") && m.canFind("Danach"));
        auto p = renderBody("::pdf /files/12 480");
        assert(p.canFind(`class="wk-embed wk-pdf" data-src="/files/12" style="height:480px"`));
        assert(renderBody("::drawio /attachments/3").canFind(`wk-drawio" data-src="/attachments/3"`));
        assert(renderBody("::pdf https://evil.example/x.pdf").canFind("alert-danger"));
        assert(renderBody("::pdf /files/1\" onload=\"x").canFind("alert-danger"));
        assert(renderBody("::drawio").canFind("alert-danger"));
        assert(!renderBody("```\n::pdf /files/1\n```").canFind("wk-pdf")); // im Codeblock wirkungslos
    }

    unittest // Slugs
    {
        assert(slugify("Hallo Welt!") == "hallo-welt");
        assert(slugify("***") == "abschnitt");
    }

    unittest // Inhaltsverzeichnis und Anker
    {
        auto r = renderWithToc("# Titel\n\ntext\n\n## Abschnitt\n\n## Abschnitt\n");
        assert(r.html.canFind(`id="h-titel"`) && r.html.canFind(`id="h-abschnitt"`) && r.html.canFind(`id="h-abschnitt-1"`));
        assert(r.toc.canFind(`href="#h-titel"`) && r.toc.canFind(`href="#h-abschnitt-1"`));
        assert(renderWithToc("# Nur eine\n").toc.empty);          // erst ab zwei Überschriften
        assert(renderWithToc("kein Heading").html.canFind("kein Heading"));
    }

}
