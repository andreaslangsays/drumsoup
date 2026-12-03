<p align="center">
  <img src="Shared/Resources/AppIcon-1024.png" width="128" height="128" alt="DrumSoup Impact App Icon">
</p>

# DrumSoup Impact

> **Analog-modellierter Drum-Synthesizer, Groovebox-Sequenzer & AUv3-Instrument für macOS**  
> *Version `0.3.0` · macOS 14+ (Apple Silicon & Intel) · Standalone App + AUv3 (`aumu`) · DE / EN · Lizenz: GNU GPLv3*

**DrumSoup Impact** ist eine freie, native macOS-App mit eingebettetem **Audio Unit v3 Instrument (AUv3)** – konzipiert als liebevoll-ironische virtuelle Hommage an den **Arturia DrumBrute Impact**, aber konsequent weitergedacht für die DAW-Welt:

- **Alle 10 Drum-Stimmen komplett unabhängig bearbeitbar** (getrennte Regler für Tom Hi & Tom Low sowie Cymbal & Cowbell + erweiterte Klangparameter)
- **Doppelte Automatisierung**: Alle Regler *und* Schalter (Color, Mute, Solo, Distortion On, Touch-Strip, Bank/Pattern/Song) als echte **DAW-AU-Parameter** automatisierbar **plus** interne **Step Parameter Locks** direkt im Sequenzer
- **100 % MIDI-kompatibel zum Arturia DrumBrute Impact** – bestehende Hardware-MIDI-Aufnahmen können einfach auf eine DrumSoup-Impact-Spur gezogen werden
- **Mehrsprachig & internationale Tastaturlayouts (JSON-basiert)**: Ab Werk **Deutsch (DE / QWERTZ)** und **Englisch (EN / QWERTY)** inkl. freiem **Key-Learn** pro Layout; weitere Sprachen & Layouts (ES, FR-AZERTY, IT, SV, PL …) lassen sich ohne Swift-Code als einfache JSON-Dateien ergänzen
- **Modernes Groovebox-UI** mit GPU-beschleunigten Encodern, OLED-Live-Visualizer und **10-Bus-Multi-Out** (Erweiterter Einzelausgangs-Modus oder Classic Hardware-Hommage)

---

## Die 10 unabhängigen analogen Stimmen (C++20 Echtzeit-DSP)

Alle Klänge werden komplett synthetisch in Echtzeit berechnet (keine Samples), sodass jede Reglerbewegung, DAW-Automation und jeder Parameter Lock unmittelbar und stufenlos greift.

| # | Instrument | Taste (DE / EN) | Regler | Color-Effekt | Besonderheiten |
|---|---|---|---|---|---|
| 1 | **Kick** | `A` / `A` | `Pitch`, `Decay`, `Punch`, `Sub`, `Level` | **Drive** | Eigener Overdrive vor dem Mix (auch auf Kick Einzelausgang) |
| 2 | **Snare 1** | `S` / `S` | `Pitch`, `Decay`, `Tone/Snap`, `Level` | **Body** | Dual-Resonator-Body + Bandpass-Noise-Snap |
| 3 | **Snare 2** | `D` / `D` | `Pitch`, `Decay`, `Tone`, `Level` | **Clap** | Color schaltet auf analoge 4-Burst-Handclap um |
| 4 | **Tom Hi** | `F` / `F` | `Pitch`, `Decay`, `Sweep`, `Level` | **Decay+** | Komplett getrennt von Tom Low |
| 5 | **Tom Low** | `G` / `G` | `Pitch`, `Decay`, `Sweep`, `Level` | **Decay+** | Komplett getrennt von Tom Hi |
| 6 | **Cymbal** | `H` / `H` | `Pitch`, `Decay`, `Tone`, `Level` | **Cym Tone** | 6-Oszillator-Metall-Cluster + Dual-Filter |
| 7 | **Cowbell** | `J` / `J` | `Pitch`, `Decay`, `Tone`, `Level` | **Ring** | Dual-Square-Bandpass + virtueller Ring/Grit-Color |
| 8 | **Closed Hat** | `K` / `K` | `Tone`, `Decay`, `Metal`, `Level` | **CH Decay** | Schneidet Open Hat authentisch ab (**Choke**) |
| 9 | **Open Hat** | `L` / `L` | `Tone`, `Decay`, `Metal`, `Level` | **Harmonics** | Eigene Klangformung bei geteilter Choke-Stimme |
| 10 | **FM Drum** | `Ö` / `;` | `Mod`, `FM Amt`, `Carrier`, `Decay`, `Grit`, `Level` | **Pitch Env** | 2-Operator-FM mit Self-Feedback & Pitch-Drop |

**Output Circuit & Multi-Out (10 Stereo-Busse — umschaltbar zwischen Erweitertem Modus & Classic Hardware-Hommage):**

| Bus | Name | Erweiterter Modus *(Standard)* | Classic Hardware-Hommage |
|---|---|---|---|
| **Bus 1** | `Main Mix` | Summe aller nicht gerouteten Spuren + **Master Distortion** | Summe inkl. Toms, Cymbal, Cowbell + **Master Distortion** |
| **Bus 2** | `Kick Out` | Kick (inkl. Color Drive) | Kick (inkl. Color Drive) |
| **Bus 3** | `Snare 1 Out` | Snare 1 (isoliert) | Snares (Snare 1 + Snare 2 kombiniert) |
| **Bus 4** | `Snare 2 Out` | Snare 2 (isoliert) | *(in Bus 3 / Mix)* |
| **Bus 5** | `Tom Hi Out` | Tom Hi (isoliert) | *(im Main Mix)* |
| **Bus 6** | `Tom Low Out` | Tom Low (isoliert) | *(im Main Mix)* |
| **Bus 7** | `Cymbal Out` | Cymbal (isoliert) | *(im Main Mix)* |
| **Bus 8** | `Cowbell Out` | Cowbell (isoliert) | *(im Main Mix)* |
| **Bus 9** | `Hi-Hats Out` | Closed + Open Hat *(geteilt für echtes Choke)* | Closed + Open Hat *(geteilt für echtes Choke)* |
| **Bus 10** | `FM Drum Out` | FM Drum (isoliert) | FM Drum (isoliert) |

*(Wie bei der Hardware werden aktive Einzelausgänge standardmäßig aus dem Main Mix entfernt – unter **Setup & Tasten → Presets & Multi-Out** jederzeit umschaltbar.)*

---

## Sequenzer & Doppelte Automatisierung

- **Speicher**: 4 Bänke (A–D) × 16 Patterns = **64 Patterns** (1–64 Steps, `<<`/`>>`, Pattern Follow, Extend `Shift+>>`) + **16 Songs** (Ketten aus bis zu 16 Patterns)
- **Groove & Variation**:
  - `Time Division`: `1/8`, `1/8T`, `1/16`, `1/16T`, `1/32`
  - **Polyrhythmus**: eigene Spurlänge pro Instrument
  - **Swing** (`50–75 %`, Global & pro Spur) + **Shift Timing** (`-50 %` bis `+50 %` pro Step oder Spur)
  - **Random** (`0–100 %`, Global & pro Spur + Step-Repeat-Randomizer)
  - **Touch-Strip**: **Roller** (Live & Rec), **Looper** (mit weiterlaufendem Song-Timing) und **Step Repeat** (`1–4`)
- **DAW-AU-Automation**: Alle Klangregler (samplegenau rampbar) sowie alle Zustandsschalter (Color, Mute, Solo, Distortion On, Touch-Strip, Bank/Pattern/Song, Polyrhythm) sind über den `AUParameterTree` in Logic Pro, Ableton Live, GarageBand, Reaper & Co. automatisierbar.
- **Interne Step Parameter Locks**: Mit **`Ä`** (DE) bzw. **`'`** (EN) oder Rechtsklick auf einen Step beliebige Klangparameter und Schalter pro Step locken (cyanfarbener Ring am Regler & Indikator am Step). Beim nächsten ungelockten Step kehrt der Klang nahtlos auf den aktuellen Basis-/Automationswert zurück.

---

## 100 % Arturia DrumBrute Impact MIDI-Kompatibilität

Die Standard-MIDI-Belegung entspricht exakt dem Arturia DrumBrute Impact (frei anpassbar unter **Setup & Tasten → MIDI Drum Map**):

| Instrument | Normal-Note | Color-Note |
|---|---|---|
| Kick | `36` (C1) | `48` (C2) |
| Snare 1 | `37` (C#1) | `49` (C#2) |
| Snare 2 | `38` (D1) | `50` (D2) |
| Tom Hi | `39` (D#1) | `51` (D#2) |
| Tom Low | `40` (E1) | `52` (E2) |
| Cymbal | `41` (F1) | `53` (F2) |
| Cowbell | `42` (F#1) | `54` (F#2) *(DrumSoup-Erweiterung)* |
| Closed Hat | `43` (G1) | `55` (G2) |
| Open Hat | `44` (G#1) | `56` (G#2) |
| FM Drum | `45` (A1) | `57` (A2) |

- **Accent**: automatisch ab MIDI-Velocity `≥ 110` (konfigurierbar)
- **Touch-Strip Roller/Looper**: MIDI **CC #9** (`0–24` Off, `25–49` 1/4, `50–74` 1/8, `75–99` 1/16, `100–127` 1/32)
- **MIDI-Kanal**: Standard `Omni` (oder gezielt Kanal `1–16`)

---

## Mehrsprachigkeit, Tastaturlayouts & Key-Learn

Über den Schalter **TASTEN DE / EN / AUS** in der Kopfzeile lässt sich die Tastatursteuerung im DAW-Betrieb jederzeit aktivieren oder freigeben. Sprache, Tastaturlayout und freie **Key-Learn**-Belegungen lassen sich jederzeit live unter **SETUP & TASTEN** umschalten.

| Bereich | Deutsch (QWERTZ) | English (QWERTY) | Funktion |
|---|---|---|---|
| **10 Drum-Pads** | `A S D F G H J K L Ö` | `A S D F G H J K L ;` | Kick, Sn1, Sn2, TomH, TomL, Cym, Cow, CH, OH, FM |
| **Spiel-Modifier** | `Shift` / `Option (Alt)` / `Ctrl` + Pad | `Shift` / `Option (Alt)` / `Ctrl` + Pad | Accent / Color / Spur leise auswählen |
| **Transport** | `Leertaste` · `⏎` · `R` (`⇧R`) · `T` | `Space` · `⏎` · `R` (`⇧R`) · `T` | Play/Pause · Stop (3× All Notes Off) · Record (Unquant.) · Tap Tempo |
| **Modi** | `Y` `X` `C` (`⇧C`) · `V` `B` `N` | `Z` `X` `C` (`⇧C`) · `V` `B` `N` | Step · Accent · Color (Lock) · Pattern · Bank · Song |
| **Mix & FX** | `M` (`⇧M`) · `,` (`⇧,`) · `.` · `-` | `M` (`⇧M`) · `,` (`⇧,`) · `.` · `/` | Mute (Clear) · Solo (Clear) · Metronom · Master Distortion |
| **Pattern & Strip** | `Q` `W` (`⇧W`) · `E` (`⇧E`) · `Z` (`⇧Z`) · `U I O P` · `Ü` | `Q` `W` (`⇧W`) · `E` (`⇧E`) · `Y` (`⇧Y`) · `U I O P` · `[` | `<<` / `>>` (Extend) · Follow (Copy) · Roller/Looper (Poly) · Touch-Strip · Last Step |
| **Fokus & P-Lock** | `Tab` · `←/→` · `↑/↓` (`⇧` fein) · `1–8` (`⌥1–8`) · `Ä` | `Tab` · `←/→` · `↑/↓` (`⇧` fine) · `1–8` (`⌥1–8`) · `'` | Fokus-Zone wechseln · Auswählen · Verstellen · Steps 1–16 · Parameter-Lock-Modus |

### Neue Sprache oder Tastaturlayout hinzufügen (ES, FR, IT, SV, PL …)

Sowohl UI-Sprachen als auch Tastaturlayouts werden beim Start **automatisch** aus den JSON-Ordnern im App- und AUv3-Bundle geladen – **ohne eine einzige Zeile Swift-Code zu ändern**:

1. **Neue UI-Sprache**: Kopiere `Shared/Resources/Locales/en.json` nach z. B. `Shared/Resources/Locales/es.json` (oder `fr.json`, `it.json`, `sv.json`, `pl.json`), passe `_meta` (`code`, `name`, `nativeName`, `defaultKeyLayout`) sowie die Texte an. Fehlende Schlüssel fallen automatisch sauber auf Englisch zurück.
2. **Neues Tastaturlayout**: Kopiere `Shared/Resources/KeyLayouts/en-qwerty.json` nach z. B. `Shared/Resources/KeyLayouts/fr-azerty.json` oder `es-qwerty.json`, passe `id`, `name`, `shortCode`, `keyCodeFallbacks` (für Option-Modifier-Sicherheit unter macOS) und `bindings` an.
3. Neu bauen – die neue Sprache und das neue Layout erscheinen sofort automatisch in den Dropdowns unter **Setup & Tasten**!

---

## Installation (App + AUv3-Instrument)

### Option 1: macOS `.pkg`-Installer bauen & ausführen (empfohlen)
Der Installer legt `DrumSoup.app` (inkl. eingebetteter `DrumSoupAU.appex`) in `/Applications` ab und registriert das AUv3-Instrument automatisch für Logic Pro, GarageBand, Ableton Live, Reaper usw.:

```bash
chmod +x Scripts/build_installer.sh
./Scripts/build_installer.sh
open dist/DrumSoup-Impact-0.3.0-macOS.pkg
```

### Option 2: Direktinstallation über Terminal
Baut die Release-Version, kopiert sie nach `/Applications/DrumSoup.app`, registriert das AUv3-Plugin und prüft es direkt mit Apples `auval`:

```bash
chmod +x Scripts/install.sh
./Scripts/install.sh
```

### Nutzung in der DAW
Nach der Installation findest du das Plugin unter:
> **AU-Instrumente → DrumSoup → DrumSoup Impact** *(Stereo oder Multi-Out 10× Stereo)*

Manuelle AU-Validierung im Terminal:
```bash
auval -v aumu drsp DrSp
```

---

## Entwicklung, Architektur & Tests

### Projektstruktur
```text
DrumSoup/
├── Shared/
│   ├── DSP/            # C++20 Echtzeit-Synthese (10 Voices), 64-Step-Sequenzer, P-Locks, ObjC++ Bridge
│   ├── AudioUnit/      # AUv3 AUAudioUnit, 89-Parameter AUParameterTree, AUViewController
│   ├── Model/          # DrumSoupStore, isolierte DrumSoupTelemetry, LocalizationManager, KeyboardController
│   ├── Resources/
│   │   ├── Locales/    # JSON-Sprachdateien (de.json, en.json, erweiterbar um es/fr/it/sv/pl …)
│   │   └── KeyLayouts/ # JSON-Tastaturlayouts (de-qwertz.json, en-qwerty.json, erweiterbar …)
│   └── UI/             # SwiftUI Groovebox-Oberfläche & GPU-Canvas-Encoder
├── DrumSoupApp/        # macOS Standalone Host (AVAudioEngine + AVAudioSourceNode + CoreMIDI)
├── DrumSoupAU/         # AUv3 Instrument Extension (aumu / drsp / DrSp)
├── DrumSoupTests/      # XCTest Suite (DSP, Color, Choke, Multi-Out, MIDI, AUParameterTree, i18n, Layouts)
├── Installer/          # macOS .pkg Distribution, HTML-Screens & postinstall AUv3-Registrierung
└── Scripts/            # Xcode-Projektgenerator, Direkt-Installer & .pkg-Builder
```

### Unit-Tests ausführen
```bash
python3 Scripts/generate_xcodeproj.py
xcodebuild -project DrumSoup.xcodeproj -scheme DrumSoup -configuration Debug ONLY_ACTIVE_ARCH=YES test
```

---

## Lizenz & Hinweis

Dieses Projekt steht unter der **GNU General Public License v3.0 (GPLv3)** – siehe [LICENSE](LICENSE).

*Hinweis: DrumSoup Impact ist ein unabhängiges Open-Source-Projekt und steht in keiner geschäftlichen oder offiziellen Verbindung zur Arturia SA. „DrumBrute Impact“ ist eine eingetragene Marke von Arturia SA.*
