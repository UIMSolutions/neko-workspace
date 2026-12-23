/// Mehrsprachigkeit der Weboberfläche (Deutsch/Englisch).
/// Gettext-Stil: der deutsche Text ist der Schlüssel; fehlt eine Übersetzung, erscheint der deutsche Text.
module neko.workspace.presentation.web.i18n;

import std.algorithm : startsWith;
import std.array : split;
import std.string : strip, toLower;

import neko.workspace.domain.exceptions : fillTemplate;
import neko.workspace.presentation.web.i18n_en : englishDictionary;

@safe:

enum Lang { de, en }

string code(Lang l) pure nothrow { return l == Lang.en ? "en" : "de"; }

Lang parseLang(string s, Lang fallback = Lang.de) pure
{
    switch (toLower(s.strip))
    {
    case "de": return Lang.de;
    case "en": return Lang.en;
    default:   return fallback;
    }
}

/// Erste unterstützte Sprache aus "Accept-Language: en-US,en;q=0.9,de;q=0.8".
Lang fromAcceptLanguage(string header, Lang fallback) pure
{
    foreach (part; header.split(","))
    {
        auto tag = toLower(part.split(";")[0].strip);
        if (tag.startsWith("de"))
            return Lang.de;
        if (tag.startsWith("en"))
            return Lang.en;
    }
    return fallback;
}

private __gshared string[string] dictEn;

shared static this() @trusted
{
    dictEn = englishDictionary();
}

/// Übersetzt einen deutschen Text.
string tr(Lang l, string german) @trusted nothrow
{
    if (l == Lang.de)
        return german;
    if (auto p = german in dictEn)
        return *p;
    return german;
}

/// Übersetzt eine Vorlage mit Platzhaltern {0}, {1} … und setzt die Werte ein.
string trf(Lang l, string german, const string[] args...)
{
    return fillTemplate(tr(l, german), args);
}

/// Für Tests und die Vollständigkeitsprüfung.
bool hasTranslation(string german) @trusted nothrow
{
    return (german in dictEn) !is null;
}

unittest
{
    assert(parseLang("EN") == Lang.en && parseLang("fr", Lang.de) == Lang.de);
    assert(fromAcceptLanguage("en-US,en;q=0.9,de;q=0.8", Lang.de) == Lang.en);
    assert(fromAcceptLanguage("fr-FR, de-AT;q=0.5", Lang.en) == Lang.de);
    assert(fromAcceptLanguage("", Lang.en) == Lang.en);
    assert(tr(Lang.de, "Anmelden") == "Anmelden");
    assert(tr(Lang.en, "Anmelden") == "Sign in");
    assert(tr(Lang.en, "unbekannter Text") == "unbekannter Text");
    assert(trf(Lang.en, "Space '{0}' nicht gefunden", "DEV") == "Space 'DEV' not found");
}
