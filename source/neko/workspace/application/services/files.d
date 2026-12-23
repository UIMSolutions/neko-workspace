/// Dateiablage: persönliche Ablagen und gemeinsame Space-Ablagen mit virtuellen Ordnern.
module neko.workspace.application.services.files;

import std.algorithm : canFind, filter, sort, startsWith, uniq;
import std.array : array, split;
import std.conv : to;
import std.datetime : Clock;
import std.path : extension, stripExtension;
import std.string : strip;

import neko.workspace.application.dtos;
import neko.workspace.application.services.audit;
import neko.workspace.application.services.wiki;
import neko.workspace.domain;
import neko.workspace.ports;

@safe:

class FileService
{
    private WikiService wiki;
    private FileRepository files;
    private BlobStorage blobs;
    private AuditLog auditLog;
    private long maxBytes;
    private long quotaBytes;

    /// maxBytes: Höchstgröße je Datei; quotaBytes: Höchstbelegung je Ablage (0 = unbegrenzt).
    this(WikiService wiki, FileRepository files, BlobStorage blobs, AuditLog auditLog,
         long maxBytes = 50L * 1024 * 1024, long quotaBytes = 0)
    {
        this.wiki = wiki;
        this.files = files;
        this.blobs = blobs;
        this.auditLog = auditLog;
        this.maxBytes = maxBytes;
        this.quotaBytes = quotaBytes;
    }

    @property long maxFileBytes() const { return maxBytes; }

    private static string spaceOf(StoredFile f) { return f.scope_ == FileScope.space ? f.owner : ""; }

    // ---- Berechtigungen ------------------------------------------------
    private void requireRead(Principal who, FileScope sc, string owner)
    {
        if (sc == FileScope.space)
        {
            wiki.requireRole(owner, who, Role.viewer);
            return;
        }
        if (who.anonymous)
            throw new UnauthorizedException();
        if (who.name != owner && !who.admin)
            throw new ForbiddenException("Persönliche Dateien sind nur für ihren Besitzer sichtbar");
    }

    private void requireUpload(Principal who, FileScope sc, string owner)
    {
        if (who.anonymous)
            throw new UnauthorizedException();
        if (!who.can(Permission.fileUpload))
            throw new ForbiddenException("Fehlendes Recht: {0}", key(Permission.fileUpload));
        if (sc == FileScope.space)
            wiki.requireRole(owner, who, Role.editor);
        else if (who.name != owner)
            throw new ForbiddenException("Persönliche Dateien sind nur für ihren Besitzer sichtbar");
    }

    /// Löschen/Umbenennen: eigene Dateien; in Spaces zusätzlich Space-Admins und Inhaber von files.manage.
    private void requireModify(Principal who, StoredFile f)
    {
        if (who.anonymous)
            throw new UnauthorizedException();
        if (f.scope_ == FileScope.user)
        {
            if (who.name != f.owner && !who.admin)
                throw new ForbiddenException("Persönliche Dateien sind nur für ihren Besitzer sichtbar");
            return;
        }
        auto sp = wiki.requireRole(f.owner, who, Role.editor);
        if (f.uploader != who.name && !who.can(Permission.fileManage) && wiki.roleOf(sp, who) < Role.admin)
            throw new ForbiddenException("Nur der Hochladende, Space-Admins oder Inhaber des Rechts files.manage dürfen diese Datei ändern");
    }

    bool canUpload(Principal who, FileScope sc, string owner)
    {
        try
            requireUpload(who, sc, owner);
        catch (WikiException)
            return false;
        return true;
    }

    bool canModify(Principal who, StoredFile f)
    {
        try
            requireModify(who, f);
        catch (WikiException)
            return false;
        return true;
    }

    // ---- Lesen ---------------------------------------------------------
    /// Inhalt eines Ordners (Unterordner + Dateien) einer Ablage.
    FolderListing browse(Principal who, FileScope sc, string owner, string folder)
    {
        requireRead(who, sc, owner);
        string f;
        requireThat(normalizeFolder(folder, f), "Ungültiger Ordnername");
        FolderListing r;
        r.folder = f;
        r.usage = files.usage(sc, owner);
        string[] subs;
        foreach (x; files.list(sc, owner))
        {
            if (x.folder == f)
                r.files ~= x;
            else if (f.length == 0 || x.folder.startsWith(f ~ "/"))
            {
                auto rest = f.length ? x.folder[f.length + 1 .. $] : x.folder;
                subs ~= rest.split("/")[0];
            }
        }
        r.subfolders = subs.sort.uniq.array;
        return r;
    }

    /// Alle Dateien einer Ablage (z. B. für Makros).
    StoredFile[] listAll(Principal who, FileScope sc, string owner)
    {
        requireRead(who, sc, owner);
        return files.list(sc, owner);
    }

    StoredFile get(Principal who, string id)
    {
        if (!files.exists(id))
            throw new NotFoundException("Datei nicht gefunden");
        auto f = files.get(id);
        requireRead(who, f.scope_, f.owner);
        return f;
    }

    FileDownload download(Principal who, string id)
    {
        auto f = get(who, id);
        return FileDownload(f, blobs.get(f.storageKey));
    }

    // ---- Schreiben -----------------------------------------------------
    StoredFile upload(Principal who, FileScope sc, string owner, string folder, string filename, string mime,
                      const(ubyte)[] data)
    {
        requireUpload(who, sc, owner);
        requireThat(data.length > 0, "Datei ist leer");
        requireThat(data.length <= maxBytes, "Datei ist größer als {0} MB", (maxBytes / (1024 * 1024)).to!string);
        if (quotaBytes > 0)
            requireThat(files.usage(sc, owner) + cast(long) data.length <= quotaBytes,
                        "Speicherkontingent der Ablage erschöpft ({0} MB)", (quotaBytes / (1024 * 1024)).to!string);
        string f;
        requireThat(normalizeFolder(folder, f), "Ungültiger Ordnername");
        auto name = sanitizeFilename(filename);
        requireThat(name.length > 0, "Ungültiger Dateiname");
        name = uniqueName(sc, owner, f, name, "");

        auto id = files.nextId();
        auto sf = StoredFile(id, sc, owner, f, name, mime.strip.length ? mime.strip : "application/octet-stream",
                             cast(long) data.length, who.name, Clock.currTime,
                             "f" ~ id ~ "-" ~ Clock.currStdTime.to!string);
        blobs.put(sf.storageKey, data);
        try
            files.save(sf);
        catch (Exception e)
        {
            blobs.remove(sf.storageKey); // keine verwaisten Inhalte
            throw e;
        }
        writeAudit(auditLog, who.name, "file.upload", spaceOf(sf), id, (f.length ? f ~ "/" : "") ~ name);
        return sf;
    }

    /// Umbenennen und/oder in einen anderen Ordner derselben Ablage verschieben.
    StoredFile rename(Principal who, string id, string folder, string filename)
    {
        auto sf = get(who, id);
        requireModify(who, sf);
        string f;
        requireThat(normalizeFolder(folder, f), "Ungültiger Ordnername");
        auto name = sanitizeFilename(filename);
        requireThat(name.length > 0, "Ungültiger Dateiname");
        if (f == sf.folder && name == sf.filename)
            return sf;
        name = uniqueName(sf.scope_, sf.owner, f, name, sf.id);
        auto old = (sf.folder.length ? sf.folder ~ "/" : "") ~ sf.filename;
        sf.folder = f;
        sf.filename = name;
        files.save(sf);
        writeAudit(auditLog, who.name, "file.rename", spaceOf(sf), id, old ~ " -> " ~ (f.length ? f ~ "/" : "") ~ name);
        return sf;
    }

    /// Ersetzt den Inhalt einer Datei (z. B. Speichern aus dem draw.io-Editor). Gleiche Rechte wie Umbenennen.
    StoredFile replaceContent(Principal who, string id, const(ubyte)[] data)
    {
        auto sf = get(who, id);
        requireModify(who, sf);
        requireThat(data.length > 0, "Datei ist leer");
        requireThat(data.length <= maxBytes, "Datei ist größer als {0} MB", (maxBytes / (1024 * 1024)).to!string);
        if (quotaBytes > 0)
            requireThat(files.usage(sf.scope_, sf.owner) - sf.size + cast(long) data.length <= quotaBytes,
                        "Speicherkontingent der Ablage erschöpft ({0} MB)", (quotaBytes / (1024 * 1024)).to!string);
        blobs.put(sf.storageKey, data); // atomar (Temp-Datei + Umbenennen)
        sf.size = cast(long) data.length;
        files.save(sf);
        writeAudit(auditLog, who.name, "file.update", spaceOf(sf), id, sf.filename);
        return sf;
    }

    void remove(Principal who, string id)
    {
        auto sf = get(who, id);
        requireModify(who, sf);
        files.remove(id);
        if (blobs.exists(sf.storageKey))
            blobs.remove(sf.storageKey);
        writeAudit(auditLog, who.name, "file.delete", spaceOf(sf), id, sf.filename);
    }

    /// "a.txt" -> "a (2).txt", falls der Name im Ordner schon vergeben ist.
    private string uniqueName(FileScope sc, string owner, string folder, string name, string ignoreId)
    {
        auto taken = files.list(sc, owner).filter!(x => x.folder == folder && x.id != ignoreId);
        bool used(string n) { return taken.save.canFind!(x => x.filename == n); }
        if (!used(name))
            return name;
        auto ext = extension(name);
        auto stem = stripExtension(name);
        foreach (i; 2 .. 1000)
        {
            auto candidate = stem ~ " (" ~ i.to!string ~ ")" ~ ext;
            if (!used(candidate))
                return candidate;
        }
        throw new DomainException("Ungültiger Dateiname");
    }
}
