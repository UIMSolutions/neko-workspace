module neko.workspace.infrastructure.mail;

import std.json : parseJSON;
import std.exception : enforce;
import std.datetime : SysTime;
import std.datetime.timezone : UTC;

struct MailFolders
{
    string owner, captured;
    long[4] counts = -1;

    bool visible(string name) const @safe { return owner.length && owner == name; }
}

MailFolders parseFolders(string instance, string raw)
{
    if (!raw.length) return MailFolders.init;
    enforce(instance.length && raw.length <= 4096, "Invalid mail configuration");
    auto doc = parseJSON(raw);
    enforce(doc["version"].integer == 1 && doc["instance"].str == instance, "Wrong mail instance");
    MailFolders result;
    result.owner = doc["owner"].str;
    enforce(result.owner.length && result.owner.length <= 128);
    auto seconds = doc["captured"].integer;
    enforce(seconds > 0 && seconds <= 253402300799L);
    result.captured = SysTime.fromUnixTime(seconds, UTC()).toISOExtString();
    foreach (i, key; ["inbox", "sent", "drafts", "trash"])
    {
        if (i && key !in doc.object) continue;
        auto count = doc[key].integer;
        enforce(count >= 0);
        result.counts[i] = count;
    }
    return result;
}

unittest
{
    import std.exception : assertThrown;
    enum raw = `{"version":1,"instance":"lab","owner":"alice","captured":1700000000,"inbox":3,"sent":0}`;
    auto box = parseFolders("lab", raw);
    assert(box.visible("alice") && !box.visible("") && !box.visible("bob"));
    assert(box.counts == [3,0,-1,-1]);
    assertThrown!Exception(parseFolders("other", raw));
    assertThrown!Exception(parseFolders("", raw));
    assert(!parseFolders("", "").visible(""));
}
