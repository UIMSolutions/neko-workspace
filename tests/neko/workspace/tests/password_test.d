module neko.workspace.tests.password_test;

version (unittest):

import neko.workspace.infrastructure.security.password;

import std.algorithm : all, canFind;
import std.ascii : isHexDigit;


unittest // Hash: gesalzen, verifizierbar, Format
{
    auto h = new IteratedSha256Hasher;
    auto a = h.hash("passwort-123");
    auto b = h.hash("passwort-123");
    assert(a != b);                       // zufälliges Salz
    assert(a.canFind("sha256i$"));
    assert(h.verify("passwort-123", a) && h.verify("passwort-123", b));
    assert(!h.verify("anderes", a));
    assert(!h.verify("passwort-123", ""));              // defekte Einträge
    assert(!h.verify("passwort-123", "sha256i$x$y$z"));
    assert(!h.verify("passwort-123", "md5$1$00$00"));
}

unittest // Zufallswerte
{
    auto r = randomHex(16);
    assert(r.length == 32 && r.all!(c => isHexDigit(c)));
    assert(randomHex(16) != r);
    assert(randomBytes(8).length == 8);
}
