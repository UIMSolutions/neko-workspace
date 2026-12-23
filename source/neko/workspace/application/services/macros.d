/// Kleine, bewusst eingeschränkte Makrosprache: {@name key="wert"}.
/// Kein beliebiger Code; Daten werden vom Aufrufer bereits berechtigungsgefiltert übergeben.
/// Ergebnis ist Markdown (rohes HTML bleibt im Renderer gesperrt).
module neko.workspace.application.services.macros;

import std.algorithm : canFind, filter, map, sort, startsWith;
import std.array : appender, array, join, replicate;
import std.conv : to;
import std.datetime : Date, days;
import std.format : format;
import std.regex : matchAll, matchFirst, regex;
import std.string : indexOf, replace, split, strip;
import std.uni : toLower, toUpper;

struct MacroItem
{
    string id;
    string parentId;
    string title;
    string url;
    string author;
    string updated; // "yyyy-mm-dd hh:mm"
    string mime;    // nur Anhänge/Dateien
}

struct MacroData
{
    string title, space, author, updated, versionNo, date;
    string user;             // angemeldeter Leser ("" = anonym)
    MacroItem[] children;    // Unterseiten der aktuellen Seite
    MacroItem[] pages;       // alle sichtbaren Seiten des Spaces
    MacroItem[] attachments;
    MacroItem[] files;       // Dateiablage des Spaces (parentId = Ordner)
    string library;          // Inhalt der Seite "Makros" (nur {@define} wird genutzt)
    /// Quelltext einer anderen Seite (ID oder Titel) für {@include}; null = nicht gefunden/kein Zugriff.
    /// Der Aufrufer prüft die Leserechte.
    string delegate(string pageRef) @safe include;
}

/// Erlaubte Einbettungsziele: nur Dateien und Anhänge dieses Servers.
bool isEmbedTarget(string url) @safe
{
    return !matchFirst(url, regex(`^/(files|attachments)/[0-9]+$`)).empty;
}

private immutable panelTypes = ["info", "warning", "success", "danger", "note", "card", "expand"];
private immutable statusColors = ["green", "yellow", "red", "blue", "gray"];
private immutable blockNames = ["for", "if", "define", "mermaid", "panel"];

private enum maxSteps = 5_000;
private enum maxDepth = 8;
private enum maxOutput = 200_000;

private class MacroError : Exception
{
    this(string msg) { super(msg); }
}

private struct Node
{
    string text;           // nur bei Textknoten (name leer)
    string name;
    string[string] args;
    Node[] inner;          // Rumpf von for/if/define
    Node[] other;          // else-Zweig
}

/// Position der schließenden Klammer (außerhalb von "..."), sonst src.length.
private size_t closing(string src, size_t i)
{
    bool quoted;
    for (; i < src.length && src[i] != '\n'; i++)
    {
        if (src[i] == '"')
            quoted = !quoted;
        else if (src[i] == '}' && !quoted)
            return i;
    }
    return src.length;
}

private Node parseTag(string inner)
{
    inner = inner.strip;
    size_t n = 0;
    while (n < inner.length && inner[n] != ' ')
        n++;
    Node node;
    node.name = n ? inner[0 .. n] : "?";
    foreach (m; matchAll(inner[n .. $], regex(`([a-z_]+)="([^"]*)"`)))
        node.args[m[1]] = m[2];
    return node;
}

/// Zerlegt in Text und Tags; in Codeblöcken und `Inline-Code` passiert nichts.
private Node[] tokenize(string src)
{
    Node[] r;
    size_t start = 0, i = 0;
    bool fence, code, lineStart = true;
    while (i < src.length)
    {
        if (lineStart)
        {
            size_t j = i;
            while (j < src.length && (src[j] == ' ' || src[j] == '\t'))
                j++;
            code = false;
            lineStart = false;
            if (src[j .. $].startsWith("```"))
            {
                fence = !fence;
                auto nl = src[i .. $].indexOf('\n');
                i = nl < 0 ? src.length : i + nl;
                continue;
            }
        }
        if (i >= src.length)
            break;
        if (src[i] == '\n')
        {
            lineStart = true;
            i++;
            continue;
        }
        if (!fence && src[i] == '`')
            code = !code;
        else if (!fence && !code && src[i .. $].startsWith("{@"))
        {
            auto end = closing(src, i + 2);
            if (end < src.length)
            {
                if (i > start)
                    r ~= Node(src[start .. i]);
                r ~= parseTag(src[i + 2 .. end]);
                i = end + 1;
                start = i;
                continue;
            }
        }
        i++;
    }
    if (start < src.length)
        r ~= Node(src[start .. $]);
    return r;
}

private Node[] build(Node[] flat, ref size_t i, out string stop, int depth)
{
    Node[] r;
    while (i < flat.length)
    {
        auto n = flat[i++];
        if (n.name == "end" || n.name == "else")
        {
            stop = n.name;
            return r;
        }
        if (blockNames.canFind(n.name))
        {
            if (depth >= maxDepth)
                throw new MacroError("Blöcke zu tief verschachtelt");
            string s;
            n.inner = build(flat, i, s, depth + 1);
            if (s == "else" && n.name == "if")
                n.other = build(flat, i, s, depth + 1);
            if (s != "end")
                throw new MacroError("{@" ~ n.name ~ "} ohne passendes {@end}");
        }
        r ~= n;
    }
    return r;
}

private Node[] parse(string src)
{
    auto flat = tokenize(src);
    size_t i = 0;
    string stop;
    auto nodes = build(flat, i, stop, 0);
    if (stop.length)
        throw new MacroError("{@" ~ stop ~ "} ohne öffnenden Block");
    return nodes;
}

/// Daten (z. B. Seitentitel) dürfen kein Markdown einschleusen.
string mdEscape(string s)
{
    auto o = appender!string;
    foreach (dchar c; s)
    {
        if (c == '\n' || c == '\r')
            o.put(' ');
        else
        {
            if (`\*_[]()#`.canFind(c) || c == '`')
                o.put('\\');
            o.put(c);
        }
    }
    return o.data;
}

private string link(MacroItem it) { return "[" ~ mdEscape(it.title) ~ "](" ~ it.url ~ ")"; }

private class Interpreter
{
    MacroData data;
    Node[string] defs;
    string[string] vars;
    int steps;
    size_t produced;

    this(MacroData data) { this.data = data; }

    private string resolve(string value)
    {
        if (value.startsWith("$"))
            if (auto v = value[1 .. $] in vars)
                return *v;
        return value;
    }

    private string arg(Node n, string key, string fallback = "")
    {
        if (auto v = key in n.args)
            return resolve(*v);
        return fallback;
    }

    private int limit(Node n)
    {
        try
            return arg(n, "limit", "20").to!int;
        catch (Exception)
            throw new MacroError("limit muss eine Zahl sein");
    }

    private MacroItem[] items(string source, int max)
    {
        MacroItem[] r;
        switch (source)
        {
        case "children":    r = data.children.dup; break;
        case "pages":       r = data.pages.dup; break;
        case "attachments": r = data.attachments.dup; break;
        case "files":       r = data.files.dup; break;
        case "images":      r = data.attachments.filter!(a => isImage(a.mime)).array; break;
        case "recent":
            r = data.pages.dup;
            r.sort!((a, b) => a.updated > b.updated);
            break;
        default:
            throw new MacroError("Unbekannte Liste: " ~ source);
        }
        if (max >= 0 && r.length > max)
            r = r[0 .. max];
        return r;
    }

    private static bool isImage(string mime)
    {
        return ["image/png", "image/jpeg", "image/gif", "image/webp"].canFind(toLower(mime));
    }

    /// Liste mit optionalen Argumenten in= / values= / filter= / folder= / sort= / limit=.
    private MacroItem[] query(Node n, string defaultSource = "")
    {
        auto source = arg(n, "in", defaultSource);
        MacroItem[] r;
        if (source == "values")
        {
            foreach (v; arg(n, "values").split(","))
                if (v.strip.length)
                    r ~= MacroItem("", "", v.strip, "", "", "");
        }
        else
            r = items(source, -1);
        if ("folder" in n.args)
        {
            auto f = arg(n, "folder");
            r = r.filter!(it => it.parentId == f).array;
        }
        if (auto f = arg(n, "filter").toLower)
            if (f.length)
                r = r.filter!(it => it.title.toLower.canFind(f)).array;
        switch (arg(n, "sort"))
        {
        case "":         break;
        case "title":    r.sort!((a, b) => a.title.toLower < b.title.toLower); break;
        case "-title":   r.sort!((a, b) => a.title.toLower > b.title.toLower); break;
        case "updated":  r.sort!((a, b) => a.updated < b.updated); break;
        case "-updated": r.sort!((a, b) => a.updated > b.updated); break;
        case "author":   r.sort!((a, b) => a.author < b.author); break;
        default:         throw new MacroError("sort: title, -title, updated, -updated oder author");
        }
        auto max = limit(n);
        if (max >= 0 && r.length > max)
            r = r[0 .. max];
        return r;
    }

    private string table(Node n)
    {
        auto cols = arg(n, "columns", "title,author,updated").split(",").map!(c => c.strip).array;
        static immutable heads = ["title": "Titel", "link": "Seite", "author": "Autor", "updated": "Geändert", "folder": "Ordner"];
        foreach (c; cols)
            if (c !in heads)
                throw new MacroError("columns: title, link, author, updated, folder");
        auto its = query(n, "children");
        if (!its.length)
            return "_Keine Einträge_";
        string r = "\n\n| " ~ cols.map!(c => heads[c]).join(" | ") ~ " |\n|" ~ "---|".replicate(cols.length) ~ "\n";
        foreach (it; its)
        {
            string[] cells;
            foreach (c; cols)
                final switch (c)
                {
                case "title":   cells ~= it.url.length ? link(it) : mdEscape(it.title); break;
                case "link":    cells ~= link(it); break;
                case "author":  cells ~= mdEscape(it.author); break;
                case "updated": cells ~= it.updated; break;
                case "folder":  cells ~= mdEscape(it.parentId); break;
                }
            r ~= "| " ~ cells.map!(x => x.length ? x.replace("|", "\\|") : " ").join(" | ") ~ " |\n";
        }
        return r ~ "\n";
    }

    /// {@date}, {@date add="7"}, {@date format="de"} (iso | de | us | long)
    private string date(Node n)
    {
        Date d;
        try
            d = Date.fromISOExtString(data.date.length >= 10 ? data.date[0 .. 10] : "2000-01-01");
        catch (Exception)
            return data.date;
        if (auto a = "add" in n.args)
        {
            try
                d += arg(n, "add").to!int.days;
            catch (Exception)
                throw new MacroError("add muss eine Zahl sein (Tage)");
        }
        switch (arg(n, "format", "iso"))
        {
        case "iso":  return d.toISOExtString();
        case "de":   return format("%02d.%02d.%04d", d.day, cast(int) d.month, d.year);
        case "us":   return format("%02d/%02d/%04d", cast(int) d.month, d.day, d.year);
        case "long":
            static immutable monate = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August",
                                       "September", "Oktober", "November", "Dezember"];
            return format("%d. %s %d", d.day, monate[d.month - 1], d.year);
        default:     throw new MacroError("format: iso, de, us oder long");
        }
    }

    private string embed(string kind, Node n)
    {
        auto src = arg(n, "src");
        if (!isEmbedTarget(src))
            throw new MacroError(kind ~ ": src muss /files/ID oder /attachments/ID sein");
        auto h = arg(n, "height");
        if (h.length && (matchFirst(h, regex(`^[0-9]{2,4}$`)).empty))
            throw new MacroError("height muss eine Zahl (Pixel) sein");
        return "\n::" ~ kind ~ " " ~ src ~ (h.length ? " " ~ h : "") ~ "\n";
    }

    private string list(MacroItem[] its, bool withDate)
    {
        if (!its.length)
            return "_Keine Einträge_";
        string r = "\n\n";
        foreach (it; its)
            r ~= "- " ~ link(it) ~ (withDate ? " – " ~ it.updated : "") ~ "\n";
        return r ~ "\n";
    }

    private string tree(string parent, int level)
    {
        string r;
        if (level > 10)
            return r;
        foreach (it; data.pages)
            if (it.parentId == parent)
            {
                if (++steps > maxSteps)
                    throw new MacroError("Zu viele Schritte");
                auto indent = new char[level * 4];
                indent[] = ' ';
                r ~= indent.idup ~ "- " ~ link(it) ~ "\n" ~ tree(it.id, level + 1);
            }
        return r;
    }

    private string builtin(Node n)
    {
        switch (n.name)
        {
        case "title":       return mdEscape(data.title);
        case "space":       return mdEscape(data.space);
        case "author":      return mdEscape(data.author);
        case "updated":     return data.updated;
        case "version":     return data.versionNo;
        case "date":        return date(n);
        case "children":    return list(items("children", limit(n)), false);
        case "attachments": return list(items("attachments", limit(n)), false);
        case "recent":      return list(items("recent", limit(n)), true);
        case "tree":        return "\n\n" ~ tree("", 0) ~ "\n";
        case "user":        return data.user.length ? mdEscape(data.user) : "anonym";
        case "count":       return query(n).length.to!string;
        case "table":       return table(n);
        case "list":        return list(query(n, "children"), arg(n, "dates") == "yes");
        case "files":
        {
            auto its = query(n, "files");
            if (!its.length)
                return "_Keine Einträge_";
            string r = "\n\n";
            foreach (it; its)
                r ~= "- " ~ (isImage(it.mime) ? "🖼️ " : "📄 ") ~ link(it) ~ (it.parentId.length ? " (" ~ mdEscape(it.parentId) ~ ")" : "") ~ "\n";
            return r ~ "\n";
        }
        case "gallery":
        {
            string r = "\n\n";
            foreach (it; query(n, "images"))
                r ~= "![" ~ mdEscape(it.title) ~ "](" ~ it.url ~ ") ";
            return r == "\n\n" ? "_Keine Bilder_" : r ~ "\n\n";
        }
        case "status":
        {
            auto c = arg(n, "color", "gray");
            if (!statusColors.canFind(c))
                throw new MacroError("color: green, yellow, red, blue oder gray");
            auto t = arg(n, "text", "STATUS");
            return "[[" ~ c ~ ":" ~ t.replace("]", "").replace("[", "") ~ "]]";
        }
        case "upper":       return mdEscape(toUpper(arg(n, "text")));
        case "lower":       return mdEscape(toLower(arg(n, "text")));
        case "pdf":         return embed("pdf", n);
        case "drawio":      return embed("drawio", n);
        case "include":     return include(n);
        default:            throw new MacroError("Unbekanntes Makro: " ~ n.name);
        }
    }

    private string[] includeStack;
    private int depthNow;

    private string include(Node n)
    {
        auto pageRef = arg(n, "page");
        if (!pageRef.length)
            throw new MacroError("include: page=\"ID oder Titel\" fehlt");
        if (data.include is null)
            return "_Einbinden ist hier nicht verfügbar_";
        if (includeStack.canFind(pageRef) || includeStack.length >= 3)
            throw new MacroError("include: Seite bindet sich (indirekt) selbst ein");
        auto src = data.include(pageRef);
        if (src is null)
            return "_Seite nicht gefunden: " ~ mdEscape(pageRef) ~ "_";
        includeStack ~= pageRef;
        scope (exit) includeStack = includeStack[0 .. $ - 1];
        return run(parse(src), depthNow + 1);
    }

    string run(Node[] nodes, int depth)
    {
        if (depth > maxDepth)
            throw new MacroError("Makros zu tief verschachtelt (Rekursion?)");
        auto o = appender!string;
        foreach (n; nodes)
        {
            if (++steps > maxSteps)
                throw new MacroError("Zu viele Schritte");
            depthNow = depth;
            auto piece = eval(n, depth);
            produced += piece.length;
            if (produced > maxOutput)
                throw new MacroError("Ausgabe zu groß");
            o.put(piece);
        }
        return o.data;
    }

    /// {@if has="children"} · {@if count="pages" min="3" max="9"} · {@if var="x" equals|not|contains="…"}
    /// · {@if var="x"} (nicht leer) · {@if user="yes"} (angemeldet)
    private bool condition(Node n)
    {
        if (auto has = "has" in n.args)
            return items(*has, -1).length > 0;
        if (auto src = "count" in n.args)
        {
            auto c = cast(long) items(*src, -1).length;
            try
            {
                if ("min" in n.args && c < arg(n, "min").to!long) return false;
                if ("max" in n.args && c > arg(n, "max").to!long) return false;
                if ("equals" in n.args && c != arg(n, "equals").to!long) return false;
            }
            catch (Exception)
                throw new MacroError("min/max/equals müssen Zahlen sein");
            return true;
        }
        if (auto u = "user" in n.args)
            return (data.user.length > 0) == (*u != "no");
        auto v = arg(n, "var") in vars;
        auto val = v is null ? "" : *v;
        if ("equals" in n.args) return v !is null && val == arg(n, "equals");
        if ("not" in n.args) return val != arg(n, "not");
        if ("contains" in n.args) return val.toLower.canFind(arg(n, "contains").toLower);
        return val.length > 0;
    }

    private string eval(Node n, int depth)
    {
        switch (n.name)
        {
        case "":
            return n.text;
        case "define":
            defs[arg(n, "name")] = n;
            return "";
        case "set":
            vars[arg(n, "name")] = arg(n, "value");
            return "";
        case "if":
            return run(condition(n) ? n.inner : n.other, depth + 1);
        case "mermaid":
            return "\n```mermaid\n" ~ run(n.inner, depth + 1).strip ~ "\n```\n";
        case "panel":
        {
            auto t = arg(n, "type", "info");
            if (!panelTypes.canFind(t))
                throw new MacroError("type: info, warning, success, danger, note, card oder expand");
            auto title = arg(n, "title").replace("\n", " ");
            return "\n:::" ~ t ~ (t == "expand" ? " " ~ (title.length ? title : "Details") : "") ~ "\n"
                ~ (t != "expand" && title.length ? "**" ~ mdEscape(title) ~ "**\n\n" : "")
                ~ run(n.inner, depth + 1).strip ~ "\n:::\n";
        }
        case "for":
        {
            auto saved = vars.dup;
            string r;
            auto its = query(n);
            foreach (i, it; its)
            {
                if (++steps > maxSteps)
                    throw new MacroError("Zu viele Schritte");
                vars["item.index"] = (i + 1).to!string;
                vars["item.first"] = i == 0 ? "yes" : "";
                vars["item.last"] = i + 1 == its.length ? "yes" : "";
                vars["item.value"] = mdEscape(it.title);
                vars["item.folder"] = mdEscape(it.parentId);
                vars["item.title"] = mdEscape(it.title);
                vars["item.url"] = it.url;
                vars["item.link"] = it.url.length ? link(it) : mdEscape(it.title);
                vars["item.author"] = mdEscape(it.author);
                vars["item.updated"] = it.updated;
                r ~= run(n.inner, depth + 1);
            }
            vars = saved;
            return r;
        }
        default:
            if (auto v = n.name in vars)
                return *v;
            if (auto m = n.name in defs)
            {
                auto body_ = m.inner;
                auto params = arg(*m, "params").split(",");
                string[string] values;
                foreach (p; params)
                    values[p.strip] = arg(n, p.strip);
                auto before = vars.dup;
                foreach (k, val; values)
                    vars[k] = val;
                auto result = run(body_, depth + 1);
                vars = before;
                return result;
            }
            return builtin(n);
        }
    }
}

/// Expandiert alle Makros. Bei Fehlern erscheint ein Hinweis, gefolgt vom unveränderten Quelltext.
string expandMacros(string src, MacroData data) @trusted
{
    if (!src.canFind("{@"))
        return src;
    try
    {
        auto interp = new Interpreter(data);
        if (data.library.canFind("{@define"))
            foreach (n; parse(data.library))
                if (n.name == "define")
                    interp.defs[interp.arg(n, "name")] = n;
        return interp.run(parse(src), 0);
    }
    catch (MacroError e)
        return "**⚠ Makrofehler: " ~ mdEscape(e.msg) ~ "**\n\n" ~ src;
}
