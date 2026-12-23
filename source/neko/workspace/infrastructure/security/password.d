module neko.workspace.infrastructure.security.password;

import std.conv : to;
import std.digest : toHexString, LetterCase;
import std.digest.sha : sha256Of;
import std.stdio : File;
import std.string : split;

import neko.workspace.ports.services.passwordhasher;

@trusted:

ubyte[] randomBytes(size_t n)
{
    auto f = File("/dev/urandom", "rb"); // Linux
    auto buf = new ubyte[n];
    return f.rawRead(buf).dup;
}

string randomHex(size_t n)
{
    return toHexString!(LetterCase.lower)(randomBytes(n)).idup;
}

private ubyte[] fromHex(string s)
{
    ubyte[] r;
    for (size_t i = 0; i + 1 < s.length; i += 2)
        r ~= s[i .. i + 2].to!ubyte(16);
    return r;
}

private ubyte[] derive(string password, const(ubyte)[] salt, int iterations)
{
    auto pw = cast(const(ubyte)[]) password;
    auto h = sha256Of(salt, pw);
    foreach (_; 1 .. iterations)
        h = sha256Of(h[], salt, pw);
    return h[].dup;
}

/// Gesalzenes, iteriertes SHA-256 (ohne Zusatzabhängigkeit).
/// Für Produktion besser bcrypt/argon2 über einen anderen PasswordHasher-Adapter.
final class IteratedSha256Hasher : PasswordHasher
{
    private enum int iterations = 100_000;

    override string hash(string password)
    {
        auto salt = randomBytes(16);
        return "sha256i$" ~ iterations.to!string ~ "$"
            ~ toHexString!(LetterCase.lower)(salt).idup ~ "$"
            ~ toHexString!(LetterCase.lower)(derive(password, salt, iterations)).idup;
    }

    override bool verify(string password, string stored)
    {
        auto parts = stored.split('$');
        if (parts.length != 4 || parts[0] != "sha256i")
            return false;
        try
        {
            auto expected = fromHex(parts[3]);
            auto actual = derive(password, fromHex(parts[2]), parts[1].to!int);
            if (expected.length != actual.length)
                return false;
            ubyte diff = 0;
            foreach (i; 0 .. actual.length)
                diff |= expected[i] ^ actual[i];
            return diff == 0;
        }
        catch (Exception)
            return false;
    }
}
