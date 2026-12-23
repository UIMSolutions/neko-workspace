module neko.workspace.ports.services.passwordhasher;

@safe:

/// Getriebener Port: Passwort-Hashing (Implementierung in infrastructure/security).
interface PasswordHasher
{
    string hash(string password);
    bool verify(string password, string stored);
}
