module neko.workspace.application.services.templates;

import std.string : replace;

@safe:

struct PageTemplate
{
    string id;
    string name;
    string description;
    string title;
    string body; // Markdown; {{datum}} wird beim Anlegen ersetzt
}

PageTemplate[] pageTemplates()
{
    return [
        PageTemplate("leer", "Leere Seite", "Ohne Vorgaben starten", "", ""),
        PageTemplate("besprechung", "Besprechungsnotiz", "Teilnehmer, Agenda, Beschlüsse, Aufgaben",
            "Besprechung {{datum}}",
`## Termin
* Datum: {{datum}}
* Teilnehmer:

## Agenda
1. 
2. 

## Notizen

## Beschlüsse
* 

## Aufgaben
| Aufgabe | Verantwortlich | Fällig |
|---|---|---|
|  |  |  |
`),
        PageTemplate("adr", "Architekturentscheidung (ADR)", "Kontext, Entscheidung, Konsequenzen",
            "ADR: ",
`## Status
Vorgeschlagen ({{datum}})

## Kontext
Welches Problem müssen wir lösen?

## Entscheidung
Was haben wir entschieden?

## Alternativen
* 

## Konsequenzen
* Positiv:
* Negativ:
`),
        PageTemplate("anleitung", "Anleitung / How-to", "Voraussetzungen, Schritte, Fehlersuche",
            "Anleitung: ",
`## Ziel

## Voraussetzungen
* 

:::warning
Vor dem Start Datensicherung prüfen.
:::

## Schritte
1. 
2. 
3. 

## Fehlersuche
| Problem | Lösung |
|---|---|
|  |  |
`),
        PageTemplate("projekt", "Projektübersicht", "Ziele, Meilensteine, Risiken",
            "Projekt: ",
`## Ziel

## Beteiligte
* Projektleitung:
* Team:

## Meilensteine
| Meilenstein | Termin | Status |
|---|---|---|
|  |  |  |

## Risiken
| Risiko | Wahrscheinlichkeit | Maßnahme |
|---|---|---|
|  |  |  |
`),
        PageTemplate("startseite", "Space-Startseite", "Übersicht mit Seitenbaum, letzten Änderungen und Dateien (Makros)",
            "Willkommen im Space",
`# {@space}

:::info
Diese Startseite aktualisiert sich selbst: Listen und Zahlen entstehen beim Anzeigen aus Makros.
:::

:::columns
## Inhalt
{@tree}
|||
## Zuletzt geändert
{@recent limit="6"}

## Kennzahlen
| | |
|---|---|
| Seiten | {@count in="pages"} |
| Dateien in der Ablage | {@count in="files"} |
| Stand | {@date format="long"} |
:::

## Dateiablage
{@files limit="10"}
`),
        PageTemplate("retro", "Retrospektive", "Was lief gut, was nicht, Maßnahmen (Sprint/Projekt)",
            "Retrospektive {{datum}}",
`**Zeitraum:** … bis {{datum}} · **Moderation:** {{autor}} · **Team:** 

:::columns
### 👍 Gut gelaufen
* 
|||
### 👎 Verbesserungswürdig
* 
|||
### 💡 Ideen
* 
:::

## Maßnahmen
| Maßnahme | Verantwortlich | Bis | Status |
|---|---|---|---|
|  |  | {@date add="14" format="de"} | [[gray:OFFEN]] |

## Stimmung
` ~ "```mermaid" ~ `
pie title Stimmung im Team
  "Zufrieden" : 6
  "Neutral" : 3
  "Unzufrieden" : 1
` ~ "```" ~ `
`),
        PageTemplate("runbook", "Betriebshandbuch / Runbook", "Dienst, Abhängigkeiten, Überwachung, Störungsbehebung",
            "Runbook: ",
`[[green:PRODUKTIV]] · Verantwortlich: {{autor}} · Stand: {{datum}}

## Dienst
| | |
|---|---|
| Zweck | |
| URL | |
| Bereitschaft | |
| SLA | 99,9 % |

## Abhängigkeiten
` ~ "```mermaid" ~ `
flowchart LR
  Nutzer --> LB[Load Balancer] --> App[Dienst]
  App --> DB[(Datenbank)]
  App --> Cache[(Cache)]
` ~ "```" ~ `

## Überwachung
* Dashboards:
* Alarme:

## Störungsbehebung
:::expand Dienst startet nicht
1. Logs prüfen
2. Konfiguration prüfen
:::

:::expand Hohe Antwortzeiten
1. Datenbanklast prüfen
2. Cache-Trefferquote prüfen
:::

:::danger
Vor Eingriffen in die Produktion immer im Bereitschaftskanal ankündigen.
:::
`),
        PageTemplate("postmortem", "Störungsbericht (Post-Mortem)", "Ablauf, Ursache, Auswirkung, Maßnahmen – ohne Schuldzuweisung",
            "Störung {{datum}}: ",
`[[red:SCHWERE 2]] · Erstellt von {{autor}} am {{datum}}

:::info
Post-Mortems sind ohne Schuldzuweisung: Es geht um Systeme und Abläufe, nicht um Personen.
:::

## Zusammenfassung

## Auswirkung
* Betroffene Nutzer:
* Dauer:

## Zeitlicher Ablauf
` ~ "```mermaid" ~ `
timeline
  title Ablauf der Störung
  09:12 : Alarm ausgelöst
  09:20 : Bereitschaft übernimmt
  09:45 : Ursache gefunden
  10:05 : Behoben
` ~ "```" ~ `

## Ursache (5 Warum)
1. Warum? 
2. Warum? 
3. Warum? 

## Maßnahmen
| Maßnahme | Typ | Verantwortlich | Status |
|---|---|---|---|
|  | vorbeugend |  | [[gray:OFFEN]] |
`),
        PageTemplate("release", "Release Notes", "Neu, verbessert, behoben, bekannte Probleme",
            "Release ",
`**Veröffentlicht:** {{datum}} · **Verantwortlich:** {{autor}}

:::success
Highlights dieses Releases in zwei Sätzen.
:::

## ✨ Neu
* 

## 🛠 Verbessert
* 

## 🐞 Behoben
* 

## ⚠ Bekannte Probleme
:::warning
* 
:::

## Upgrade-Hinweise
1. 
`),
        PageTemplate("onboarding", "Onboarding-Checkliste", "Erste Tage, Zugänge, Ansprechpartner",
            "Onboarding: ",
`Willkommen! Erstellt von {{autor}} am {{datum}}.

## Ansprechpartner
| Thema | Person |
|---|---|
| Fachlich | |
| Technik | |
| Buddy | |

## Woche 1
{@for in="values" values="Zugänge einrichten,Team kennenlernen,Architektur-Überblick lesen,Erste Aufgabe übernehmen"}
- [[gray:OFFEN]] {@item.value}
{@end}

## Wichtige Seiten
{@tree}

:::expand Häufige Fragen
**Wo finde ich Dokumente?** In der Dateiablage des Spaces.
:::
`),
        PageTemplate("story", "Anforderung / User Story", "Story, Akzeptanzkriterien, Abhängigkeiten",
            "Story: ",
`[[blue:BACKLOG]] · Autor: {{autor}} · Erstellt: {{datum}}

## Story
**Als** … **möchte ich** … **damit** …

## Akzeptanzkriterien
1. **Gegeben** … **wenn** … **dann** …
2. 

## Ablauf
` ~ "```mermaid" ~ `
sequenceDiagram
  actor N as Nutzer
  N->>System: Aktion
  System-->>N: Ergebnis
` ~ "```" ~ `

## Offene Fragen
* 

## Abhängigkeiten
* 
`),
        PageTemplate("faq", "FAQ / Wissensartikel", "Fragen und Antworten zum Aufklappen",
            "FAQ: ",
`Zuletzt geprüft: {{datum}} von {{autor}}

:::expand Wie fange ich an?
Antwort …
:::

:::expand Wen frage ich bei Problemen?
Antwort …
:::

:::expand Wo finde ich weitere Informationen?
{@children}
:::
`),
        PageTemplate("statusbericht", "Statusbericht", "Ampel, Fortschritt, Risiken, nächste Schritte",
            "Statusbericht {{datum}}",
`**Projekt:** {@space} · **Berichtszeitraum:** bis {{datum}} · **Erstellt von:** {{autor}}

| Bereich | Status | Kommentar |
|---|---|---|
| Termine | [[green:IM PLAN]] | |
| Budget | [[yellow:BEOBACHTEN]] | |
| Qualität | [[green:GUT]] | |
| Risiken | [[red:KRITISCH]] | |

## Fortschritt
` ~ "```mermaid" ~ `
gantt
  dateFormat YYYY-MM-DD
  section Phasen
  Konzept     :done, 2026-01-05, 20d
  Umsetzung   :active, 2026-01-26, 40d
  Abnahme     :2026-03-09, 10d
` ~ "```" ~ `

## Erledigt seit dem letzten Bericht
* 

## Nächste Schritte (bis {@date add="14" format="de"})
* 

## Geänderte Seiten
{@table in="recent" columns="title,author,updated" limit="5"}
`),
        PageTemplate("architektur", "Architekturübersicht", "Kontext, Bausteine, Verteilung mit Mermaid und draw.io",
            "Architektur: ",
`Stand {{datum}} · Verantwortlich: {{autor}}

## Kontext
` ~ "```mermaid" ~ `
flowchart TB
  U[Anwender] -->|HTTPS| S[System]
  S --> E1[Externes System A]
  S --> E2[Externes System B]
` ~ "```" ~ `

## Bausteine
` ~ "```mermaid" ~ `
classDiagram
  class Oberflaeche
  class Anwendung
  class Datenhaltung
  Oberflaeche --> Anwendung
  Anwendung --> Datenhaltung
` ~ "```" ~ `

## Verteilung
:::note
Detaildiagramm in draw.io: In der Dateiablage „Neues Diagramm“ anlegen und hier mit
` ~ "`::drawio /files/ID`" ~ ` einbinden.
:::

## Entscheidungen
{@list in="pages" filter="adr" sort="title"}

## Qualitätsziele
| Ziel | Szenario | Priorität |
|---|---|---|
|  |  |  |
`),
        PageTemplate("entscheidung", "Entscheidungsvorlage", "Optionen vergleichen und Empfehlung begründen",
            "Entscheidung: ",
`[[yellow:ZUR ENTSCHEIDUNG]] · Vorgelegt von {{autor}} am {{datum}} · Entscheidung bis {@date add="7" format="de"}

## Fragestellung

## Optionen
| Kriterium | Gewicht | Option A | Option B | Option C |
|---|---|---|---|---|
| Kosten | 3 | | | |
| Aufwand | 2 | | | |
| Risiko | 2 | | | |
| **Summe** | | | | |

:::columns
### Option A
* Vorteile:
* Nachteile:
|||
### Option B
* Vorteile:
* Nachteile:
:::

## Empfehlung
:::success
Wir empfehlen Option … weil …
:::

## Entscheidung
* Entschieden von:
* Datum:
`),
        PageTemplate("makros", "Makro-Dashboard (Beispiele)", "Zeigt die Makrosprache an einer lebendigen Übersichtsseite",
            "Dashboard",
`# Dashboard {@space}

{@if user="yes"}Hallo **{@user}**, heute ist der {@date format="long"}.{@else}Willkommen! Melde dich an, um mehr zu sehen.{@end}

{@define name="kachel" params="titel,liste,farbe"}{@status color="$farbe" text="$titel"} **{@count in="$liste"}** {@end}
{@kachel titel="SEITEN" liste="pages" farbe="blue"} {@kachel titel="UNTERSEITEN" liste="children" farbe="green"} {@kachel titel="DATEIEN" liste="files" farbe="yellow"}

:::columns
### Unterseiten
{@if has="children"}{@table in="children" columns="title,author,updated" sort="title"}{@else}_Noch keine Unterseiten – lege eine an._{@end}
|||
### Zuletzt geändert
{@for in="recent" limit="5"}{@item.index}. {@item.link} · {@item.author}
{@end}
:::

{@panel type="note" title="Seiten mit „ADR“ im Titel"}{@list in="pages" filter="adr" sort="title"}{@end}

{@mermaid}
pie title Inhalte
  "Seiten" : {@count in="pages"}
  "Dateien" : {@count in="files"}
  "Unterseiten" : {@count in="children"}
{@end}

Mehr Beispiele: [Makros & Diagramme](/help/macros)
`)
    ];
}

/// Liefert die Vorlage mit eingesetztem Datum (ISO, yyyy-mm-dd).
bool findTemplate(string id, string date, out PageTemplate t)
{
    foreach (x; pageTemplates())
        if (x.id == id)
        {
            t = x;
            t.title = t.title.replace("{{datum}}", date);
            t.body = t.body.replace("{{datum}}", date);
            return true;
        }
    return false;
}
