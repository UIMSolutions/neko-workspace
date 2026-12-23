# Neko-Workspace – UML

## Komponenten (hexagonal)

```mermaid
flowchart LR
  subgraph presentation["presentation/web (vibe.d, Diet, tabler.io, htmx)"]
    WC[WikiController] ; FC[FilesController] ; AC[AdminController] ; ACC[AccountController]
    BASE[WebBase: Ctx, CSRF, Fehler, Seitenleisten, Layout] ; I18N[i18n de/en] ; MD[markdown]
  end
  subgraph application["application"]
    WS[WikiService] ; AS[AuthService] ; ADS[AdminService] ; FS[FileService] ; MAC[macros] ; TPL[templates]
  end
  subgraph ports["ports"]
    REPO[[Repositories: Space, Page, User, Role, Attachment, Template, File, AuditLog]]
    BLOB[[BlobStorage]] ; HASH[[PasswordHasher]]
  end
  subgraph domain["domain"]
    ENT[Entities: User, AccessRole, Space, Page, Attachment, StoredFile, SpaceTemplate, AuditEntry]
    EN[Role, Permission, FileScope] ; EX[WikiException…] ; DS[files: sanitizeFilename, normalizeFolder]
  end
  subgraph persistence["persistence"]
    SQ[(SQLite)] ; PG[(PostgreSQL)] ; MEM[(In-Memory)] ; FSB[(Dateisystem)]
  end
  subgraph infrastructure["infrastructure"]
    CFG[AppConfig] ; SEC[IteratedSha256Hasher, LoginThrottle]
  end
  presentation --> application --> ports --> domain
  application --> domain
  persistence -. implementiert .-> REPO
  FSB -. implementiert .-> BLOB
  SEC -. implementiert .-> HASH
  APP[app.d Composition Root] --> presentation & application & persistence & infrastructure
```

## Klassen: Rollen und Rechte

```mermaid
classDiagram
  class User { name; displayName; passwordHash; admin: bool; roles: string[]; disabled: bool }
  class AccessRole { id; name; description; permissions: Permission[]; builtin: bool; grants(Permission) bool }
  class Permission { <<enumeration>> systemAdmin; spaceCreate; userManage; roleManage; auditRead; fileUpload; fileManage }
  class Space { key; name; description; publicRead; members: Role[string] }
  class Role { <<enumeration>> none; viewer; editor; admin }
  class Principal { name; admin; permissions; anonymous(); can(Permission) bool }
  class AuthService { register(); login(); changePassword(); principalFor(name) Principal; ensureBuiltinRoles() }
  class AdminService { listUsers(); updateUser(); resetPassword(); listRoles(); saveRole(); deleteRole() }
  User "*" --> "*" AccessRole : roles
  AccessRole --> "*" Permission
  Space --> "*" Role : members
  AuthService ..> Principal : erzeugt
  AdminService ..> User
  AdminService ..> AccessRole
```

Effektiver Zugriff = globale Rechte (Principal) **und** Space-Rolle **und** Seitenbeschränkungen.
`admin` (Superuser oder Rolle mit `system.admin`) umgeht Space-Rollen und Seitenbeschränkungen.

## Klassen: Dateiablage

```mermaid
classDiagram
  class StoredFile { id; scope_: FileScope; owner; folder; filename; mime; size; uploader; createdAt; storageKey }
  class FileScope { <<enumeration>> user; space }
  class FileRepository { <<interface>> nextId(); list(scope, owner); get(); save(); remove(); usage(scope, owner) }
  class BlobStorage { <<interface>> put(key, data); get(key); exists(key); remove(key) }
  class FileService { browse(); upload(); download(); rename(); remove(); canUpload(); canModify() }
  FileService --> FileRepository
  FileService --> BlobStorage
  FileService --> WikiService : Space-Rollen
  FileRepository <|.. SqliteFileRepository
  FileRepository <|.. PgFileRepository
  FileRepository <|.. MemoryFileRepository
  BlobStorage <|.. FileSystemBlobStorage
  BlobStorage <|.. MemoryBlobStorage
```

## Ablauf: Datei hochladen

```mermaid
sequenceDiagram
  actor U as Benutzer
  participant FC as FilesController
  participant FS as FileService
  participant W as WikiService
  participant B as BlobStorage
  participant R as FileRepository
  U->>FC: POST /spaces/DEV/files (csrf, folder, file[])
  FC->>FC: CSRF prüfen, Principal + Sprache bestimmen
  FC->>FS: upload(who, space, DEV, folder, name, mime, data)
  FS->>FS: Recht files.upload, Größe, Kontingent, Name/Ordner normalisieren
  FS->>W: requireRole(DEV, who, editor)
  FS->>B: put(storageKey, data)
  FS->>R: save(StoredFile)
  alt Speichern der Metadaten scheitert
    FS->>B: remove(storageKey)
  end
  FC-->>U: 303 → /spaces/DEV/files?folder=…
```

## Seitenlayout (Weboberfläche)

```
┌──────────────────────────── Kopfzeile: ☰ | Neko-Workspace | Suche | DE/EN | Benutzer ▾ | ☷ ───────────────────────────┐
├─ linke Seitenleiste ─┬────────────────────── Inhalt ───────────────────────┬─ rechte Seitenleiste ─┤
│ Startseite, Suche,   │                                                      │ Inhalt (TOC)          │
│ Meine Dateien        │                                                      │ Seiteninfo            │
│ Spaces → Seitenbaum, │                                                      │ bzw. „Zuletzt         │
│ Dateiablage, …       │                                                      │ geändert“             │
│ Verwaltung           │                                                      │                       │
└──────── [ ───────────┴──────────────────────────────────────────────────────┴────────── ] ──────────┘
```

## Ablauf: Seite rendern (Makros, Einbettungen, Diagramme)
```mermaid
flowchart LR
  Q[Markdown-Quelltext] --> M["expandMacros (application/services/macros.d)<br/>Rechte des Lesers, Tiefe/Schritte begrenzt"]
  M --> R["renderBody (presentation/web/markdown.d)<br/>Panels, ```mermaid → pre.mermaid,<br/>::pdf/::drawio → div.wk-embed (nur /files/ID, /attachments/ID)"]
  R --> S[sanitizeUrls + Status-Marken] --> B[Browser]
  B --> J["workspace.js: mermaid.run · PDF.js · GraphViewer"]
```

## Ablauf: draw.io-Diagramm bearbeiten
```mermaid
sequenceDiagram
  actor U as Autor
  participant W as Neko-Workspace (/files/ID/drawio)
  participant E as embed.diagrams.net (iframe)
  participant F as FileService
  U->>W: In draw.io bearbeiten
  W-->>U: Seite mit iframe + data-src/data-save/CSRF
  E->>W: postMessage {event:init}
  W->>W: GET /files/ID (XML)
  W->>E: {action:load, xml}
  U->>E: Speichern
  E->>W: postMessage {event:save, xml} (Origin geprüft)
  W->>F: POST /files/ID/content (csrf, xml)
  F->>F: requireModify, mxfile-Prüfung, Größe/Kontingent, blobs.put, Audit file.update
  F-->>W: {ok:true}
  W->>E: {action:status, modified:false}
```
