module neko.workspace.persistence.storages.filesystem;

import std.algorithm : all;
import std.ascii : isDigit, isLower;
import std.file : fileExists = exists, mkdirRecurse, read, removeFile = remove, rename, write;
import std.path : buildPath;

import neko.workspace.ports.storages.blobstorage;

@safe:

/// Legt Inhalte als Dateien unter `root/<2 Zeichen>/<Schlüssel>` ab; Schreiben atomar über eine Temp-Datei.
final class FileSystemBlobStorage : BlobStorage
{
    private string root;

    this(string root)
    {
        this.root = root;
        mkdirRecurse(root);
    }

    private string pathOf(string key)
    {
        if (!(key.length >= 3 && key.length <= 80 && key.all!(c => isLower(c) || isDigit(c) || c == '-')))
            throw new Exception("Ungültiger Speicherschlüssel");
        return buildPath(root, key[$ - 2 .. $], key);
    }

    override void put(string key, const(ubyte)[] data) @trusted
    {
        auto p = pathOf(key);
        mkdirRecurse(buildPath(root, key[$ - 2 .. $]));
        auto tmp = p ~ ".tmp";
        write(tmp, data);
        rename(tmp, p);
    }

    override const(ubyte)[] get(string key) @trusted
    {
        auto p = pathOf(key);
        if (!fileExists(p))
            throw new Exception("Inhalt nicht gefunden");
        return cast(const(ubyte)[]) read(p);
    }

    override bool exists(string key) @trusted { return fileExists(pathOf(key)); }

    override void remove(string key) @trusted
    {
        auto p = pathOf(key);
        if (fileExists(p))
            removeFile(p);
    }
}

unittest
{
    import std.file : rmdirRecurse, tempDir;
    import std.process : thisProcessID;
    import std.conv : to;
    auto dir = buildPath(tempDir(), "neko-workspace-blobs-" ~ thisProcessID.to!string);
    scope (exit) if (fileExists(dir)) () @trusted { rmdirRecurse(dir); }();
    auto st = new FileSystemBlobStorage(dir);
    st.put("f1-123", [1, 2, 3]);
    assert(st.exists("f1-123") && st.get("f1-123") == [1, 2, 3]);
    st.remove("f1-123");
    assert(!st.exists("f1-123"));
    bool threw;
    try st.put("../evil", [1]); catch (Exception) threw = true;
    assert(threw);
}
