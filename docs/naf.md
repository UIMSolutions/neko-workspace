# Neko-Workspace – Architekturbeschreibung nach NAF v4

Kurzfassung der relevanten NAF-v4-Sichten (NATO Architecture Framework) für Neko-Workspace.

## C1 – Fähigkeiten (Capability Taxonomy)
| Fähigkeit | Teilfähigkeiten |
|---|---|
| Wissen dokumentieren | Spaces, Seitenbaum, Markdown-Editor mit Vorschau, 17 Vorlagen, Makrosprache, Layout |
| Visualisieren | Mermaid-Diagramme, draw.io-Diagramme (Anzeige und Bearbeitung), PDF-Viewer |
| Wissen nachvollziehen | Versionierung, Wiederherstellen, Kommentare, Audit-Log |
| Wissen finden | Volltextsuche, Navigation (linke Seitenleiste), Inhaltsverzeichnis (rechte Seitenleiste), zuletzt geändert |
| Dateien ablegen | persönliche Ablage, Space-Ablage, Ordner, Seitenanhänge, Einbetten in Seiten |
| Zugriff steuern | Anmeldung, globale Rollen & Rechte, Space-Rollen, Seitenberechtigungen, Kontosperre |
| Mehrsprachig bedienen | Oberfläche Deutsch/Englisch |
| Wissen weitergeben | Markdown-, ZIP- und PDF-Export (Druckansicht) |

## L2 – Logisches Szenario / L4 – Logische Aktivitäten
| Akteur | Aktivitäten |
|---|---|
| Leser (anonym oder angemeldet) | öffentliche bzw. freigegebene Spaces lesen, suchen, exportieren |
| Autor | Spaces anlegen (`space.create`), Seiten bearbeiten (Space-Rolle Bearbeiter), Dateien hochladen (`files.upload`) |
| Space-Admin | Mitglieder und Sichtbarkeit verwalten, fremde Dateien der Space-Ablage löschen |
| Benutzerverwaltung | Benutzern Rollen zuweisen, sperren, Passwörter zurücksetzen (`users.manage`) |
| Rollenverwaltung | Zugriffsrollen und deren Rechte pflegen (`roles.manage`) |
| Revision | Audit-Log lesen und als CSV exportieren (`audit.read`) |
| Administrator | alles (`system.admin` oder Superuser) |

## L7 – Logisches Datenmodell
User (n:m) AccessRole (1:n) Permission · Space (1:n) Page (1:n) PageVersion/Comment/Attachment ·
Space (1:n) SpaceTemplate · StoredFile gehört zu genau einer Ablage (User **oder** Space) · AuditEntry (nur anhängend).
Klassendiagramme: [uml.md](uml.md).

## P1/P2 – Ressourcen und Struktur
| Ressource | Ausprägung |
|---|---|
| Anwendungsserver | eine D-Binärdatei (vibe.d 0.10.7), Diet-Layout und Assets eingebettet; Container als Nicht-Root, read-only Root-FS |
| Datenbank | SQLite (eine Replika) oder PostgreSQL ≥ 11 (mehrere Replikas, Advisory Lock beim Start) |
| Dateispeicher | Verzeichnis `NEKO_STORAGE` (PVC; bei mehreren Replikas ReadWriteMany) |
| Clients | Browser; tabler.io und htmx per CDN |

## P4 – Ressourcenfunktionen (Schichten)
| Schicht | Funktion |
|---|---|
| presentation/web | HTTP-Routen, Sitzung, CSRF, Sprache, HTML (tabler.io + htmx), sichere Auslieferung von Dateien |
| application | Use Cases inkl. aller Berechtigungsprüfungen, Audit |
| ports | Schnittstellen zu Datenhaltung, Blob-Speicher, Hashing |
| domain | Entitäten, Regeln (Dateinamen/Ordner), fachliche Fehler |
| persistence | SQLite-, PostgreSQL-, In-Memory- und Dateisystem-Adapter, Schema-Migration |
| infrastructure | Konfiguration (JSON + Umgebung), Passwort-Hashing, Login-Drosselung |

## S – Sicherheitsaspekte (Auszug)
- Sitzungen HttpOnly (+ Secure hinter HTTPS / mit eigenem TLS), neue Session beim Login, CSRF-Token auf allen POSTs.
- Rohes HTML im Markdown gesperrt, Link-/Bild-URLs gefiltert, alle Ausgaben inkl. Attributen maskiert.
- Downloads: nur PNG/JPEG/GIF/WebP inline, sonst Download; `nosniff`, `CSP: sandbox`.
- Rechteausweitung verhindert: Nicht-Administratoren vergeben nur eigene Rechte; letzter Administrator bleibt.
- Audit-Log nur anhängend (DB-Trigger); keine Passwörter, keine Inhalte.
- Pfade der Dateiablage werden nie aus Benutzereingaben gebildet (Schlüssel `f<ID>-<Zeit>`).

## Offene Punkte / Weiterentwicklung
- Sitzungen liegen im Speicher (Neustart = Neuanmeldung; Sticky Sessions bei mehreren Replikas).
- Seitenanhänge liegen weiterhin als BLOB in der Datenbank; Umzug in den BlobStorage wäre ein nächster Schritt.
- Volltextsuche ohne Index (für große Datenmengen: FTS5 bzw. PostgreSQL-Volltext).

## P/C – Externe Ressourcen (Browser)
| Ressource | Zweck | Daten, die das Netz verlassen |
|---|---|---|
| cdn.jsdelivr.net | tabler, htmx, mermaid, PDF.js | keine Inhalte (nur Abruf der Bibliotheken) |
| viewer.diagrams.net | draw.io-Anzeige (Skript) | keine; das Diagramm wird lokal gezeichnet |
| embed.diagrams.net | draw.io-Editor im iframe | das Diagramm geht per postMessage an den Editor im Browser; der Editor-Code kommt vom Fremdserver |
