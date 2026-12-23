module neko.workspace.ports.storages.blobstorage;

@safe:

/// Getriebener Port für binäre Inhalte (Dateisystem, Speicher, später z. B. S3).
/// Schlüssel bestehen nur aus [a-z0-9-] und werden vom Aufrufer vergeben.
interface BlobStorage
{
    void put(string key, const(ubyte)[] data);
    const(ubyte)[] get(string key);
    bool exists(string key);
    void remove(string key);
}
