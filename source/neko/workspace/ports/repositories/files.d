module neko.workspace.ports.repositories.files;

import neko.workspace.domain;

@safe:

/// Metadaten der Dateiablage (Inhalt: siehe BlobStorage).
interface FileRepository
{
    string nextId();
    /// Alle Dateien einer Ablage, nach Ordner und Dateiname sortiert.
    StoredFile[] list(FileScope scope_, string owner);
    bool exists(string id);
    StoredFile get(string id);
    void save(StoredFile f);
    void remove(string id);
    /// Summe der Dateigrößen einer Ablage in Byte.
    long usage(FileScope scope_, string owner);
}
