module neko.workspace.application.dtos.transfer;

import neko.workspace.domain;

@safe:

struct AttachmentFile
{
    Attachment meta;
    const(ubyte)[] data;
}

struct FileDownload
{
    StoredFile meta;
    const(ubyte)[] data;
}

struct ExportEntry
{
    string path;
    string content;
}

/// Inhalt eines virtuellen Ordners der Dateiablage.
struct FolderListing
{
    string folder;         /// aktueller Ordner ("" = Wurzel)
    string[] subfolders;   /// direkte Unterordner (nur Namen)
    StoredFile[] files;    /// Dateien direkt in diesem Ordner
    long usage;            /// Belegung der gesamten Ablage in Byte
}

/// Benutzer für die Verwaltung (ohne Passwort-Hash).
struct UserSummary
{
    string name;
    string displayName;
    bool admin;
    bool disabled;
    string[] roles;
}
