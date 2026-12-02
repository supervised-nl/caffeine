<p align="center">
  <img src="docs/icon.png" width="128" alt="Caffeine-icoon: een koffiekopje met stoom">
</p>

<h1 align="center">Caffeine</h1>

<p align="center">
  Klik op het kopje in je menubalk en je Mac gaat niet slapen tot je nog een keer klikt.
</p>

<p align="center">
  <a href="https://github.com/supervised-nl/caffeine/releases/latest">Download de nieuwste versie (.dmg)</a>
</p>

Handig als je Mac een download, build of presentatie moet afmaken zonder dat het scherm op
zwart gaat. De app bestaat uit twee Swift-bestanden en je hebt geen Xcode nodig om hem te bouwen.
Geïnspireerd op [domzilla/Caffeine](https://github.com/domzilla/Caffeine).

## Installeren

1. Download `Caffeine-x.y.dmg` via [Releases](https://github.com/supervised-nl/caffeine/releases/latest).
2. Open de DMG en sleep Caffeine naar Programma's.
3. Open Caffeine. Het kopje verschijnt rechtsboven in je menubalk.

Caffeine werkt op macOS 13 (Ventura) en nieuwer, op Apple Silicon en Intel.

### "Caffeine kan niet worden geopend"

Apple heeft de app niet genotariseerd, dus macOS waarschuwt de eerste keer dat je hem opent.
Ga dan naar Systeeminstellingen > Privacy en beveiliging, scrol naar beneden en klik bij
Caffeine op "Open toch". Je kunt de waarschuwing ook in Terminal weghalen:

```bash
xattr -dr com.apple.quarantine /Applications/Caffeine.app
```

Daarna opent Caffeine zonder waarschuwing, ook na een update.

## Gebruik

Een klik op het kopje zet Caffeine aan of uit. Is het kopje gevuld, dan blijft je Mac wakker.
Met een rechterklik (of ctrl-klik) open je het menu. Bovenaan staat of Caffeine aan staat en,
als je een tijd hebt gekozen, hoe lang nog en tot hoe laat. Verder vind je daar:

- Aanzetten of Uitzetten
- Aan voor… 15 minuten tot 8 uur. De resterende tijd staat dan naast het kopje.
- Houd het scherm aan. Zet je dit uit, dan blijft alleen de Mac wakker en mag het scherm uit.
- Stop bij batterij onder 20%. Dit werkt alleen als de stekker eruit is.
- Meteen aan bij het opstarten
- Open bij inloggen
- Zoek naar updates…
- Over Caffeine en Stop Caffeine (⌘Q)

Caffeine gebruikt een IOKit power assertion: `NoDisplaySleep` als het scherm aan moet blijven,
anders `PreventUserIdleSystemSleep`. Als je Caffeine afsluit, geeft hij die weer vrij.
Je instellingen blijven bewaard, en als je Caffeine een tweede keer opent, sluit die kopie zich meteen.

## Updates

Caffeine kijkt bij het opstarten en daarna eens per dag op GitHub of er een nieuwere versie is.
Vindt hij er een, dan vraagt hij één keer of je wilt updaten. Zeg je "Later", dan blijft
"Installeer update x.y…" bovenaan in het menu staan.

Bij een update downloadt Caffeine de zip uit de release en controleert hij de Ed25519-handtekening
met de publieke sleutel in de app. Pas als die klopt, vervangt hij zichzelf en start hij opnieuw.
Stond Caffeine aan, dan staat hij na de herstart weer aan, met dezelfde resterende tijd.

Versie 2.0 heeft nog geen updater. Heb je die versie, download dan 2.1 één keer zelf.

## Zelf bouwen

Je hebt macOS 13 of nieuwer nodig en de Command Line Tools (`xcode-select --install`).

```bash
./build.sh
open Caffeine.app
```

Het versienummer komt uit de laatste git-tag (`v2.1` wordt `2.1`). Met `CAFFEINE_VERSION=2.2 ./build.sh`
kies je zelf een versie.

## Een nieuwe versie uitbrengen

Zet een tag en push hem:

```bash
git tag -a v2.2 -m "Wat er in deze versie nieuw is"
```

```bash
git push origin v2.2
```

De GitHub Action in `.github/workflows/release.yml` bouwt dan de app op een Mac en zet een release
online met de DMG, de zip voor de updater en de handtekening. Het tagbericht wordt de tekst van
de release. Binnen een dag zien gebruikers de update in Caffeine.

De Action ondertekent met de privésleutel in het repository-secret `CAFFEINE_SIGNING_KEY`. Lokaal
staat die sleutel in `~/.config/caffeine/update-signing-key`, en `./release.sh` gebruikt hem als
je zelf een release bouwt. Bewaar een kopie in je wachtwoordmanager. Raak je de sleutel kwijt, dan
installeren bestaande installaties geen updates meer en moeten gebruikers de nieuwe versie zelf downloaden.

## Bestanden

- `Sources/main.swift`: de app (menubalk, menu, wakker houden)
- `Sources/Updater.swift`: zoekt, controleert en installeert updates
- `Tools/make-icon.swift`: tekent het app-icoon
- `Tools/sign-update.swift`: maakt de sleutel en ondertekent de update-zip
- `build.sh`: bouwt `Caffeine.app` (universal binary)
- `release.sh`: maakt de DMG, de zip en de handtekening in `dist/`
- `.github/workflows/release.yml`: bouwt en publiceert een release bij een nieuwe tag

## Licentie

[MIT](LICENSE)
