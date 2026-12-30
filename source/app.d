/// Composition Root: liest die Konfiguration, verdrahtet Adapter, Ports und Dienste und startet den Server.
module app;

import std.conv : to;
import std.path : buildPath;

import vibe.core.core : runApplication;
import vibe.core.log;
import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.http.session : MemorySessionStore;
import vibe.stream.tls : createTLSContext, TLSContextKind;

import neko.workspace.application;
import neko.workspace.infrastructure;
import neko.workspace.persistence;
import neko.workspace.ports;
import neko.workspace.presentation;

void main()
{
    auto cfg = loadConfig();
    setLogLevel(cfg.logLevel == "debug" ? LogLevel.debug_ : cfg.logLevel == "warn" ? LogLevel.warn : LogLevel.info);

    // Persistenz: PostgreSQL, wenn eine URL gesetzt ist, sonst SQLite (":memory:" = nur im Speicher)
    PgDb pg;
    SpaceRepository spaces;
    PageRepository pages;
    UserRepository users;
    RoleRepository roles;
    AttachmentRepository attachments;
    TemplateRepository templates;
    FileRepository files;
    AuditLog audit;
    if (cfg.databaseUrl.length)
    {
        pg = new PgDb(cfg.databaseUrl);
        spaces = new PgSpaceRepository(pg);
        pages = new PgPageRepository(pg);
        users = new PgUserRepository(pg);
        roles = new PgRoleRepository(pg);
        attachments = new PgAttachmentRepository(pg);
        templates = new PgTemplateRepository(pg);
        files = new PgFileRepository(pg);
        audit = new PgAuditLog(pg);
    }
    else
    {
        auto db = new SqliteDb(cfg.databasePath);
        spaces = new SqliteSpaceRepository(db);
        pages = new SqlitePageRepository(db);
        users = new SqliteUserRepository(db);
        roles = new SqliteRoleRepository(db);
        attachments = new SqliteAttachmentRepository(db);
        templates = new SqliteTemplateRepository(db);
        files = new SqliteFileRepository(db);
        audit = new SqliteAuditLog(db);
    }
    BlobStorage blobs;
    if (cfg.databasePath == ":memory:" && !cfg.databaseUrl.length)
        blobs = new MemoryBlobStorage;
    else
        blobs = new FileSystemBlobStorage(cfg.storagePath);

    auto hasher = new IteratedSha256Hasher;
    auto wiki = new WikiService(spaces, pages, users, attachments, templates, audit);
    auto auth = new AuthService(users, roles, hasher, cfg.openRegistration, audit, cfg.defaultRole);
    auto admin = new AdminService(users, roles, hasher, audit);
    auto fileService = new FileService(wiki, files, blobs, audit, cfg.maxUploadMb * 1024 * 1024, cfg.quotaMb * 1024 * 1024);

    void seed() { auth.ensureBuiltinRoles(); wiki.seed(); }
    if (pg !is null)
        pg.withLock(&seed); // mehrere Replikas starten gleichzeitig
    else
        seed();

    import std.process : environment;
    import neko.workspace.infrastructure.mail : parseFolders;
    import std.exception : enforce;
    auto mail = parseFolders(environment.get("NEKO_MAIL_INSTANCE", ""), environment.get("NEKO_MAIL_FOLDERS", ""));
    void checkOwner() { enforce(users.exists(mail.owner) && !users.get(mail.owner).disabled, "Unknown or disabled mailbox owner"); }
    if (mail.owner.length) { if (pg !is null) pg.withLock(&checkOwner); else checkOwner(); }
    auto router = new URLRouter;
    registerWebRoutes(router, WebServices(wiki, auth, admin, fileService, parseLang(cfg.defaultLanguage), cfg.projectsOrigin, mail));

    auto settings = new HTTPServerSettings;
    settings.port = cfg.port;
    settings.bindAddresses = cfg.bindAddresses;
    settings.sessionStore = new MemorySessionStore;
    settings.sessionOptions = cfg.secureCookies || cfg.tlsCertFile.length
        ? (SessionOption.httpOnly | SessionOption.secure) : SessionOption.httpOnly;
    // Upload-Grenze: größte erlaubte Datei + Reserve für Formularfelder
    settings.maxRequestSize = (cfg.maxUploadMb > 10 ? cfg.maxUploadMb : 10) * 1024 * 1024 + 2 * 1024 * 1024;
    if (cfg.tlsCertFile.length && cfg.tlsKeyFile.length)
    {
        settings.tlsContext = createTLSContext(TLSContextKind.server);
        settings.tlsContext.useCertificateChainFile(cfg.tlsCertFile);
        settings.tlsContext.usePrivateKeyFile(cfg.tlsKeyFile);
    }
    listenHTTP(settings, router);

    logInfo("Neko-Workspace läuft auf Port %s (%s, DB: %s, Dateiablage: %s)", settings.port,
            settings.tlsContext ? "HTTPS" : "HTTP",
            cfg.databaseUrl.length ? "PostgreSQL" : cfg.databasePath, // URL nie loggen (Passwort)
            cfg.storagePath);
    runApplication();
}
