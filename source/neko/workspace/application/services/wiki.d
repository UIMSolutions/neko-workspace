module neko.workspace.application.services.wiki;

import std.algorithm : all, canFind, filter, sort;
import std.array : array, empty, join;
import std.ascii : isAscAlnum = isAlphaNum;
import std.conv : to;
import std.datetime : Clock;
import std.range : take;
import std.string : strip;
import std.uni : toLower, toUpper;

import neko.workspace.application.dtos;
import neko.workspace.application.services.audit;
import neko.workspace.domain;
import neko.workspace.ports;

enum maxAttachmentBytes = 10 * 1024 * 1024;

@safe:

// ======================================================================
class WikiService
{
    private SpaceRepository spaces;
    private PageRepository pages;
    private UserRepository users;
    private AttachmentRepository attachments;
    private TemplateRepository templates;
    private AuditLog auditLog;

    this(SpaceRepository spaces, PageRepository pages, UserRepository users, AttachmentRepository attachments,
         TemplateRepository templates, AuditLog auditLog = null)
    {
        this.auditLog = auditLog;
        this.spaces = spaces;
        this.pages = pages;
        this.users = users;
        this.attachments = attachments;
        this.templates = templates;
    }

    // ---- Audit ----------------------------------------------------------
    private void record(Principal who, string action, string spaceKey, string target, string details = "")
    {
        writeAudit(auditLog, who.name, action, spaceKey, target, details);
    }

    void recordAccessDenied(Principal who, string path) { record(who, "access.denied", "", path); }

    /// Nur globale Administratoren.
    AuditEntry[] readAudit(Principal who, AuditFilter f, size_t limit = 500)
    {
        if (who.anonymous)
            throw new UnauthorizedException();
        if (!who.can(Permission.auditRead))
            throw new ForbiddenException("Fehlendes Recht: {0}", key(Permission.auditRead));
        return auditLog is null ? null : auditLog.search(f, limit);
    }

    // ---- Berechtigungen -----------------------------------------------
    Role roleOf(Space s, Principal who)
    {
        if (who.admin)
            return Role.admin;
        Role r = s.publicRead ? Role.viewer : Role.none;
        if (!who.anonymous)
            if (auto m = who.name in s.members)
                if (*m > r)
                    r = *m;
        return r;
    }

    /// Lädt den Space und prüft die Mindestrolle.
    Space requireRole(string key, Principal who, Role min)
    {
        if (!spaces.exists(key))
            throw new NotFoundException("Space '{0}' nicht gefunden", key);
        auto s = spaces.get(key);
        if (roleOf(s, who) < min)
        {
            if (who.anonymous)
                throw new UnauthorizedException();
            throw new ForbiddenException("Keine Berechtigung für Space {0}", key);
        }
        return s;
    }

    // ---- Spaces -------------------------------------------------------
    Space[] listSpaces(Principal who)
    {
        return spaces.all().filter!(s => roleOf(s, who) >= Role.viewer).array;
    }

    Space getSpace(string key, Principal who) { return requireRole(key, who, Role.viewer); }

    Space createSpace(Principal who, string key, string name, string description, bool publicRead)
    {
        if (who.anonymous)
            throw new UnauthorizedException();
        if (!who.can(Permission.spaceCreate))
            throw new ForbiddenException("Fehlendes Recht: {0}", neko.workspace.domain.enumerations.permission.key(Permission.spaceCreate));
        key = toUpper(key.strip);
        name = name.strip;
        requireThat(key.length >= 2 && key.length <= 10 && key.all!(c => isAscAlnum(c)),
                    "Space-Key: 2–10 Buchstaben/Ziffern");
        requireThat(!name.empty, "Name darf nicht leer sein");
        requireThat(!spaces.exists(key), "Space-Key existiert bereits");
        auto s = Space(key, name, description.strip, publicRead);
        if (users.exists(who.name))
            s.members[who.name] = Role.admin;
        spaces.save(s);
        record(who, "space.create", key, key, publicRead ? "öffentlich" : "privat");
        return s;
    }

    void setMember(Principal who, string key, string username, Role role)
    {
        auto s = requireRole(key, who, Role.admin);
        username = toLower(username.strip);
        requireThat(users.exists(username), "Benutzer '{0}' existiert nicht", username);
        if (role == Role.none)
            s.members.remove(username);
        else
            s.members[username] = role;
        if (!who.admin)
            requireThat(s.members.byValue.canFind(Role.admin), "Mindestens ein Space-Admin ist nötig");
        spaces.save(s);
        record(who, "space.member", key, username, role.to!string);
    }

    void setPublicRead(Principal who, string key, bool value)
    {
        auto s = requireRole(key, who, Role.admin);
        s.publicRead = value;
        spaces.save(s);
        record(who, "space.visibility", key, key, value ? "öffentlich" : "privat");
    }

    // ---- Pages --------------------------------------------------------
    private Page load(string id)
    {
        if (!pages.exists(id))
            throw new NotFoundException("Seite {0} nicht gefunden", id);
        return pages.get(id);
    }

    Page getPage(string id, Principal who)
    {
        auto p = load(id);
        auto s = requireRole(p.spaceKey, who, Role.viewer);
        requirePageAccess(p, s, who, false);
        return p;
    }

    Page[] pagesOfSpace(string key, Principal who)
    {
        auto s = requireRole(key, who, Role.viewer);
        return visible(pages.bySpace(key), s, who);
    }

    Page[] children(string id, Principal who)
    {
        auto p = getPage(id, who);
        auto s = spaces.get(p.spaceKey);
        return visible(pages.bySpace(p.spaceKey), s, who).filter!(c => c.parentId == id).array;
    }

    // ---- Seitenberechtigungen -------------------------------------------
    // Effektiv gilt: Space-Rolle UND alle Einschränkungen der Seite und ihrer Vorfahren.
    // Space-Admins und globale Admins sind von Seiteneinschränkungen ausgenommen (keine Aussperrung).
    private bool bypass(Space s, Principal who) { return roleOf(s, who) >= Role.admin; }

    private bool chainAllows(Page[string] byId, Page p, Principal who, bool forEdit)
    {
        Page cur = p;
        int guard = 0;
        while (true)
        {
            auto list = forEdit ? cur.restrictions.editUsers : cur.restrictions.viewUsers;
            if (list.length && (who.anonymous || !list.canFind(who.name)))
                return false;
            if (!cur.parentId.length || guard++ > 100)
                break;
            auto par = cur.parentId in byId;
            if (par is null)
                break;
            cur = *par;
        }
        return true;
    }

    private void requirePageAccess(Page p, Space s, Principal who, bool forEdit)
    {
        if (bypass(s, who))
            return;
        Page[string] byId;
        foreach (x; pages.bySpace(p.spaceKey))
            byId[x.id] = x;
        byId[p.id] = p; // aktueller Stand
        if (chainAllows(byId, p, who, false) && (!forEdit || chainAllows(byId, p, who, true)))
            return;
        if (who.anonymous)
            throw new UnauthorizedException();
        throw new ForbiddenException(forEdit
            ? "Diese Seite darf nur von bestimmten Benutzern bearbeitet werden"
            : "Diese Seite ist auf bestimmte Benutzer beschränkt");
    }

    private Page[] visible(Page[] list, Space s, Principal who)
    {
        if (bypass(s, who))
            return list;
        Page[string] byId;
        foreach (p; list)
            byId[p.id] = p;
        return list.filter!(p => chainAllows(byId, p, who, false)).array;
    }

    /// Lädt die Seite und verlangt Bearbeitungsrecht (Space-Rolle + Seitenbeschränkungen).
    private Page loadEditable(string id, Principal who)
    {
        auto p = load(id);
        auto s = requireRole(p.spaceKey, who, Role.editor);
        requirePageAccess(p, s, who, true);
        return p;
    }

    void requireEditPage(Page p, Principal who)
    {
        auto s = requireRole(p.spaceKey, who, Role.editor);
        requirePageAccess(p, s, who, true);
    }

    bool canEditPage(Page p, Principal who)
    {
        try
            requireEditPage(p, who);
        catch (ForbiddenException)
            return false;
        catch (UnauthorizedException)
            return false;
        return true;
    }

    Page setRestrictions(Principal who, string id, string[] viewUsers, string[] editUsers)
    {
        auto p = loadEditable(id, who);
        auto s = spaces.get(p.spaceKey);
        auto v = normalizeUsers(viewUsers);
        auto ed = normalizeUsers(editUsers);
        if (!bypass(s, who)) // sich selbst nicht aussperren
        {
            if (v.length && !v.canFind(who.name))
                v ~= who.name;
            if (ed.length && !ed.canFind(who.name))
                ed ~= who.name;
        }
        if (v.length)
            foreach (u; ed)
                requireThat(v.canFind(u), "Bearbeiter müssen auch zu den Leseberechtigten gehören: {0}", u);
        p.restrictions = PageRestrictions(v, ed);
        pages.save(p);
        record(who, "page.restrictions", p.spaceKey, id, "lesen: " ~ v.join(",") ~ " | bearbeiten: " ~ ed.join(","));
        return p;
    }

    private string[] normalizeUsers(string[] raw)
    {
        string[] r;
        foreach (u; raw)
        {
            auto n = toLower(u.strip);
            if (n.empty || r.canFind(n))
                continue;
            requireThat(users.exists(n), "Benutzer '{0}' existiert nicht", n);
            r ~= n;
        }
        requireThat(r.length <= 50, "Höchstens 50 Benutzer pro Liste");
        return r;
    }

    Page[] ancestors(string id, Principal who)
    {
        Page[] chain;
        auto cur = getPage(id, who);
        while (cur.parentId.length)
        {
            cur = getPage(cur.parentId, who);
            chain = cur ~ chain;
        }
        return chain;
    }

    Page createPage(Principal who, string spaceKey, string parentId, string title, string body_)
    {
        requireRole(spaceKey, who, Role.editor);
        title = title.strip;
        requireThat(!title.empty, "Titel darf nicht leer sein");
        if (parentId.length)
        {
            requireThat(pages.exists(parentId) && pages.get(parentId).spaceKey == spaceKey,
                        "Ungültige Elternseite");
            requirePageAccess(pages.get(parentId), spaces.get(spaceKey), who, true);
        }
        Page p;
        p.id = pages.nextId();
        p.spaceKey = spaceKey;
        p.parentId = parentId;
        p.versions = [PageVersion(1, title, body_, who.name, "Erstellt", Clock.currTime)];
        pages.save(p);
        record(who, "page.create", p.spaceKey, p.id, title);
        return p;
    }

    Page updatePage(Principal who, string id, string title, string body_, string note)
    {
        auto p = loadEditable(id, who);
        title = title.strip;
        requireThat(!title.empty, "Titel darf nicht leer sein");
        p.versions ~= PageVersion(cast(int) p.versions.length + 1, title, body_,
                                  who.name, note.strip, Clock.currTime);
        pages.save(p);
        record(who, "page.update", p.spaceKey, id, "Version " ~ p.versions.length.to!string ~ ": " ~ title);
        return p;
    }

    Page restoreVersion(Principal who, string id, int number)
    {
        auto p = loadEditable(id, who);
        requireThat(number >= 1 && number <= p.versions.length, "Version existiert nicht");
        auto v = p.versions[number - 1];
        record(who, "page.restore", p.spaceKey, id, "aus Version " ~ number.to!string);
        return updatePage(who, id, v.title, v.body, "Wiederhergestellt aus Version " ~ number.to!string);
    }

    void deletePage(Principal who, string id)
    {
        auto p = loadEditable(id, who);
        auto kids = pages.bySpace(p.spaceKey).filter!(x => x.parentId == id).array;
        requireThat(kids.empty || !p.restrictions.any,
                    "Seite mit Einschränkungen hat Unterseiten – bitte zuerst die Einschränkungen aufheben");
        foreach (c; kids)
        {
            auto full = pages.get(c.id); // Listen sind unvollständig -> neu laden
            full.parentId = p.parentId;
            pages.save(full);
        }
        pages.remove(id);
        record(who, "page.delete", p.spaceKey, id, p.current.title);
    }

    void addComment(Principal who, string id, string text)
    {
        if (who.anonymous)
            throw new UnauthorizedException();
        auto p = getPage(id, who);
        requireThat(!text.strip.empty, "Kommentar darf nicht leer sein");
        p.comments ~= Comment(who.name, text.strip, Clock.currTime);
        pages.save(p);
        record(who, "comment.add", p.spaceKey, id);
    }

    Page[] search(string q, Principal who)
    {
        auto n = toLower(q.strip);
        if (n.empty)
            return [];
        Page[] result;
        foreach (s; listSpaces(who))
            result ~= visible(pages.bySpace(s.key), s, who).filter!(p => toLower(p.current.title).canFind(n)
                                                      || toLower(p.current.body).canFind(n)).array;
        return result;
    }

    /// Zuletzt geänderte Seiten aller sichtbaren Spaces (neueste zuerst).
    Page[] recentPages(Principal who, size_t limit = 8)
    {
        Page[] all;
        foreach (s; listSpaces(who))
            all ~= visible(pages.bySpace(s.key), s, who);
        all.sort!((a, b) => a.current.createdAt > b.current.createdAt);
        return all.length > limit ? all[0 .. limit] : all;
    }

    // ---- Anhänge ------------------------------------------------------
    Attachment addAttachment(Principal who, string pageId, string filename, string mime, const(ubyte)[] data)
    {
        auto p = loadEditable(pageId, who);
        requireThat(data.length > 0 && data.length <= maxAttachmentBytes, "Datei ist leer oder größer als 10 MB");
        filename = sanitizeFilename(filename);
        requireThat(!filename.empty, "Ungültiger Dateiname");
        mime = mime.strip.length ? mime.strip : "application/octet-stream";
        auto a = Attachment(attachments.nextId(), pageId, filename, mime, cast(long) data.length,
                            who.name, Clock.currTime);
        attachments.save(a, data);
        record(who, "attachment.add", p.spaceKey, a.id, filename ~ " an Seite " ~ pageId);
        return a;
    }

    Attachment[] listAttachments(string pageId, Principal who)
    {
        getPage(pageId, who);
        return attachments.byPage(pageId);
    }

    AttachmentFile downloadAttachment(string id, Principal who)
    {
        if (!attachments.exists(id))
            throw new NotFoundException("Anhang nicht gefunden");
        auto meta = attachments.get(id);
        getPage(meta.pageId, who);
        return AttachmentFile(meta, attachments.content(id));
    }

    void deleteAttachment(Principal who, string id)
    {
        if (!attachments.exists(id))
            throw new NotFoundException("Anhang nicht gefunden");
        auto meta = attachments.get(id);
        auto pg = loadEditable(meta.pageId, who);
        attachments.remove(id);
        record(who, "attachment.delete", pg.spaceKey, id, meta.filename);
        if (pg.layout.coverId == id) // Titelbild entfernt -> Layout zurücksetzen
        {
            pg.layout.coverId = "";
            pages.save(pg);
        }
    }

    // ---- Eigene Vorlagen ----------------------------------------------
    SpaceTemplate[] listTemplates(string spaceKey, Principal who)
    {
        requireRole(spaceKey, who, Role.editor);
        return templates.bySpace(spaceKey);
    }

    SpaceTemplate getTemplate(string id, Principal who)
    {
        if (!templates.exists(id))
            throw new NotFoundException("Vorlage nicht gefunden");
        auto t = templates.get(id);
        requireRole(t.spaceKey, who, Role.editor);
        return t;
    }

    /// Übernimmt Titel und Inhalt der aktuellen Version als Vorlage des Spaces.
    SpaceTemplate saveTemplateFromPage(Principal who, string pageId, string name, string description)
    {
        auto p = loadEditable(pageId, who);
        name = name.strip;
        description = description.strip;
        requireThat(!name.empty && name.length <= 80, "Name der Vorlage: 1–80 Zeichen");
        requireThat(description.length <= 200, "Beschreibung: höchstens 200 Zeichen");
        requireThat(templates.bySpace(p.spaceKey).all!(t => t.name != name), "Eine Vorlage mit diesem Namen existiert bereits");
        auto t = SpaceTemplate(templates.nextId(), p.spaceKey, name, description,
                               p.current.title, p.current.body, who.name, Clock.currTime);
        templates.save(t);
        record(who, "template.create", p.spaceKey, t.id, name);
        return t;
    }

    void deleteTemplate(Principal who, string id)
    {
        auto t = getTemplate(id, who);
        templates.remove(t.id);
        record(who, "template.delete", t.spaceKey, t.id, t.name);
    }

    // ---- Layout -------------------------------------------------------
    Page setLayout(Principal who, string id, PageLayout l)
    {
        auto p = loadEditable(id, who);
        l.icon = l.icon.strip;
        requireThat(l.icon.length <= 16 && l.icon.all!(ch => ch >= 0x20 && ch != 0x7f),
                    "Ungültiges Icon (max. 16 Zeichen)");
        if (l.coverId.length)
        {
            requireThat(attachments.exists(l.coverId), "Titelbild nicht gefunden");
            auto a = attachments.get(l.coverId);
            requireThat(a.pageId == id && isInlineImage(a.mime), "Titelbild muss ein Bild-Anhang dieser Seite sein");
        }
        p.layout = l;
        pages.save(p);
        record(who, "page.layout", p.spaceKey, id);
        return p;
    }

    // ---- Export -------------------------------------------------------
    ExportEntry exportPage(string id, Principal who)
    {
        auto p = getPage(id, who);
        return ExportEntry(sanitizeFilename(p.current.title) ~ ".md", asMarkdown(p));
    }

    /// Alle Seiten eines Spaces als Markdown-Dateien; Pfade spiegeln den Seitenbaum.
    ExportEntry[] exportSpace(string key, Principal who)
    {
        auto sp = requireRole(key, who, Role.viewer);
        auto list = visible(pages.bySpace(key), sp, who);
        Page[string] byId;
        foreach (p; list)
            byId[p.id] = p;
        ExportEntry[] result;
        foreach (p; list)
        {
            string[] segs;
            string cur = p.parentId;
            int guard = 0;
            while (cur.length && guard++ < 100)
            {
                auto par = cur in byId;
                if (par is null)
                    break;
                segs = exportName(*par) ~ segs;
                cur = par.parentId;
            }
            segs ~= exportName(p) ~ ".md";
            result ~= ExportEntry(segs.join("/"), asMarkdown(p));
        }
        record(who, "space.export", key, key, result.length.to!string ~ " Seiten");
        return result;
    }

    private string exportName(Page p) { return sanitizeFilename(p.current.title) ~ "-" ~ p.id; }

    private string asMarkdown(Page p) { return "# " ~ p.current.title ~ "\n\n" ~ p.current.body ~ "\n"; }

    // ---- Beispieldaten ------------------------------------------------
    void seed()
    {
        if (spaces.all().length)
            return;
        auto sys = Principal("system", true);
        createSpace(sys, "DEV", "Entwicklung", "Technische Dokumentation", true);
        auto home = createPage(sys, "DEV", "", "Willkommen",
            "# Willkommen im Wiki\n\nDies ist die Startseite des Spaces **Entwicklung** (öffentlich lesbar).\n\n"
            ~ "* Seiten bilden einen Baum\n* Inhalt wird in *Markdown* geschrieben\n* Jede Änderung erzeugt eine Version\n"
            ~ "* Bilder: Datei anhängen und mit `![](/attachments/ID)` einbetten\n\n"
            ~ ":::info\nPanels, Spalten und Status-Marken findest du in der Formatierungsleiste des Editors.\n:::\n\n"
            ~ "Status: [[green:FERTIG]] [[yellow:IN ARBEIT]]\n");
        auto arch = createPage(sys, "DEV", home.id, "Architektur",
            "## Clean / Hexagonal\n\n```\npresentation/persistence -> application -> ports/domain\n```\n\n"
            ~ "| Schicht | Aufgabe |\n|---|---|\n| domain | Modelle |\n| application | Use Cases, Ports |\n| presentation | Web (tabler.io + htmx) |\n| persistence | SQLite, PostgreSQL, Dateisystem |\n");
        createPage(sys, "DEV", arch.id, "Entscheidungen", "Hier landen ADRs.");
        createSpace(sys, "HR", "Personal", "Interne Richtlinien (nur Mitglieder)", false);
    }
}
