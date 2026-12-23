/// Kleine, zustandslose Hilfsfunktionen des Web-Adapters.
module neko.workspace.presentation.web.helpers;

import std.algorithm : canFind;
import std.array : appender, join, split;
import std.conv : to;
import std.datetime : SysTime;
import std.format : format;
import std.string : replace;
import std.zip : ArchiveMember, CompressionMethod, ZipArchive;

import vibe.textfilter.html : htmlEscape;

import neko.workspace.application.dtos : ExportEntry;

@safe:

/// HTML-Escaping für Text und Attributwerte. vibe.d's htmlEscape lässt Anführungszeichen stehen,
/// daher werden " und ' zusätzlich ersetzt (sonst Ausbruch aus value="…" möglich).
string e(string s) { return htmlEscape(s).replace(`"`, "&quot;").replace("'", "&#39;"); }

/// Zeitstempel "yyyy-mm-dd hh:mm".
string ts(SysTime t) { return t.toISOExtString()[0 .. 16].replace("T", " "); }

/// 1536 -> "1.5 KB"
string formatSize(long bytes)
{
    if (bytes < 1024)
        return bytes.to!string ~ " B";
    if (bytes < 1024 * 1024)
        return format("%.1f KB", bytes / 1024.0);
    if (bytes < 1024L * 1024 * 1024)
        return format("%.1f MB", bytes / (1024.0 * 1024));
    return format("%.2f GB", bytes / (1024.0 * 1024 * 1024));
}

/// CSV-Zeile mit Schutz gegen Formel-Injektion in Tabellenkalkulationen.
string csvLine(string[] cells)
{
    string[] r;
    foreach (cell; cells)
    {
        if (cell.length && "=+-@\t\r".canFind(cell[0]))
            cell = "'" ~ cell;
        r ~= `"` ~ cell.replace(`"`, `""`) ~ `"`;
    }
    return r.join(";") ~ "\r\n";
}

/// "a, b;c\nd" -> ["a","b","c","d"]
string[] parseUsers(string s)
{
    return s.replace(",", " ").replace(";", " ").replace("\n", " ").replace("\r", " ").split();
}

/// Platzhalter in Vorlagen; {{date}}/{{author}} als englische Varianten.
string fillPlaceholders(string s, string date, string author)
{
    return s.replace("{{datum}}", date).replace("{{autor}}", author)
            .replace("{{date}}", date).replace("{{author}}", author);
}

/// Dateiname für HTTP-Header/ZIP: Umlaute transliterieren, Rest auf ASCII beschränken.
string asciiName(string s)
{
    s = s.replace("ä", "ae").replace("ö", "oe").replace("ü", "ue")
         .replace("Ä", "Ae").replace("Ö", "Oe").replace("Ü", "Ue").replace("ß", "ss");
    auto o = appender!string;
    foreach (char ch; s)
        o.put(ch < 128 && ch >= 32 && ch != '"' && ch != '\\' ? ch : '_');
    return o.data;
}

/// Content-Disposition mit ASCII-Fallback und UTF-8-Namen (RFC 6266/5987).
string contentDisposition(string kind, string filename)
{
    import std.uri : encodeComponent;
    return kind ~ `; filename="` ~ asciiName(filename) ~ `"; filename*=UTF-8''` ~ (() @trusted => encodeComponent(filename))();
}

/// Nur relative Pfade dieses Servers als Rücksprungziel (kein Open Redirect).
string safeBack(string url, string fallback = "/")
{
    return url.length && url[0] == '/' && !(url.length > 1 && (url[1] == '/' || url[1] == '\\'))
        && !url.canFind!(c => c < 0x20) ? url : fallback;
}

ubyte[] zipEntries(ExportEntry[] entries) @trusted
{
    auto zip = new ZipArchive;
    foreach (en; entries)
    {
        auto m = new ArchiveMember;
        m.name = asciiName(en.path);
        m.compressionMethod = CompressionMethod.deflate;
        m.expandedData = cast(ubyte[]) en.content.dup;
        zip.addMember(m);
    }
    return cast(ubyte[]) zip.build();
}

unittest // Hilfsfunktionen
{
    assert(asciiName("Übergröße \"x\".md") == "Uebergroesse _x_.md");
    assert(fillPlaceholders("{{datum}} von {{autor}}", "2026-12-20", "ed") == "2026-12-20 von ed");
    assert(fillPlaceholders("{{date}} by {{author}}", "2026-12-20", "ed") == "2026-12-20 by ed");
    assert(e("<a href=\"x\">&") == "&lt;a href=&quot;x&quot;&gt;&amp;");
    assert(e(`" onfocus="alert(1)`) == "&quot; onfocus=&quot;alert(1)" && e("'") == "&#39;");
    assert(["=1+1", `a"b`].csvLine == "\"'=1+1\";\"a\"\"b\"\r\n");
    assert(parseUsers("a, b;c\nd\r\n e") == ["a", "b", "c", "d", "e"]);
    assert(formatSize(10) == "10 B" && formatSize(1536) == "1.5 KB" && formatSize(5 * 1024 * 1024) == "5.0 MB");
    assert(safeBack("/pages/1") == "/pages/1" && safeBack("//evil.example") == "/" && safeBack("https://x") == "/");
    assert(contentDisposition("attachment", "Bericht ä.pdf") == `attachment; filename="Bericht ae.pdf"; filename*=UTF-8''Bericht%20%C3%A4.pdf`);
}
