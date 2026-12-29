/// Typsichere Konfiguration. Reihenfolge: eingebaute Defaults -> JSON-Datei (config/default.json
/// bzw. NEKO_CONFIG) -> Umgebungsvariablen (höchste Priorität).
module neko.workspace.infrastructure.configuration.config;

import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.string : split, strip, toLower;

import vibe.data.json : Json, parseJsonString;

@safe:

struct AppConfig
{
    ushort port = 8080;
    string[] bindAddresses = ["0.0.0.0"];
    string databasePath = "neko-workspace.db";      /// SQLite-Datei (":memory:" für flüchtigen Betrieb)
    string projectsOrigin;
    string databaseUrl;                    /// PostgreSQL-URL; gesetzt -> PostgreSQL statt SQLite
    bool openRegistration = true;
    bool secureCookies;                    /// Cookie-Flag "Secure" (hinter HTTPS)
    string tlsCertFile;                    /// gesetzt (mit tlsKeyFile) -> HTTPS direkt im Server
    string tlsKeyFile;
    string defaultLanguage = "de";         /// "de" oder "en"
    string defaultRole = "author";         /// Rolle neuer Benutzer
    string storagePath = "data/files";     /// Wurzel der Dateiablage
    long maxUploadMb = 50;                 /// Höchstgröße je Datei der Dateiablage
    long quotaMb = 0;                      /// Kontingent je Ablage (0 = unbegrenzt)
    string logLevel = "info";
}

/// Lädt die Konfiguration. `env` ist für Tests austauschbar.
AppConfig loadConfig(string delegate(string, string) @safe env = null)
{
    if (env is null)
        env = (string k, string d) @trusted => environment.get(k, d);
    AppConfig c;
    auto file = env("NEKO_CONFIG", "config/default.json");
    if (file.length && exists(file))
        applyJson(c, parseJsonString(readText(file), file));
    applyEnv(c, env);
    if (c.projectsOrigin.length && !validCalendarOrigin(c.projectsOrigin))
        throw new Exception("Ungültige NEKO_PROJECTS_ORIGIN");
    return c;
}

void applyJson(ref AppConfig c, Json j) @trusted
{
    T get(T)(Json node, string name, T fallback)
    {
        auto v = node[name];
        if (v.type == Json.Type.undefined || v.type == Json.Type.null_)
            return fallback;
        static if (is(T == string[]))
        {
            string[] r;
            foreach (x; v)
                r ~= x.get!string;
            return r;
        }
        else static if (is(T == bool))
            return v.get!bool;
        else static if (is(T == string))
            return v.get!string;
        else
            return v.to!long.to!T;
    }
    if (j.type != Json.Type.object)
        return;
    c.projectsOrigin = get(j, "projectsOrigin", c.projectsOrigin);
    c.port = get(j, "port", c.port);
    c.bindAddresses = get(j, "bindAddresses", c.bindAddresses);
    c.openRegistration = get(j, "openRegistration", c.openRegistration);
    c.secureCookies = get(j, "secureCookies", c.secureCookies);
    c.defaultLanguage = get(j, "defaultLanguage", c.defaultLanguage);
    c.defaultRole = get(j, "defaultRole", c.defaultRole);
    c.logLevel = get(j, "logLevel", c.logLevel);
    auto db = j["database"];
    if (db.type == Json.Type.object)
    {
        c.databasePath = get(db, "path", c.databasePath);
        c.databaseUrl = get(db, "url", c.databaseUrl);
    }
    auto tls = j["tls"];
    if (tls.type == Json.Type.object)
    {
        c.tlsCertFile = get(tls, "certFile", c.tlsCertFile);
        c.tlsKeyFile = get(tls, "keyFile", c.tlsKeyFile);
    }
    auto st = j["storage"];
    if (st.type == Json.Type.object)
    {
        c.storagePath = get(st, "path", c.storagePath);
        c.maxUploadMb = get(st, "maxUploadMb", c.maxUploadMb);
        c.quotaMb = get(st, "quotaMb", c.quotaMb);
    }
}

private bool flag(string v)
{
    import std.algorithm : canFind;
    return ["1", "true", "yes", "on"].canFind(toLower(v.strip));
}

void applyEnv(ref AppConfig c, string delegate(string, string) @safe env)
{
    string v(string k) { return env(k, "").strip; }
    if (v("NEKO_PROJECTS_ORIGIN").length) c.projectsOrigin = v("NEKO_PROJECTS_ORIGIN");
    if (v("NEKO_PORT").length) c.port = v("NEKO_PORT").to!ushort;
    if (v("NEKO_BIND").length) c.bindAddresses = v("NEKO_BIND").split(",");
    if (v("NEKO_DB").length) c.databasePath = v("NEKO_DB");
    if (v("NEKO_DATABASE_URL").length) c.databaseUrl = v("NEKO_DATABASE_URL");
    if (v("NEKO_OPEN_REGISTRATION").length) c.openRegistration = flag(v("NEKO_OPEN_REGISTRATION"));
    if (v("NEKO_SECURE_COOKIES").length) c.secureCookies = flag(v("NEKO_SECURE_COOKIES"));
    if (v("NEKO_TLS_CERT").length) c.tlsCertFile = v("NEKO_TLS_CERT");
    if (v("NEKO_TLS_KEY").length) c.tlsKeyFile = v("NEKO_TLS_KEY");
    if (v("NEKO_LANG").length) c.defaultLanguage = toLower(v("NEKO_LANG"));
    if (v("NEKO_DEFAULT_ROLE").length) c.defaultRole = v("NEKO_DEFAULT_ROLE");
    if (v("NEKO_STORAGE").length) c.storagePath = v("NEKO_STORAGE");
    if (v("NEKO_MAX_UPLOAD_MB").length) c.maxUploadMb = v("NEKO_MAX_UPLOAD_MB").to!long;
    if (v("NEKO_QUOTA_MB").length) c.quotaMb = v("NEKO_QUOTA_MB").to!long;
    if (v("NEKO_LOG_LEVEL").length) c.logLevel = v("NEKO_LOG_LEVEL");
    if (c.defaultLanguage != "en")
        c.defaultLanguage = "de";
    if (c.maxUploadMb < 1)
        c.maxUploadMb = 1;
}

unittest
{
    AppConfig c;
    applyJson(c, parseJsonString(`{"port": 9000, "database": {"path": "x.db"}, "storage": {"maxUploadMb": 5}, "openRegistration": false}`));
    assert(c.port == 9000 && c.databasePath == "x.db" && c.maxUploadMb == 5 && !c.openRegistration);
    string[string] e = ["NEKO_PORT": "9100", "NEKO_LANG": "EN", "NEKO_OPEN_REGISTRATION": "true", "NEKO_STORAGE": "/s"];
    applyEnv(c, (string k, string d) @safe => e.get(k, d));
    assert(c.port == 9100 && c.defaultLanguage == "en" && c.openRegistration && c.storagePath == "/s");
    e["NEKO_LANG"] = "fr";
    applyEnv(c, (string k, string d) @safe => e.get(k, d));
    assert(c.defaultLanguage == "de");
}

/// A single HTTPS origin. Never interpret a path, wildcard or CSP directive as an origin.
private bool validCalendarOrigin(string origin) @safe
{
    import std.algorithm : startsWith;
    import std.string : split;
    if (!origin.startsWith("https://")) return false;
    auto parts = origin[8 .. $].split(":");
    if (!parts.length || parts.length > 2 || !parts[0].length || parts[0].length > 253) return false;
    foreach (label; parts[0].split("."))
    {
        if (!label.length || label.length > 63 || label[0] == '-' || label[$-1] == '-') return false;
        foreach (c; label)
            if (!(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-'))
                return false;
    }
    if (parts.length == 2)
    {
        if (!parts[1].length || parts[1].length > 5) return false;
        uint port;
        foreach (c; parts[1])
        {
            if (c < '0' || c > '9') return false;
            port = port * 10 + c - '0';
        }
        if (!port || port > 65535) return false;
    }
    return true;
}

unittest
{
    assert(validCalendarOrigin("https://host.example:8443"));
    assert(validCalendarOrigin("https://host.example"));
    foreach (bad; ["", "http://host", "https://", "https://host/", "https://*.example",
                   "https://user@host", "https://host:65536", "https://host; script-src *", "https://host\nX:1"])
        assert(!validCalendarOrigin(bad));
}
