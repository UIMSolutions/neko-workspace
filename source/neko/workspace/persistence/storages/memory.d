module neko.workspace.persistence.storages.memory;

import neko.workspace.ports.storages.blobstorage;

@safe:

/// Flüchtiger BlobStorage (Tests, Demo-Betrieb).
final class MemoryBlobStorage : BlobStorage
{
    private immutable(ubyte)[][string] data;

    override void put(string key, const(ubyte)[] d) { data[key] = d.idup; }
    override const(ubyte)[] get(string key)
    {
        if (auto p = key in data)
            return *p;
        throw new Exception("Inhalt nicht gefunden");
    }
    override bool exists(string key) { return (key in data) !is null; }
    override void remove(string key) { data.remove(key); }
}
