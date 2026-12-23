module neko.workspace.infrastructure.security.throttle;

import core.time : Duration, minutes;
import std.datetime : Clock, SysTime;

@safe:

/// Einfache Sperre gegen Passwort-Raten (pro Schlüssel, z. B. Benutzername + IP), nur im Speicher.
final class LoginThrottle
{
    private struct Entry { int failures; SysTime first; SysTime blockedUntil; }
    private Entry[string] entries;
    private int maxFailures;
    private Duration window;

    this(int maxFailures = 5, Duration window = 15.minutes)
    {
        this.maxFailures = maxFailures;
        this.window = window;
    }

    bool blocked(string key)
    {
        auto now = Clock.currTime;
        if (auto e = key in entries)
        {
            if (e.blockedUntil > now)
                return true;
            if (now - e.first > window)
                entries.remove(key);
        }
        return false;
    }

    void failure(string key)
    {
        auto now = Clock.currTime;
        auto e = key in entries;
        if (e is null || now - e.first > window)
        {
            entries[key] = Entry(1, now, SysTime.init);
            return;
        }
        if (++e.failures >= maxFailures)
            e.blockedUntil = now + window;
        if (entries.length > 10_000) // Speicher begrenzen
            entries = null;
    }

    void success(string key) { entries.remove(key); }
}

unittest
{
    auto t = new LoginThrottle(3);
    foreach (_; 0 .. 2)
        t.failure("a");
    assert(!t.blocked("a"));
    t.failure("a");
    assert(t.blocked("a") && !t.blocked("b"));
    t.success("a");
    assert(!t.blocked("a"));
}
