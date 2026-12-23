module neko.workspace.domain.entities.page;

import std.datetime : SysTime;

@safe:

struct Comment
{
    string author;
    string text;
    SysTime createdAt;
}

struct PageVersion
{
    int number;
    string title;
    string body; /// Markdown
    string author;
    string note;
    SysTime createdAt;
}

/// Darstellung einer Seite (nicht versioniert). Nullwerte = Standardlayout.
struct PageLayout
{
    bool fullWidth;    /// volle Breite statt zentrierter Spalte
    bool hideSidebar;  /// linke Seitenleiste (Navigation) zu Beginn eingeklappt
    bool hideToc;      /// rechte Seitenleiste (Inhaltsverzeichnis) zu Beginn eingeklappt
    string icon;       /// Emoji vor dem Titel
    string coverId;    /// Anhang-ID eines Bildes dieser Seite
}

/// Seitenbeschränkung: leere Liste = keine Einschränkung. Wirkt auf die Seite und alle Unterseiten
/// und verengt nur den Zugriff (vergibt keine Space-Rollen).
struct PageRestrictions
{
    string[] viewUsers; /// nur diese dürfen lesen
    string[] editUsers; /// nur diese dürfen bearbeiten

    bool any() const pure nothrow { return viewUsers.length > 0 || editUsers.length > 0; }
}

struct Page
{
    string id;
    string spaceKey;
    string parentId; /// "" = Wurzelseite
    PageVersion[] versions;
    Comment[] comments;
    PageLayout layout;
    PageRestrictions restrictions;

    @property const(PageVersion) current() const
    {
        return versions[$ - 1];
    }
}
