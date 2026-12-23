module neko.workspace.domain.enumerations.filescope;

@safe:

/// Wem gehört eine Datei der Dateiablage?
enum FileScope
{
    user,  /// persönliche Ablage eines Benutzers (owner = Benutzername)
    space, /// gemeinsame Ablage eines Spaces (owner = Space-Key)
}
