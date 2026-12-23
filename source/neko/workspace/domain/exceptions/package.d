/// Fachliche Fehler. Die Meldung ist eine (deutsche) Vorlage mit Platzhaltern {0}, {1} …;
/// die Präsentationsschicht übersetzt `messageTemplate` und setzt `args` wieder ein.
module neko.workspace.domain.exceptions;

import std.conv : to;
import std.string : replace;

@safe:

string fillTemplate(string tmpl, const string[] args) pure
{
    foreach (i, a; args)
        tmpl = tmpl.replace("{" ~ i.to!string ~ "}", a);
    return tmpl;
}

abstract class WikiException : Exception
{
    string messageTemplate;
    string[] args;

    this(string tmpl, string[] args) pure
    {
        super(fillTemplate(tmpl, args));
        this.messageTemplate = tmpl;
        this.args = args;
    }
}

/// Ungültige Eingabe oder verletzte Geschäftsregel (HTTP 400).
class DomainException : WikiException
{
    this(string tmpl, string[] args...) pure { super(tmpl, args.dup); }
}

/// HTTP 404.
class NotFoundException : WikiException
{
    this(string tmpl, string[] args...) pure { super(tmpl, args.dup); }
}

/// Angemeldet, aber nicht berechtigt (HTTP 403).
class ForbiddenException : WikiException
{
    this(string tmpl, string[] args...) pure { super(tmpl, args.dup); }
}

/// Anmeldung erforderlich (Weiterleitung zum Login).
class UnauthorizedException : WikiException
{
    this() pure { super("Bitte anmelden", null); }
}

unittest
{
    auto e = new NotFoundException("Space '{0}' nicht gefunden", "DEV");
    assert(e.msg == "Space 'DEV' nicht gefunden" && e.messageTemplate == "Space '{0}' nicht gefunden" && e.args == ["DEV"]);
}
