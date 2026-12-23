/// Reine Fachregeln rund um Dateinamen und Medientypen.
module neko.workspace.domain.services.files;

import std.algorithm : canFind, endsWith;
import std.array : appender, split;
import std.range : take;
import std.string : strip;
import std.uni : isAlphaNum, toLower;

@safe:

/// Bildtypen, die inline ausgeliefert und in Seiten eingebettet werden dürfen (kein SVG).
bool isInlineImage(string mime)
{
    return ["image/png", "image/jpeg", "image/gif", "image/webp"].canFind(toLower(mime.strip));
}

bool isPdf(string mime, string filename)
{
    return toLower(mime.strip) == "application/pdf" || toLower(filename).endsWith(".pdf");
}

/// draw.io-/diagrams.net-Datei (unkomprimiertes oder komprimiertes mxfile-XML).
bool isDrawio(string filename)
{
    auto f = toLower(filename);
    return f.endsWith(".drawio") || f.endsWith(".dio");
}

/// Leeres draw.io-Diagramm.
enum emptyDrawio = `<mxfile><diagram id="d1" name="Seite-1"><mxGraphModel><root><mxCell id="0"/><mxCell id="1" parent="0"/></root></mxGraphModel></diagram></mxfile>`;

/// Prüft grob, ob ein Inhalt ein draw.io-Dokument ist.
bool looksLikeDrawio(const(char)[] s)
{
    import std.algorithm : canFind;
    auto head = s.length > 2000 ? s[0 .. 2000] : s;
    return head.canFind("<mxfile") || head.canFind("<mxGraphModel");
}

/// Entfernt Pfadanteile und ersetzt alles außer Buchstaben, Ziffern, ". - _ Leerzeichen" (max. 100 Zeichen).
string sanitizeFilename(string f)
{
    string base = f;
    foreach_reverse (i, c; f)
        if (c == '/' || c == '\\')
        {
            base = f[i + 1 .. $];
            break;
        }
    auto o = appender!string;
    foreach (dchar c; base.strip.take(100))
        o.put(isAlphaNum(c) || c == '.' || c == '-' || c == '_' || c == ' ' ? c : '_');
    auto r = o.data.strip;
    return r == "." || r == ".." ? "" : r;
}

/// Normalisiert einen virtuellen Ordnerpfad ("a / b/" -> "a/b"). Liefert false bei ungültigen Segmenten.
bool normalizeFolder(string raw, out string folder)
{
    string[] segs;
    foreach (s; raw.split("/"))
    {
        auto seg = s.strip;
        if (!seg.length)
            continue;
        auto clean = sanitizeFilename(seg);
        if (clean != seg || seg.length > 60)
            return false;
        segs ~= seg;
    }
    if (segs.length > 8)
        return false;
    string r;
    foreach (i, s; segs)
        r ~= (i ? "/" : "") ~ s;
    folder = r;
    return true;
}

unittest
{
    assert(sanitizeFilename("../../etc/passwd") == "passwd");
    assert(sanitizeFilename("C:\\x\\Bericht <1>.pdf") == "Bericht _1_.pdf");
    assert(sanitizeFilename("..") == "");
    assert(isInlineImage(" IMAGE/PNG ") && !isInlineImage("image/svg+xml"));
    string f;
    assert(normalizeFolder(" Projekte / 2026/ ", f) && f == "Projekte/2026");
    assert(normalizeFolder("", f) && f == "");
    assert(!normalizeFolder("a/<b>", f));
    assert(!normalizeFolder("../x", f));
    assert(isPdf("application/pdf", "x") && isPdf("application/octet-stream", "A.PDF") && !isPdf("text/plain", "a.txt"));
    assert(isDrawio("Ablauf.drawio") && !isDrawio("a.xml"));
    assert(looksLikeDrawio(emptyDrawio) && !looksLikeDrawio("<html>"));
}
