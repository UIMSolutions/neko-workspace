module neko.workspace.domain.entities.user;

@safe:

struct User
{
    string name;
    string displayName;
    string passwordHash;
    bool admin;      /// Superuser (der erste registrierte Benutzer); unabhängig von Rollen
    string[] roles;  /// IDs der zugewiesenen Zugriffsrollen (AccessRole.id)
    bool disabled;   /// gesperrt: Anmeldung nicht möglich, bestehende Sessions verlieren ihre Rechte
}
