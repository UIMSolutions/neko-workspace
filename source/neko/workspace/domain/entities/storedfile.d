module neko.workspace.domain.entities.storedfile;

import std.datetime : SysTime;

import neko.workspace.domain.enumerations.filescope;

@safe:

/// Metadaten einer Datei der Dateiablage. Der Inhalt liegt im BlobStorage unter `storageKey`.
struct StoredFile
{
    string id;
    FileScope scope_;
    string owner;      /// Benutzername (FileScope.user) bzw. Space-Key (FileScope.space)
    string folder;     /// virtueller Ordnerpfad, z. B. "projekte/2026"; "" = Wurzel
    string filename;
    string mime;
    long size;
    string uploader;
    SysTime createdAt;
    string storageKey; /// Schlüssel im BlobStorage
}
