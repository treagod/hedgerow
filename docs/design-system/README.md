# Forage — Designsystem v0.2

> Das Projekt heißt inzwischen **Hedgerow** (ADR-0001). Dateinamen und Texte dieses Pakets bleiben unverändert; die Produktiv-Assets liegen in der App unter `src/assets/`. Änderungen gegenüber v0.1 stehen unten unter „Änderungen in v0.2“.

**Ziel:** Ein ruhiger, editorial geprägter RSS-Reader für Desktop und Smartphone. Die technische Zielumgebung ist **Marten (Crystal) + Hotwire (Turbo/Stimulus)**. Dieses Paket enthält konkrete, framework-unabhängige CSS-Tokens, responsive Layoutregeln, Beispielkomponenten, Illustrationen und eine statische Vorschau.

## Inhalt

- `demo.html`: lokal ausführbare Vorschau mit Desktop-/Mobilstruktur und Theme-Umschalter. Beispielartikel und Thumb-Bilder sind **Platzhalter**, keine echten Feed-Daten.
- `css/tokens.css`: alle Farb-, Typografie-, Spacing- und Radius-Tokens.
- `css/layout.css`: responsive Drei-/Zwei-/Ein-Spalten-Struktur.
- `css/components.css`: Navigation, Listeneinträge, Reader, Chips, Buttons, Empty States.
- `js/theme_controller.js`: Stimulus-Controller für `system` / `light` / `dark`.
- `js/mobile_reader_controller.js`: einfacher Stimulus-Controller für den mobilen Wechsel Liste ↔ Reader.
- `illustrations/`: sechs **eigenständige SVG-Vektorgrafiken** (ohne Artikelbilder).

## Gestalterische Grundsätze

1. **Leseorientiert:** Der Reader ist visuell ruhiger als die Feeds. Kein Dashboard als Startseite.
2. **Editorial, nicht verspielt:** organische Natur-Metapher nur in Markenzeichen, Farben und sparsam eingesetzten Illustrationen.
3. **Artikelbilder sind Inhalt:** Vorschaubilder kommen aus RSS/Originalartikeln; Brand-Illustrationen ersetzen sie nicht automatisch.
4. **System-Theme als Standard:** `prefers-color-scheme` wird berücksichtigt; manuell `light` oder `dark` überschreibt die Systemeinstellung.
5. **Progressive Enhancement:** Links und Formulare müssen auch ohne JavaScript sinnvoll funktionieren. Turbo verbessert Navigation und partielle Aktualisierungen.

## Farbtokens

| Semantischer Token | Hell | Dunkel | Verwendung |
|---|---|---|---|
| `--color-canvas` | `#F7F6F1` | `#101B16` | App-Hintergrund, Sidebar |
| `--color-surface` | `#FFFEFB` | `#17261E` | Artikelliste und Controls |
| `--color-reader` | `#FFFEFB` | `#142319` | Leserfläche |
| `--color-text` | `#202820` | `#F1F3E9` | Primäre Texte |
| `--color-text-muted` | `#5F6B61` | `#AFBDAF` | Metadaten / sekundäre Texte |
| `--color-text-faint` | `#677269` | `#91A597` | Abschnittstitel in der Sidebar |
| `--color-border` | `#DDE1D8` | `#355043` | Trennlinien |
| `--color-border-input` | `#7F8D7E` | `#648069` | Rahmen von Eingabefeldern und Secondary-Buttons |
| `--color-accent` | `#365E43` | `#A5C58C` | Aktionen, Fokus der Marke |
| `--color-unread` | `#55834A` | `#B2D589` | Ungelesen-Indikator |

Die Text-/Oberflächen-Kontraste liegen für die wesentlichen Paare über WCAG AA bei normalem Text. Vor Produktion alle konkreten Zustände, Icons, Links und Bilder zusätzlich prüfen.

## Typografie

- **UI und Navigation:** Inter mit `system-ui`-Fallback. Größen 12 / 14 / 16 / 18 px.
- **Artikelüberschriften und Logo:** Fraunces mit Georgia-Fallback; nicht für alle UI-Beschriftungen verwenden.
- **Langer Lesetext:** Source Serif 4 mit Georgia-Fallback, Desktop etwa 19.5 px / 1.76 Zeilenhöhe, Mobile etwa 18 px / 1.76.
- **Reader-Breite:** maximal 710 px für den Textbereich. Volle Fensterbreite würde die Lesbarkeit verschlechtern.
- **Privatsphäre:** Schriften bei Bedarf selbst hosten statt per Drittanbieter-CDN einzubinden. Font-Dateien sind absichtlich nicht im Paket.

## Raster und Breakpoints

| Viewportbreite | Spalten | Verhalten |
|---|---|---|
| ab 1200 px | `236px 392px minmax(0,1fr)` | Dauerhafte Feeds, Artikel, Reader; Spalten jeweils scrollbar |
| 768–1199 px | `minmax(320px,37%) minmax(0,1fr)` | Feed-Navigation als Drawer; Liste und Reader nebeneinander |
| bis 767 px | eine Ansicht | Artikelliste oder Vollbild-Reader; Bottom-Navigation nur in der Liste |

- **Spacing:** 4px-Basis mit 4 / 8 / 12 / 16 / 20 / 24 / 32 / 40 / 48 / 64 px.
- **Radien:** 6 / 10 / 14 / 20 px; Pill 999 px.
- **Interaktive Ziele:** mindestens 40×40 px, auf Touch-Geräten möglichst 44×44 px.
- **Karten-Vorschau:** Desktop 106×106 px, Mobile 92×92 px, `object-fit: cover`.
- **Animationen:** sparsam, ≤200 ms; `prefers-reduced-motion` respektieren.
- **Leseleisten auf Mobile:** beim Scrollen nach unten ausblenden und beim Scrollen nach oben wieder einblenden; Bottom-Navigation beim Lesen grundsätzlich ausblenden.

## Komponenten und Zustände

| Komponente | Hauptzustände | Bemerkung |
|---|---|---|
| Feed-Sidebar | Normal, aktiver Feed, Drawer | Gruppierte Feeds und Zähler; Landschaft am unteren Rand |
| Artikelkarte | Ungelesen, gelesen, ausgewählt, hover, focus | Bild optional; bei fehlendem Bild **kein künstliches Stockfoto** erzwingen |
| Reader | RSS-Volltext, extrahierter Volltext, Fehler/Fallback | Immer Link zur Originalquelle bereithalten |
| Save-Button | Gespeichert, nicht gespeichert, pending, error | `aria-pressed` bei Toggle-Button |
| Filterchips | Aktiv, inaktiv, hover, focus | Nur sichtbare Filter anbieten, die funktionieren |
| Leerzustände | Keine ungelesenen, nichts gespeichert, keine Feeds | Passende SVG + verständliche Aktion |
| Theme | System, Hell, Dunkel | Nutzerwahl lokal speichern; ohne JS System-Modus |

## SVG-Illustrationen

| Datei | Zweck |
|---|---|
| `sidebar-landscape-light.svg` | Footer in heller Sidebar |
| `sidebar-landscape-dark.svg` | Footer in dunkler Sidebar (mit Mond) |
| `empty-inbox.svg` | Keine ungelesenen Artikel |
| `empty-saved.svg` | Noch nichts gespeichert |
| `empty-feeds.svg` | Noch keine RSS-Quellen |
| `brand-leaf.svg` | Eigenständiges Forage-Logozeichen |

**Darstellungsregeln:** dekorative Sidebar-Grafik `alt=""`; in Empty States ebenfalls `alt=""`, wenn die begleitende Überschrift und der Beschreibungstext die Botschaft bereits vermitteln. Für Hell/Dunkel-Assets entweder serverseitig die Theme-Wahl spiegeln oder per CSS zwei Varianten auswählen. Der Demo-Theme-Umschalter aktualisiert die Quelle zusätzlich clientseitig.

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="/static/forage/illustrations/sidebar-landscape-dark.svg">
  <img src="/static/forage/illustrations/sidebar-landscape-light.svg" alt="" loading="lazy" width="300" height="118">
</picture>
```

**Wichtig:** Das `<picture>`-Beispiel funktioniert für automatische System-Themes. Bei expliziter manueller Wahl muss die Quelle zusätzlich passend zur Auswahl umgeschaltet werden (wie in `demo.html` gezeigt) oder man nutzt zwei Grafiken und CSS für die Auswahl.

## Marten + Hotwire Integration

**Empfohlene Teilstruktur** (an die bestehende Marten-App anpassen):

- `layouts/app.html`: Gesamt-Shell, `data-controller="theme mobile-reader"`.
- `feeds/_sidebar.html`: Feed-Navigation; Aktualisierung nur bei geänderten Zählern/Ordnern.
- `articles/_list.html`: Turbo Frame `article_list`, Link auf lesbaren Artikel mit stabiler URL.
- `articles/_reader.html`: Turbo Frame `article_reader`; serverseitig sanitisierten HTML-Inhalt rendern.
- `articles/_card.html`: kleine wiederverwendbare Karte mit Unread-Status.
- `static/css/forage/`: drei Stylesheets übernehmen.
- `static/illustrations/forage/`: SVG-Dateien übernehmen.
- `static/js/controllers/`: Stimulus-Controller nach der bestehenden Importmap-Konfiguration registrieren.

**Unverhandelbare Details:**

- Die Reader-Ansicht muss auch als direkte URL vollständig funktionieren (Deep Link, Reload, Teilen).
- Volltext-Extraktion serverseitig durchführen und HTML sanitizen, insbesondere Skripte, Inline-Eventhandler, fremde Formulare und unsichere URLs entfernen.
- Feeds und ungelesene Zähler inkrementell aktualisieren; bei langen Listen serverseitige Pagination oder Cursor-basierte Seiten verwenden.
- Beim Wechsel Liste → Artikel auf Mobile eine Zurück-Navigation anbieten; mit Turbo History abstimmen, nicht eine rein visuelle Zustandsänderung als einzige Navigationslogik verwenden.
- Fokusreihenfolge, Tastaturbedienung, Screenreader-Labels und Scrollposition nach Turbo-Updates testen.
- `aspect-ratio`-Platzhalter und Lazy Loading für Artikelbilder verwenden, um Layout-Verschiebungen zu vermeiden.

## Änderungen in v0.2

**Kontraste (WCAG 2.1 AA).** Alle Zustände geprüft, die v0.1 offenließ. Text braucht 4,5:1, Bedienelemente, Zustandsanzeigen und Fokusring 3:1 (1.4.11).

| Paar | Hell v0.1 | Hell v0.2 | Dunkel | Ergebnis |
|---|---|---|---|---|
| `text-muted` auf `surface-active` (Meta und Zusammenfassung der ausgewählten Karte) | 4,19 | 4,56 | 5,48 | hell korrigiert: `#647166` → `#5F6B61` |
| `text-muted` auf `surface` / `surface-subtle` | 5,08 / 4,51 | 5,53 / 4,91 | 8,05 / 6,75 | in Ordnung |
| `text-faint` auf `canvas` (Abschnittstitel der Sidebar) | 3,61 | 4,63 | 6,75 | hell korrigiert: `#78847A` → `#677269` |
| Rahmen von Eingabefeldern und Secondary-Buttons auf `surface` (bisher `border-strong`) | 1,73 | 3,46 | 3,63 | neuer Token `--color-border-input` |
| Ausgewählte Karte: `surface-active` gegen `surface` | 1,21 | 1,21 | 1,47 | Hintergrund allein reicht nicht; neue Akzentleiste `box-shadow: inset 3px 0 0 var(--color-accent)` (6,04 hell, 5,61 dunkel gegen `surface-active`) |
| Fokusring `focus` auf `surface` / `canvas` / `surface-active` | 3,76 / 3,51 / 3,10 | unverändert | 9,93 / 11,11 / 6,76 | in Ordnung |
| Ungelesen-Punkt `unread` auf `surface` / `surface-active` | 4,40 / 3,63 | unverändert | 9,59 / 6,53 | in Ordnung |
| `accent` auf `surface-active` / `accent-subtle` | 6,04 / 5,93 | unverändert | 5,61 / 6,06 | in Ordnung |
| `accent-foreground` auf `accent` | 7,40 | unverändert | 9,21 | in Ordnung |
| `danger` auf `surface` | 5,90 | unverändert | 7,24 | in Ordnung |

- **Fokusring:** Wegen `outline-offset: 2px` liegt der Ring auf dem Hintergrund *um* das Element, nicht auf dem Element. Gemessen wird deshalb gegen die umgebende Fläche (`canvas`, `surface` oder `surface-active`); alle drei erreichen 3:1. Den Offset nicht auf 0 setzen, sonst gilt der Kontrast gegen die Elementfarbe.
- **Theme pro Nutzer (ADR-0013):** Die Wahl wird im Konto gespeichert und vom Server als `data-theme` gerendert; im System-Modus fehlt das Attribut und `prefers-color-scheme` entscheidet ohne JavaScript. `localStorage` dient nur den Seiten ohne Anmeldung. Die Regel „Nutzerwahl lokal speichern“ aus der Komponententabelle ist damit ersetzt.
- **JavaScript-Controller ersetzt (ADR-0003, ADR-0013):** `theme_controller.js` und `mobile_reader_controller.js` werden in der App nicht verwendet. Der Wechsel Liste ↔ Reader läuft über echte URLs, Turbo Frames und die Browser-History; `data-mobile-view` setzt der Server.
- **Icons und Schriften (ADR-0015):** Icons kommen aus Lucide (`{% lucide "name" %}`), Inter, Fraunces und Source Serif 4 werden als WOFF2 selbst gehostet. Kein Drittanbieter-CDN.
- Präfix der Klassen in der App: `app-` statt `forage-` (ADR-0002).

## Was die Demo leistet und was nicht

`demo.html` demonstriert den visuellen Aufbau, das responsive Verhalten, eine Artikelwahl und die Themenwahl ohne Build-Schritt. Sie ist **kein fertiges Marten-Frontend**: Feed-Verwaltung, Serverdaten, Navigation, Filter, Persistenz und der HTTP-Lebenszyklus müssen integriert werden. Die Artikelillustrationen der Demo sind CSS-Platzhalter; produktiv müssen echte Feed-Bilder gezeigt werden, wenn sie verfügbar sind.
