<p align="center">
  <img src="docs/icon.png" width="128" alt="Caffeine-icoon: een koffiekopje met stoom">
</p>

<h1 align="center">Caffeine</h1>

<p align="center">
  Een piepkleine menubalk-app die je Mac wakker houdt.<br>
  Eén klik op het kopje, en je Mac valt niet meer in slaap.
</p>

<p align="center">
  <a href="https://github.com/supervised-nl/caffeine/releases/latest"><b>⬇︎ Download de nieuwste versie (.dmg)</b></a>
</p>

---

Handig bij downloads, builds, presentaties of lange taken die niet onderbroken mogen worden.
Eén Swift-bestand, geen Xcode, geen dependencies. Geïnspireerd op
[domzilla/Caffeine](https://github.com/domzilla/Caffeine).

## Installeren

1. Download `Caffeine-x.y.dmg` via [Releases](https://github.com/supervised-nl/caffeine/releases/latest).
2. Open de DMG en sleep **Caffeine** naar **Programma's**.
3. Open Caffeine. Het kopje ☕ verschijnt rechtsboven in je menubalk.

Werkt op macOS 13 (Ventura) en nieuwer, op zowel Apple Silicon als Intel.

### "Caffeine kan niet worden geopend"?

De app is niet door Apple genotariseerd, dus macOS waarschuwt bij de eerste keer openen.
Zo open je hem toch:

- Open **Systeeminstellingen → Privacy en beveiliging**, scrol naar beneden en klik bij
  Caffeine op **Open toch**.
- Of in Terminal:

  ```bash
  xattr -dr com.apple.quarantine /Applications/Caffeine.app
  ```

Daarna opent hij gewoon, ook bij volgende keren.

## Gebruik

- **Klik** op het kopje → aan/uit (vol kopje = actief).
- **Rechterklik** (of ctrl-klik) → menu met:
  - Status bovenaan: actief/uit, resterende tijd en eindtijd (telt live af)
  - Aan/uit zetten
  - *Aan voor…* 15 min t/m 8 uur; de resterende tijd staat dan naast het kopje in de menubalk
  - *Houd het scherm aan* (uit = alleen de Mac blijft wakker, het scherm mag uit)
  - *Stop bij batterij onder 20%* (alleen als de stekker eruit is)
  - *Meteen aan bij het opstarten*
  - *Open bij inloggen*
  - Over Caffeine / Stop Caffeine (⌘Q)

Caffeine houdt de Mac wakker via een IOKit power assertion: `NoDisplaySleep` met scherm aan,
anders `PreventUserIdleSystemSleep`. Bij afsluiten wordt die netjes vrijgegeven.
Instellingen worden onthouden en er draait altijd maar één Caffeine tegelijk.

## Zelf bouwen

Vereist macOS 13+ en de Command Line Tools (`xcode-select --install`).

```bash
./build.sh
open Caffeine.app
```

Een DMG voor een release maak je met:

```bash
./release.sh
```

Die komt in `dist/Caffeine-<versie>.dmg`. De versie staat bovenaan in `build.sh`.

## Bestanden

- `Sources/main.swift`: de complete app
- `Tools/make-icon.swift`: tekent het app-icoon (kopje met stoom)
- `build.sh`: tekent het icoon, compileert een universal binary en bundelt tot `Caffeine.app`
- `release.sh`: bouwt de app en verpakt hem als DMG

## Licentie

[MIT](LICENSE)
