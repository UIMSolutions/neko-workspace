<p align="center"><img src="views/assets/logo.svg" width="96" alt="Neko-Workspace-Logo"></p>

# Neko-Workspace – Confluence-ähnliches Wiki mit vibe.d

Start: `dub run` → http://localhost:8080  (erster registrierter Benutzer = Superuser)

## Projektkalender

`/apps/calendar` und `/apps/calendar/` öffnen nach der Workspace-Anmeldung die Seite
`/calendar`. Sie zeigt im Monatsverlauf Start und Fälligkeit der offenen Aufgaben des
**aktuell in Projects angemeldeten Kontos**. Beide Anmeldungen sind unabhängig.
Bei Bedarf über „In Projects anmelden“ einloggen und den Kalender neu laden.
Auf gemeinsam genutzten Geräten beide Sitzungen abmelden.

Für die Einbettung zwei getrennte HTTPS-Hosts derselben Site verwenden. Die folgenden
Beispielwerte durch die eigenen Adressen ersetzen, jeweils ohne Pfad oder abschließenden Schrägstrich.

| Anwendung | Umgebungsvariable | Beispiel |
|---|---|---|
| Workspace | `NEKO_PROJECTS_ORIGIN` (JSON `projectsOrigin`) | `https://projects.example.org` |
| Projects | `NEKO_WORKSPACE_ORIGIN` (JSON `web.workspaceOrigin`) | `https://workspace.example.org` |

Sitzungscookies auf den jeweiligen Host beschränken und `NEKO_SECURE_COOKIES=true` in Workspace
sowie `NEKO_SECURE_COOKIE=true` in Projects setzen. Den [Projects-Kalender](https://github.com/UIMSolutions/neko-projects#personal-project-calendar)
im Reverse Proxy nur für den konfigurierten Workspace einbetten lassen. Ohne Konfiguration
bleibt das Menü ausgeblendet und der Direktlink zeigt einen Hinweis.

Der Browser lädt die Ansicht direkt von Projects. Workspace speichert keine Aufgaben.
Bei sichtbarer Seite lädt der Kalender alle 60 Sekunden neu. Änderungen der Anmeldung
oder Zuordnung wirken beim nächsten Abruf. Bei ausgeblendeter Seite, Offline-Meldung oder
fehlgeschlagenem Abruf wird die Liste geleert. Die Ansicht benötigt JavaScript.

Für den Integrationstest zuerst die Server mit LDC bauen (`dub build -c application --compiler=ldc2`
in Workspace und `dub build -c server --compiler=ldc2` in Projects). Anschließend
`python3 tests/project_calendar.py` mit Playwright und Chromium ausführen. Die Repos liegen
nebeneinander oder `PROJECTS_ROOT` verweist auf den Projects-Checkout. Der Test simuliert
die HTTPS-Adressen und nutzt zwei lokale Server mit temporären Datenbanken.

## Wiki-Direktlink

`/apps/wiki` und `/apps/wiki/` führen zur bestehenden Space-Übersicht. Die Sichtbarkeit der Spaces richtet sich weiterhin nach den bisherigen Leserechten. Der neue Link übernimmt keine URL-Parameter.

Nach `dub build -c application` prüft `python3 tests/entry_links.py` die Weiterleitung mit einem lokalen Server und einer temporären Datenbank.

## Umbenennung WikiD → Neko-Workspace
- Programm `neko-workspace`, D-Paket `neko.workspace` (Quellen unter `source/neko/workspace/`, Tests unter `tests/neko/workspace/`).
- Umgebungsvariablen heißen jetzt `NEKO_*` statt `WIKID_*` (z. B. `NEKO_DB`, `NEKO_PORT`, `NEKO_STORAGE`, `NEKO_DATABASE_URL`).
- Standard-Datenbank `neko-workspace.db`. Eine bestehende `wikid.db` umbenennen oder per `NEKO_DB=wikid.db` weiterverwenden.
- Sprach-Cookie `neko_lang`. Die gespeicherte Sprache und der Zustand der Seitenleisten werden einmalig zurückgesetzt.
- Container, Kubernetes-Objekte und Volumes heißen `neko-workspace…`, PostgreSQL-Benutzer und -Datenbank in den Beispielen `neko`.
- Logo: `views/assets/logo.svg` (Favicon, Kopfzeile, Anmeldung) und `views/assets/logo-wordmark.svg` (mit Schriftzug).

## Neu in dieser Version
- **Einklappbare Seitenleisten** links (Navigation: Spaces, Seitenbaum, Dateiablage, Verwaltung) und rechts
  (Kontext: Inhaltsverzeichnis, Seiteninfo, zuletzt geänderte Seiten). Umschalten per Knopf oder Taste `[` / `]`;
  der Zustand wird im Browser gespeichert. Auf schmalen Bildschirmen öffnen sie sich als Overlay.
- **Rollen- und Rechteverwaltung** (`/admin/users`, `/admin/roles`): globale Zugriffsrollen bündeln Rechte
  (`system.admin`, `space.create`, `users.manage`, `roles.manage`, `audit.read`, `files.upload`, `files.manage`) und werden
  Benutzern zugewiesen; Benutzer können gesperrt, Passwörter zurückgesetzt werden. Eingebaute Rollen: *Administrator*,
  *Autor* (Standard für neue Benutzer, `NEKO_DEFAULT_ROLE`), *Leser*. Schutz gegen Rechteausweitung: wer nicht
  Administrator ist, kann nur Rechte vergeben/entziehen, die er selbst hat; der letzte aktive Administrator bleibt erhalten.
  Space-Rollen (Betrachter/Bearbeiter/Space-Admin) und Seitenberechtigungen gelten unverändert zusätzlich.
- **Oberfläche Deutsch und Englisch**: Umschalter DE/EN in der Kopfzeile (Cookie), sonst `Accept-Language`, sonst
  `NEKO_LANG`. Auch Fehlermeldungen der Fachlogik werden übersetzt. Ein Test meldet fehlende Übersetzungen.
- **Dateiablage**: „Meine Dateien“ (`/files`, nur für den Besitzer) und eine gemeinsame Ablage je Space
  (`/spaces/KEY/files`, lesen = Space lesen, hochladen = Bearbeiter mit `files.upload`) mit virtuellen Ordnern,
  Mehrfach-Upload und Drag & Drop, Umbenennen/Verschieben, Löschen (eigene Dateien; fremde mit `files.manage` oder als
  Space-Admin), Größenlimit und optionalem Kontingent. Inhalte liegen im Dateisystem (`NEKO_STORAGE`), Metadaten in der DB.
  Bilder lassen sich mit `![](/files/ID)` in Seiten einbetten.
- **Diagramme und Viewer**:
  - **Mermaid**: ```` ```mermaid ```` Codeblöcke werden im Browser gerendert (Flussdiagramm, Sequenz, Gantt, Kreis …; `securityLevel: strict`).
  - **PDF-Viewer** (PDF.js) mit Blättern, Zoom, Seitenbreite, Vollbild und Download: `::pdf /files/ID [höhe]` oder `::pdf /attachments/ID`.
  - **draw.io**: `::drawio /files/ID` zeigt ein Diagramm in der Seite. In der Dateiablage legt „Neues Diagramm“ eine
    `.drawio`-Datei an, „In draw.io bearbeiten“ öffnet den diagrams.net-Editor eingebettet. Gespeichert wird nur in Neko-Workspace
    (postMessage mit Ursprungsprüfung, CSRF, nur gültiges mxfile-XML, Größe und Kontingent wie beim Upload, Audit `file.update`).
  - Jede Datei und jeder Anhang hat eine Ansicht `/…/ID/view`. Einbettungen akzeptieren nur `/files/ID` und
    `/attachments/ID`; die Rechte prüft der Server bei jedem Abruf.
  - Ohne JavaScript bleibt ein Link. **Externe Quellen im Browser**: cdn.jsdelivr.net (mermaid 11.4.1, pdfjs-dist 4.10.38),
    viewer.diagrams.net (Anzeige) und embed.diagrams.net (Editor). Für Offline-Betrieb diese Dateien selbst hosten und die
    URLs am Anfang von `views/assets/workspace.js` anpassen.
- **12 weitere Seitenvorlagen**: Space-Startseite, Retrospektive, Runbook, Störungsbericht (Post-Mortem), Release Notes,
  Onboarding-Checkliste, User Story, FAQ, Statusbericht, Architekturübersicht (Mermaid + draw.io), Entscheidungsvorlage
  und ein Makro-Dashboard. Viele nutzen Makros und Mermaid als lebendige Beispiele.
- **Makrosprache erweitert** (Tabellen, Zählen, Filtern/Sortieren, Bedingungen, Datumsrechnung, Panels, Einbinden anderer
  Seiten, Einbettungen …), siehe unten. **Beispielseite mit Live-Ergebnis**: `/help/macros` (Menü „Makros & Diagramme“).
- **Konto-Seite** (`/account`): eigene Rechte ansehen, Passwort ändern. **Login-Drosselung** nach 5 Fehlversuchen.

## Behobene Fehler
- Build mit vibe.d 0.10.7 schlug fehl (`MarkdownFlags.disableHTML` heißt jetzt `noInlineHtml`).
- SQLite: leere Listen wurden als `NULL` gebunden → **Seiten ließen sich nicht anlegen/speichern**
  (NOT-NULL-Verletzung), und das Audit-Log zeigte ohne Filter keine Einträge.
- **XSS**: `htmlEscape` maskiert keine Anführungszeichen; Werte in `value="…"`-Attributen (z. B. Seitentitel) konnten
  ausbrechen. Attribute werden jetzt vollständig maskiert.
- Inhaltsverzeichnis/Sprunganker fehlten, weil vibe.d Überschriften inzwischen selbst mit `id` ausgibt.
- Downloads mit Umlauten im Dateinamen: zusätzlich `filename*=UTF-8''…` (RFC 6266).
- Editor-Knöpfe fügten doppelte Backslashes ein. Behoben.
- Nach dem Login führt die Weiterleitung zurück zur ursprünglich aufgerufenen Seite (nur relative Ziele).

## Funktionen
- Spaces mit Seitenbaum, Breadcrumbs, Markdown-Editor mit Live-Vorschau (htmx)
- Versionierung (Verlauf, ansehen, wiederherstellen), Kommentare, Live-Suche
- **SQLite-Persistenz** (d2sqlite3, Datei `neko-workspace.db`, per `NEKO_DB` änderbar; `:memory:` für Tests)
- **Login + Rechte pro Space**: Rollen viewer / editor / admin, Space optional öffentlich lesbar,
  Mitgliederverwaltung, globaler Admin; Sessions (HttpOnly) + CSRF-Token auf allen POSTs
- **Dateianhänge** (max. 10 MB, als BLOB in SQLite); Bilder per `![](/attachments/ID)` einbettbar.
  Nur PNG/JPEG/GIF/WebP werden inline ausgeliefert, alles andere als Download (nosniff + CSP sandbox)

- **Seitenvorlagen** (17 eingebaute, u. a. Besprechungsnotiz, ADR, Runbook, Post-Mortem, Statusbericht) bei „+ Neue Seite“ – `application/services/templates.d`
- **Inhaltsverzeichnis** automatisch aus den Überschriften (Sidebar, mit Sprungankern)
- **Export**: Seite als Markdown (`/pages/ID/export.md`), ganzer Space als ZIP mit Seitenbaum-Ordnern
  (`/spaces/KEY/export.zip`, ohne Anhänge), **PDF** über die Druckansicht (`/pages/ID/print` → „Als PDF speichern“)

- **Seiten gestalten**: Formatierungsleiste im Editor (fett, Überschriften, Listen, Tabellen, Code, Links) und
  Gestaltungselemente in Markdown-Syntax: `:::info|warning|success|danger|note|card`, `:::columns` (Trenner `|||`),
  `:::expand Titel` (aufklappbar) sowie Status-Marken `[[green:FERTIG]]` (green, yellow, red, blue, gray).
  Rohes HTML bleibt gesperrt; Panels nutzen eine feste Whitelist.

- **Seitenlayout** (Menü „Mehr → Layout“, nur für Editoren): volle Breite, linke und/oder rechte Seitenleiste
  zu Beginn einklappen, Emoji-Icon vor dem Titel, Titelbild aus den Bild-Anhängen der Seite. Das Layout ist nicht versioniert;
  bestehende Datenbanken werden beim Start automatisch um die Layout-Spalten erweitert.

- **Eigene Vorlagen pro Space**: auf einer Seite „Als Vorlage“ → erscheint beim Anlegen neuer Seiten neben den
  eingebauten Vorlagen; Verwaltung/Löschen unter `/spaces/KEY/templates`. Platzhalter `{{datum}}` und `{{autor}}`
  (auch in den eingebauten Vorlagen). Vorlagen enthalten Titel und Text, nicht das Seitenlayout.

- **Seitenberechtigungen** (Button „Berechtigungen“, für Editoren der Seite): Lesen und/oder Bearbeiten pro Seite auf
  bestimmte Benutzer beschränken. Gilt für die Seite **und alle Unterseiten** (gestapelt) und verengt nur den Zugriff
  (Space-Rolle UND Seitenbeschränkung). Space-Admins und globale Admins sind ausgenommen; wer eine Einschränkung setzt,
  wird automatisch in die Liste aufgenommen. Eingeschränkte Seiten fehlen im Seitenbaum, in der Suche und im ZIP-Export
  für Nicht-Berechtigte. Eine Seite mit Einschränkungen und Unterseiten lässt sich erst nach dem Aufheben löschen.

## Konfiguration
Reihenfolge: eingebaute Defaults → `config/default.json` (oder Datei aus `NEKO_CONFIG`) → Umgebungsvariablen.

| Variable | JSON | Default | Bedeutung |
|---|---|---|---|
| `NEKO_PORT` | `port` | `8080` | HTTP-Port |
| `NEKO_BIND` | `bindAddresses` | `0.0.0.0` | Bind-Adressen (kommagetrennt) |
| `NEKO_DB` | `database.path` | `neko-workspace.db` | SQLite-Datei; `:memory:` = flüchtig (dann auch Dateiablage im Speicher) |
| `NEKO_DATABASE_URL` | `database.url` | – | PostgreSQL statt SQLite |
| `NEKO_OPEN_REGISTRATION` | `openRegistration` | `1` | `0` = nur der erste Benutzer kann sich registrieren |
| `NEKO_DEFAULT_ROLE` | `defaultRole` | `author` | Zugriffsrolle neuer Benutzer |
| `NEKO_LANG` | `defaultLanguage` | `de` | Standardsprache `de` oder `en` |
| `NEKO_STORAGE` | `storage.path` | `data/files` | Verzeichnis der Dateiablage |
| `NEKO_MAX_UPLOAD_MB` | `storage.maxUploadMb` | `50` | Höchstgröße je Datei der Dateiablage (Anhänge: 10 MB) |
| `NEKO_QUOTA_MB` | `storage.quotaMb` | `0` | Kontingent je Ablage, `0` = unbegrenzt |
| `NEKO_SECURE_COOKIES` | `secureCookies` | `0` | Cookie-Flag „Secure“ (hinter HTTPS-Proxy) |
| `NEKO_TLS_CERT` / `NEKO_TLS_KEY` | `tls.certFile` / `tls.keyFile` | – | HTTPS direkt im Server (setzt „Secure“ automatisch) |
| `NEKO_LOG_LEVEL` | `logLevel` | `info` | `debug`, `info`, `warn` |
| `NEKO_CONFIG` | – | `config/default.json` | Pfad der JSON-Konfiguration |

## Architektur (Clean / Hexagonal)
```
source/app.d                         Composition Root (Konfiguration, Verdrahtung, Serverstart)
source/neko/workspace/
  domain/         entities, types, enumerations (Role, Permission, FileScope), services (Dateinamen), exceptions
  ports/          repositories (Space, Page, User, Role, Attachment, Template, File, Audit),
                  storages (BlobStorage), services (PasswordHasher)
  application/    services = Use Cases (WikiService, AuthService, AdminService, FileService, Makros, Vorlagen), dtos
  infrastructure/ configuration (AppConfig), security (Passwort-Hashing, Login-Drosselung)
  persistence/    repositories (SQLite, PostgreSQL, In-Memory), storages (DB-Verbindungen, Dateisystem, Speicher),
                  mappers, records (Schemata)
  presentation/web/  Controller (Wiki, Dateien, Verwaltung, Konto), i18n (de/en), Markdown-Renderer, Hilfen
views/            Diet-Layout (layout.dt) mit Seitenleisten, assets/workspace.css + workspace.js (in die Binärdatei eingebettet)
config/           default.json
tests/            Unit- und Integrationstests (dub test)
docs/             naf.md (NAF-v4-Beschreibung), uml.md (Klassen-/Komponentendiagramme)
```
Abhängigkeiten zeigen nur nach innen: presentation/persistence/infrastructure → application → ports → domain.
Details und Diagramme: [docs/uml.md](docs/uml.md), Architekturbeschreibung: [docs/naf.md](docs/naf.md).

## Hinweise für Produktion
- Hinter HTTPS betreiben und `SessionOption.secure` setzen; Sessions liegen im Speicher (gehen beim Neustart verloren).
- Login-Drosselung nur im Speicher je Prozess (5 Fehlversuche/15 min je Benutzer+IP); zusätzlich am Reverse Proxy begrenzen.
- Die Oberfläche lädt tabler.io und htmx von CDNs (jsdelivr, unpkg).
- Passwort-Hashing nutzt /dev/urandom (Linux).

## Tests
`dub test` führt alle Unit-Tests aus (Coverage: `dub test --coverage`):

| Datei | Prüft |
|---|---|
| `tests/.../services_test.d` | Anwendungsschicht mit In-Memory-Repositories: Registrierung/Login, Space-Rollen & Sichtbarkeit, Seiten, Versionen, Kommentare, Suche, Anhänge, Layout, Vorlagen, Export |
| `tests/.../admin_test.d` | Rollen & Rechte: eingebaute Rollen, Wirkung der Rechte, Sperren, Schutz gegen Rechteausweitung, letzter Administrator |
| `tests/.../files_test.d` | Dateiablage: Sichtbarkeit, Upload-/Löschrechte, Ordner, eindeutige Namen, Limits, Kontingent |
| `tests/.../sqlite_test.d` | SQLite-Adapter gegen `:memory:`, Migration alter Datenbanken, Rollen/Dateien, Ende-zu-Ende mit echtem Hasher |
| `tests/.../i18n_test.d` | jede Oberflächen- und Fehlermeldung hat eine englische Übersetzung |
| `tests/.../password_test.d`, `macros_test.d`, `postgres_test.d` | Hashing, Makrosprache, PostgreSQL (nur mit `NEKO_TEST_PG_URL`) |
| `unittest`-Blöcke in `source/` | Markdown-Erweiterungen, XSS-Schutz, Inhaltsverzeichnis, Hilfsfunktionen, Konfiguration, Rechte, Dateisystem-Speicher |

Die Testmodule liegen unter `tests/` und gehen nicht in den Release-Build ein.

## Container & Kubernetes
```bash
# lokal
docker compose up --build            # oder: docker build -t neko-workspace . && docker run -p 8080:8080 -v neko-workspace-data:/data neko-workspace
docker build --build-arg RUN_TESTS=1 -t neko-workspace .   # Unit-Tests im Build ausführen

# Kubernetes (Image vorher in deine Registry pushen, Namen in k8s/kustomization.yaml anpassen)
kubectl apply -k k8s/
```
- `Dockerfile`: Multi-Stage (LDC-Build, schlankes Ubuntu-Laufzeit-Image), läuft als Benutzer 10001, Daten unter `/data`.
  Podman funktioniert identisch (`podman build`, `podman play kube` bzw. `podman run`).
- `k8s/`: ConfigMap, PVC (5 Gi, enthält Datenbank und Dateiablage), Deployment (Recreate, readOnlyRootFilesystem, Probes auf `/healthz`), Service, Ingress (nginx, 52 MB Body-Limit), Kustomization.
- Weitere Umgebungsvariablen: `NEKO_PORT` (8080), `NEKO_SECURE_COOKIES=1` (Cookie-Flag „Secure“ hinter HTTPS).
- **Genau 1 Replika:** SQLite erlaubt nur einen Schreiber und Sessions liegen im Speicher. Horizontales Skalieren bräuchte
  einen DB-Server-Adapter (Postgres) und einen geteilten Session-Store.
- Sicherung: Volume-Snapshots des PVC oder die Datei `/data/neko-workspace.db` kopieren (`kubectl cp`), am besten bei laufender Last per SQLite-Backup.
- Ingress-Host `wiki.example.org` und `neko-workspace-tls`-Secret (z. B. cert-manager) anpassen.

## PostgreSQL
Ist `NEKO_DATABASE_URL` gesetzt (z. B. `postgresql://neko:PASSWORT@db:5432/neko?sslmode=require`), nutzt Neko-Workspace PostgreSQL
(ab Version 11), sonst SQLite. Schema wird beim Start angelegt. Build braucht `libpq-dev`, Laufzeit `libpq5` (auch für SQLite-Betrieb).

```bash
docker compose -f docker-compose.yml -f docker-compose.postgres.yml up --build   # lokal
# Kubernetes mit 3 Replikas:
kubectl create secret generic neko-workspace-db --from-literal=NEKO_DATABASE_URL='postgresql://...'
kubectl apply -k k8s-postgres/
# Integrationstest (Wegwerf-Datenbank!)
NEKO_TEST_PG_URL='postgresql://...' dub test
```
- Es gibt **keine Datenübernahme** von SQLite nach PostgreSQL.
- **Dateiablage bei mehreren Replikas**: `/data/files` muss geteilt sein; `k8s-postgres/` fordert dafür ein PVC mit
  `ReadWriteMany` an (StorageClass z. B. NFS/CephFS/EFS anpassen).
- Gleichzeitige Seitenänderungen werden erkannt (Fehlermeldung statt stillem Überschreiben). Layout- und
  Berechtigungsänderungen derselben Seite über verschiedene Replikas: die letzte gewinnt.
- Sessions bleiben im Speicher: der Ingress nutzt **Sticky Sessions**; bei Pod-Neustart muss man sich neu anmelden.
- Pro Prozess eine synchrone Verbindung: eine langsame Abfrage blockiert die Replika. Für hohe Last: Connection-Pool.

## Audit-Log
Protokolliert An-/Abmeldungen, Fehlversuche, verweigerte Zugriffe sowie Änderungen an Spaces, Mitgliedern, Seiten,
Berechtigungen, Layout, Kommentaren, Anhängen, Vorlagen und Space-Exporte (keine Passwörter, keine Seiteninhalte;
reines Lesen wird nicht protokolliert). Ansicht und CSV-Export für globale Admins unter `/admin/audit`.
Nur anhängend (DB-Trigger gegen UPDATE/DELETE). Das schützt nicht vor DB-Administratoren und ist nicht transaktional mit der
Änderung selbst; für Revisionssicherheit zusätzlich an ein externes System (SIEM) weiterleiten. Keine automatische Löschfrist.

## Makrosprache
Syntax `{@name schlüssel="wert"}`. Ausgewertet wird beim Anzeigen, mit den Rechten des Lesers. In Codeblöcken passiert nichts.
Viele Beispiele mit Live-Ergebnis unter **`/help/macros`**.

| Makro | Wirkung |
|---|---|
| `{@title}` `{@space}` `{@author}` `{@updated}` `{@version}` `{@user}` | Angaben zur Seite / zum Leser |
| `{@date}` `{@date add="14" format="de"}` | Datum, auch gerechnet; Formate `iso`, `de`, `us`, `long` |
| `{@children}` `{@tree}` `{@recent limit="5"}` `{@attachments}` `{@files}` `{@gallery}` | Listen |
| `{@list in="pages" filter="ADR" sort="-updated" limit="5" dates="yes"}` | gefilterte, sortierte Liste |
| `{@table in="children" columns="title,author,updated"}` | Tabelle; Spalten `title`, `link`, `author`, `updated`, `folder` |
| `{@count in="pages" filter="…"}` | Anzahl |
| `{@status color="green" text="FERTIG"}` `{@upper text="…"}` `{@lower text="…"}` | Status-Marke, Text |
| `{@set name="x" value="…"}` `{@x}` | Variablen; `value="$x"` übernimmt eine Variable |
| `{@if has="children"}…{@else}…{@end}` | Bedingungen; auch `count="pages" min="3"` / `max` / `equals`, `user="yes"`, `var="x" equals\|not\|contains="…"` |
| `{@for in="children" sort="title"}{@item.index}. {@item.link}{@end}` | Schleife über `children`, `pages`, `recent`, `attachments`, `files`, `images`, `values` (`values="a,b,c"`); Felder `item.title/url/link/author/updated/folder/value/index/first/last` |
| `{@panel type="warning" title="…"}…{@end}` | Panel: info, warning, success, danger, note, card, expand |
| `{@mermaid}graph TD; A-->B{@end}` | Mermaid-Diagramm (darin dürfen Makros stehen) |
| `{@pdf src="/files/3" height="500"}` `{@drawio src="/files/4"}` | Einbettungen, wie `::pdf` / `::drawio` |
| `{@include page="Glossar"}` | Seite desselben Space einbinden (Leserechte geprüft, Tiefe 3, keine Selbsteinbindung) |
| `{@define name="n" params="a,b"}…{@a}…{@end}` `{@n a="1" b="2"}` | eigene Makros |

Filter (`in`, `filter`, `folder`, `sort` = `title`, `-title`, `updated`, `-updated`, `author`, `limit`) gelten für `list`, `table`,
`count` und `for` gleichermaßen. Fehler erscheinen als rote Meldung „Makrofehler …“ in der Seite.

Space-weite Makros: `{@define}`-Blöcke auf einer Seite mit dem Titel **Makros**. Diese Seite am besten per
„Berechtigungen“ auf wenige Bearbeiter beschränken, da ihre Definitionen auf anderen Seiten wirken.
Grenzen: Tiefe 8, 5.000 Schritte, 200 kB Ausgabe. Export und Suche arbeiten mit dem unveränderten Quelltext.
Externe Bilder werden nicht mehr geladen (nur Anhänge/eigener Server).

## Postfach mit lokalem Ordnerstand

`/apps/emails` öffnet `/mail`. Die Ansicht zeigt die Gesamtzahl der Nachrichten
je Ordner und den UTC-Zeitpunkt der Erfassung. Sie ist standardmäßig deaktiviert.
Der erste Ausbauschritt unterstützt ein Postfach pro Workspace-Instanz.
Verwende getrennte Instanzen und Datenbanken für unterschiedliche Mandanten.

1. Richte das Konto zuerst in Workspace ein und prüfe seine Identität. Die Zuordnung
   verwendet den exakten Kontonamen. Verwende diesen Namen nicht für andere Personen.
2. Erzeuge außerhalb des Webservers mit dem [Maildir-Adapter](https://github.com/UIMSolutions/neko-services/tree/main/connectivity/maildir)
   einen JSON-Stand. Verwende nur vertrauenswürdige lokale Exporte.
3. Setze `NEKO_MAIL_INSTANCE` auf die eindeutige Instanzkennung und übergib den
   JSON-Stand als `NEKO_MAIL_FOLDERS`. Starte den Server für jede Aktualisierung neu.

Bei abweichender Instanzkennung oder fehlendem bzw. deaktiviertem Konto
bricht der Start ab. Andere Nutzer erhalten auch mit Administratorrechten
keinen Zugriff auf die Ansicht. Nachrichteninhalte, Versand und IMAP sind
nicht enthalten. Für den Integrationstest nach dem Anwendungsbuild mit
benachbartem Checkout von neko-services dient `python3 tests/mail.py`.
