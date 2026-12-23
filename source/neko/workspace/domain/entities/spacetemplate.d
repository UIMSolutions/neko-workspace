module neko.workspace.domain.entities.spacetemplate;

import std.datetime : SysTime;

@safe:

/// Eigene Seitenvorlage eines Spaces. Platzhalter: {{datum}}, {{autor}}.
struct SpaceTemplate
{
    string id;
    string spaceKey;
    string name;
    string description;
    string title;
    string body; /// Markdown
    string author;
    SysTime createdAt;
}
