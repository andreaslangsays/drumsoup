<p align="center">
  <img src="Shared/Resources/AppIcon-1024.png" width="128" height="128" alt="DrumSoup Impact App Icon">
</p>

<h1 align="center">DrumSoup Impact</h1>

<p align="center">
  <strong>Analog-modeled Drum Synthesizer, Groovebox Sequencer &amp; AUv3 / VST3 Instrument for macOS</strong><br>
  <em>Version <code>0.3.3</code> · macOS 14+ (Apple Silicon &amp; Intel) · Standalone App + AUv3 (<code>aumu</code>) + VST3 · EN / DE · GNU GPLv3</em>
</p>

<p align="center">
  <a href="#english">🇬🇧 English</a> &nbsp;|&nbsp; <a href="#deutsch">🇩🇪 Deutsch</a>
</p>

<p align="center">
  <img src="docs/screenshot.png" alt="DrumSoup Impact macOS App Screenshot" width="900">
</p>

---

<a id="english"></a>

## 🇬🇧 English

**DrumSoup Impact** is a free, open-source native macOS application with **Audio Unit v3 (AUv3)** and **VST3** instrument plug-ins — crafted as an affectionate, tongue-in-cheek virtual homage to the **Arturia DrumBrute Impact**, thoughtfully expanded for modern DAW production:

- **All 10 drum voices independently sculptable** — dedicated knobs for Tom Hi & Tom Low as well as Cymbal & Cowbell, plus extended sound-shaping controls while keeping the original Arturia DrumBrute Impact knob layout and sonic behavior front and center
- **Dual automation**: every knob *and* switch (Color, Mute, Solo, Distortion On, Touch-Strip, Bank/Pattern/Song, Polyrhythm) is exposed as a sample-accurate **DAW parameter (AUv3 & VST3)**, **plus** internal **Step Parameter Locks** inside the sequencer
- **100% MIDI-compatible with the Arturia DrumBrute Impact** — drop existing hardware MIDI recordings straight onto a DrumSoup Impact track
- **Multilingual & switchable keyboard layouts (JSON-driven)**: ships with **English (EN / QWERTY)** and **German (DE / QWERTZ)** plus per-layout **Key-Learn**; adding new languages and layouts (ES, FR-AZERTY, IT, SV, PL, …) requires zero Swift code changes
- **Modern shimmering Groovebox UI** with GPU-accelerated Canvas encoders, live OLED visualizer, non-blocking 45 Hz playhead animation, and **10-Bus Multi-Out** (Extended Individual-Out mode or Classic 4-Out Hardware Homage)

### The 10 Independent Analog-Modeled Voices (C++20 Realtime DSP)

All voices are synthesized 100% in real time (zero samples), so live tweaking, DAW automation, and Step Parameter Locks respond instantaneously and smoothly.

| # | Instrument | Key (EN / DE) | Controls *(original row first)* | Color FX | Highlights |
|---|---|---|---|---|---|
| 1 | **Kick** | `A` / `A` | `Decay`, `Pitch`, `Punch`, `Sub`, `Level` | **Drive** | Dedicated overdrive before mix (also present on Kick Individual Out) |
| 2 | **Snare 1** | `S` / `S` | `Decay`, `Tone/Snap`, `Pitch`, `Level` | **Body** | Dual-resonator shell + crispy snap with full 0–100% Tone↔Snap crossfade |
| 3 | **Snare 2** | `D` / `D` | `Decay`, `Tone`, `Pitch`, `Level` | **Clap** | Wide dark-to-bright resonant filter sweep; Color switches to 4-burst analog Clap |
| 4 | **Tom Hi** | `F` / `F` | `Pitch`, `Decay`, `Sweep`, `Level` | **Decay+** | Completely independent from Tom Low |
| 5 | **Tom Low** | `G` / `G` | `Pitch`, `Decay`, `Sweep`, `Level` | **Decay+** | Completely independent from Tom Hi |
| 6 | **Cymbal** | `H` / `H` | `Cym Decay`, `Tone`, `Pitch`, `Level` | **Cym Tone** | 6-oscillator metallic cluster + dark-to-bright tilt/lowpass tone |
| 7 | **Cowbell** | `J` / `J` | `Pitch`, `Decay`, `Tone`, `Level` | **Ring** | Bandpass resonator with a prominent overtone and optional DrumSoup Ring/Grit |
| 8 | **Closed Hat** | `K` / `K` | `Hats Tone`, `Decay`, `Metal`, `Level` | **CH Decay** | Authentically chokes Open Hat (**Choke**) |
| 9 | **Open Hat** | `L` / `L` | `OH Decay`, `Tone Trim`, `Metal`, `Level` | **Harmonics** | Shares Hats Tone with Closed Hat; Tone Trim offsets the open hat only |
| 10 | **FM Drum** | `;` / `Ö` | `Mod Pitch`, `FM Amt`, `Decay`, `Carrier`, `Grit`, `Level` | **Pitch Env** | 2-op FM spanning 4.5 Hz violin vibrato to 3.4 kHz metallic percussion + pitch drop |

**Output Circuit & Multi-Out (10 Stereo Buses — toggleable between Extended Mode & Classic Hardware Homage):**

| Bus | Name | Extended Mode *(Default)* | Classic Hardware Homage |
|---|---|---|---|
| **Bus 1** | `Main Mix` | Sum of unrouted tracks + **Master Distortion** | Sum incl. Toms, Cymbal, Cowbell + **Master Distortion** |
| **Bus 2** | `Kick Out` | Kick (incl. Color Drive) | Kick (incl. Color Drive) |
| **Bus 3** | `Snare 1 Out` | Snare 1 (isolated) | Snares (Snare 1 + Snare 2 combined) |
| **Bus 4** | `Snare 2 Out` | Snare 2 (isolated) | *(summed to Bus 3 / Mix)* |
| **Bus 5** | `Tom Hi Out` | Tom Hi (isolated) | *(in Main Mix)* |
| **Bus 6** | `Tom Low Out` | Tom Low (isolated) | *(in Main Mix)* |
| **Bus 7** | `Cymbal Out` | Cymbal (isolated) | *(in Main Mix)* |
| **Bus 8** | `Cowbell Out` | Cowbell (isolated) | *(in Main Mix)* |
| **Bus 9** | `Hi-Hats Out` | Closed + Open Hat *(shared for authentic Choke)* | Closed + Open Hat *(shared for authentic Choke)* |
| **Bus 10** | `FM Drum Out` | FM Drum (isolated) | FM Drum (isolated) |

*(Just like the hardware, active individual outputs are removed from the Main Mix by default — toggleable anytime under **Setup & Keys → Presets & Multi-Out**.)*

### Sequencer & Dual Automation

- **Memory**: 4 Banks (A–D) × 16 Patterns = **64 Patterns** (1–64 steps, `<<`/`>>`, Pattern Follow, Extend `Shift+>>`) + **16 Songs** (chains of up to 16 patterns)
- **Groove & Performance**:
  - `Time Division`: `1/8`, `1/8T`, `1/16`, `1/16T`, `1/32`
  - **Polyrhythm**: independent track length per instrument
  - **Swing** (`50–75%`, global & per track) + **Shift Timing** (`-50%` to `+50%` per step or track)
  - **Random** (`0–100%`, global & per track + Step-Repeat Randomizer)
  - **Touch-Strip**: **Roller** (live & rec), **Looper** (preserving underlying song timeline), and **Step Repeat** (`1–4`)
- **DAW Automation (AUv3 & VST3)**: all sound knobs (rampable) and state switches are exposed via `AUParameterTree` / VST3 parameters in Logic Pro, Ableton Live, GarageBand, Reason, Reaper, etc.
- **Internal Step Parameter Locks**: press **`'`** (EN) / **`Ä`** (DE) or right-click any step to lock any parameter or switch on that step (cyan ring & step badge). On the next unlocked step, the voice seamlessly returns to the live/automated value.

### 100% Arturia DrumBrute Impact MIDI Compatibility

Default MIDI note mapping matches the Arturia DrumBrute Impact 1:1 (freely editable under **Setup & Keys → MIDI Drum Map**):

| Instrument | Normal Note | Color Note |
|---|---|---|
| Kick | `36` (C1) | `48` (C2) |
| Snare 1 | `37` (C#1) | `49` (C#2) |
| Snare 2 | `38` (D1) | `50` (D2) |
| Tom Hi | `39` (D#1) | `51` (D#2) |
| Tom Low | `40` (E1) | `52` (E2) |
| Cymbal | `41` (F1) | `53` (F2) |
| Cowbell | `42` (F#1) | `54` (F#2) *(DrumSoup extension)* |
| Closed Hat | `43` (G1) | `55` (G2) |
| Open Hat | `44` (G#1) | `56` (G#2) |
| FM Drum | `45` (A1) | `57` (A2) |

- **Accent**: triggered automatically at MIDI velocity `≥ 110` (configurable)
- **Touch-Strip Roller/Looper**: MIDI **CC #9** (`0–24` Off, `25–49` 1/4, `50–74` 1/8, `75–99` 1/16, `100–127` 1/32)
- **MIDI Channel**: defaults to `Omni` (or selectable channel `1–16`)

### VST3 build

The macOS VST3 uses the same DSP and editor as Standalone and AUv3. Build the universal plug-in and run its validator using the [VST3 build instructions](VST3/README.md).

### Multilingual UI, Keyboard Layouts & Key-Learn

Toggle keyboard capture anytime in the top bar (**KEYS EN / DE / OFF**) when working inside a DAW. Switch UI language, keyboard layout, and per-layout **Key-Learn** live under **SETUP & KEYS**.

| Section | English (QWERTY) | German (QWERTZ) | Function |
|---|---|---|---|
| **10 Drum Pads** | `A S D F G H J K L ;` | `A S D F G H J K L Ö` | Kick, Sn1, Sn2, TomH, TomL, Cym, Cow, CH, OH, FM |
| **Play Modifiers** | `Shift` / `Option (Alt)` / `Ctrl` + Pad | `Shift` / `Option (Alt)` / `Ctrl` + Pad | Accent / Color / Silent track select |
| **Transport** | `Space` · `⏎` · `R` (`⇧R`) · `T` | `Leertaste` · `⏎` · `R` (`⇧R`) · `T` | Play/Pause · Stop (3× All Notes Off) · Record (Unquant.) · Tap Tempo |
| **Modes** | `Z` `X` `C` (`⇧C`) · `V` `B` `N` | `Y` `X` `C` (`⇧C`) · `V` `B` `N` | Step · Accent · Color (Lock) · Pattern · Bank · Song |
| **Mix & FX** | `M` (`⇧M`) · `,` (`⇧,`) · `.` · `/` | `M` (`⇧M`) · `,` (`⇧,`) · `.` · `-` | Mute (Clear) · Solo (Clear) · Metronome · Master Distortion |
| **Pattern & Strip** | `Q` `W` (`⇧W`) · `E` (`⇧E`) · `Y` (`⇧Y`) · `U I O P` · `[` | `Q` `W` (`⇧W`) · `E` (`⇧E`) · `Z` (`⇧Z`) · `U I O P` · `Ü` | `<<` / `>>` (Extend) · Follow (Copy) · Roller/Looper (Poly) · Touch-Strip · Last Step |
| **Focus & P-Lock** | `Ctrl+Tab` · `←/→` · `↑/↓` (`⇧` fine) · `1–8` (`⌥1–8`) · `'` | `Ctrl+Tab` · `←/→` · `↑/↓` (`⇧` fein) · `1–8` (`⌥1–8`) · `Ä` | Cycle focus zone · Select · Adjust · Steps 1–16 · Parameter-Lock mode |

#### Adding a New Language or Keyboard Layout (ES, FR, IT, SV, PL, …)

Both UI languages and keyboard layouts are **auto-discovered** at startup from bundled JSON folders — **no Swift code changes needed**:

1. **New UI Language**: copy `Shared/Resources/Locales/en.json` to e.g. `Shared/Resources/Locales/es.json` (`fr.json`, `it.json`, `sv.json`, `pl.json`, …), update `_meta` (`code`, `name`, `nativeName`, `defaultKeyLayout`) and translate the strings. Missing keys automatically fall back to English.
2. **New Keyboard Layout**: copy `Shared/Resources/KeyLayouts/en-qwerty.json` to e.g. `Shared/Resources/KeyLayouts/fr-azerty.json` or `es-qwerty.json`, adjust `id`, `name`, `shortCode`, `keyCodeFallbacks` (for macOS Option-modifier safety), and `bindings`.
3. Rebuild — the new language and layout appear automatically in **Setup & Keys**!

### macOS installers

All packages require macOS 14 or later. Universal packages contain both `arm64` and `x86_64`. Apple Silicon packages contain only `arm64`. Both downloads in a row use the same installation path.

| Format | Universal | Apple Silicon only |
| --- | --- | --- |
| Standalone + AUv3 | [Download](https://github.com/andreaslangsays/drumsoup/releases/download/v0.3.3/DrumSoup-Impact-0.3.3-macOS-local.pkg) | [Download](https://github.com/andreaslangsays/drumsoup/releases/download/v0.3.3/DrumSoup-Impact-0.3.3-macOS-arm64-local.pkg) |
| VST3 | [Download](https://github.com/andreaslangsays/drumsoup/releases/download/v0.3.3/DrumSoup-Impact-VST3-0.3.3-macOS-local.pkg) | [Download](https://github.com/andreaslangsays/drumsoup/releases/download/v0.3.3/DrumSoup-Impact-VST3-0.3.3-macOS-arm64-local.pkg) |

Open the installed app once before launching your AU host. For VST3, rescan your host’s plug-ins after installation.

The linked packages are unsigned development installers. For distribution, use a Developer ID–signed, notarized package.

Build either development package from this checkout:

```bash
./Scripts/build_installer.sh --local --au --universal
./Scripts/build_installer.sh --local --vst3 --universal
./Scripts/build_installer.sh --local --au --arm64
./Scripts/build_installer.sh --local --vst3 --arm64
```

`./Scripts/install.sh` builds and opens the Standalone + AUv3 development package.

#### Build a distribution package

Set `DRUMSOUP_APPLICATION_IDENTITY` and `DRUMSOUP_INSTALLER_IDENTITY` to the full names of the Developer ID Application and Developer ID Installer identities in your keychain. Set `DRUMSOUP_NOTARY_PROFILE` to the profile stored with `xcrun notarytool store-credentials`. Then run:

```bash
./Scripts/build_installer.sh --release --au
./Scripts/build_installer.sh --release --vst3
```

The release script defaults to Universal. Pass `--arm64` as the third argument for an Apple Silicon package. The script signs the bundles with Hardened Runtime, signs the package, and submits it to Apple’s notary service. It writes the package to `dist/` after stapling and verification.

#### Using in your DAW
- **AUv3** — AU Instruments → DrumSoup → DrumSoup Impact.
- **VST3** — DrumSoup Impact in the host’s VST3 instrument browser.

Both formats offer a main stereo mix and nine optional stereo outputs.

Manual Audio Unit validation:
```bash
auval -v aumu drsp DrSp
```

### Development, Architecture & Tests

```text
DrumSoup/
├── CMakeLists.txt      # CMake build for the macOS VST3 plug-in, smoke test & C++ core tests
├── Shared/
│   ├── DSP/            # C++20 realtime synthesis (10 voices), 64-step sequencer, P-Locks, ObjC++ bridge
│   ├── AudioUnit/      # AUv3 AUAudioUnit, 88-parameter AUParameterTree, AUViewController
│   ├── Model/          # DrumSoupStore, isolated DrumSoupTelemetry, LocalizationManager, KeyboardController
│   ├── Resources/
│   │   ├── Locales/    # JSON locale catalogs (de.json, en.json, extensible for es/fr/it/sv/pl …)
│   │   └── KeyLayouts/ # JSON keyboard layouts (de-qwertz.json, en-qwerty.json, extensible …)
│   └── UI/             # SwiftUI Groovebox interface & GPU Canvas encoders
├── DrumSoupApp/        # macOS Standalone host (AVAudioEngine + AVAudioSourceNode + CoreMIDI) & AppIcon.icns
├── DrumSoupAU/         # AUv3 Instrument Extension (aumu / drsp / DrSp)
├── VST3/               # macOS VST3 Instrument processor, Cocoa SwiftUI editor & SDK smoke tests
├── DrumSoupTests/      # XCTest and portable C++ render regression tests
├── Installer/          # macOS .pkg Distribution, HTML screens & postinstall AUv3 registration
├── Scripts/            # Xcode project generator, Installer launcher & .pkg builder
└── docs/               # Documentation and app screenshot
```

Run unit tests:
```bash
python3 Scripts/generate_xcodeproj.py
xcodebuild -project DrumSoup.xcodeproj -scheme DrumSoup -configuration Debug ONLY_ACTIVE_ARCH=YES test
```

### License & Disclaimer

Licensed under the **GNU General Public License v3.0 (GPLv3)** — see [LICENSE](LICENSE).

*Disclaimer: DrumSoup Impact is an independent open-source project and is not affiliated with, endorsed by, or officially connected to Arturia SA. "DrumBrute Impact" is a registered trademark of Arturia SA.*

---

<a id="deutsch"></a>

## 🇩🇪 Deutsch &nbsp;<sup><a href="#english">↑ English</a></sup>

**DrumSoup Impact** ist eine freie, native macOS-App samt **Audio Unit v3 (AUv3)**- und **VST3**-Instrument-Plug-ins – konzipiert als liebevoll-ironische virtuelle Hommage an den **Arturia DrumBrute Impact**, aber konsequent weitergedacht für die DAW-Welt:

- **Alle 10 Drum-Stimmen komplett unabhängig bearbeitbar** – getrennte Regler für Tom Hi & Tom Low sowie Cymbal & Cowbell plus erweiterte Klangparameter, bei am Original orientierter Regler-Reihenfolge und Klangcharakteristik
- **Doppelte Automatisierung**: Alle Regler *und* Schalter (Color, Mute, Solo, Distortion On, Touch-Strip, Bank/Pattern/Song, Polyrhythm) als echte **DAW-Parameter (AUv3 & VST3)** automatisierbar **plus** interne **Step Parameter Locks** direkt im Sequenzer
- **100 % MIDI-kompatibel zum Arturia DrumBrute Impact** – bestehende Hardware-MIDI-Aufnahmen können einfach auf eine DrumSoup-Impact-Spur gezogen werden
- **Mehrsprachig & internationale Tastaturlayouts (JSON-basiert)**: Ab Werk **Deutsch (DE / QWERTZ)** und **Englisch (EN / QWERTY)** inkl. freiem **Key-Learn** pro Layout; weitere Sprachen & Layouts (ES, FR-AZERTY, IT, SV, PL …) lassen sich ohne Swift-Code als einfache JSON-Dateien ergänzen
- **Modernes Groovebox-UI** mit GPU-beschleunigten Encodern, OLED-Live-Visualizer, ruckelfreier 45-Hz-Step-Animation (auch während Reglerbewegungen) und **10-Bus-Multi-Out** (Erweiterter Einzelausgangs-Modus oder Classic Hardware-Hommage)

### Die 10 unabhängigen analogen Stimmen (C++20 Echtzeit-DSP)

Alle Klänge werden komplett synthetisch in Echtzeit berechnet (keine Samples), sodass jede Reglerbewegung, DAW-Automation und jeder Parameter Lock unmittelbar und stufenlos greift.

| # | Instrument | Taste (DE / EN) | Regler *(Original-Reihe oben)* | Color-Effekt | Besonderheiten |
|---|---|---|---|---|---|
| 1 | **Kick** | `A` / `A` | `Decay`, `Pitch`, `Punch`, `Sub`, `Level` | **Drive** | Eigener Overdrive vor dem Mix (auch auf Kick Einzelausgang) |
| 2 | **Snare 1** | `S` / `S` | `Decay`, `Tone/Snap`, `Pitch`, `Level` | **Body** | Dual-Resonator-Kessel + Snap mit echtem 0–100 % Tone↔Snap-Crossfade |
| 3 | **Snare 2** | `D` / `D` | `Decay`, `Tone`, `Pitch`, `Level` | **Clap** | Weiter dunkel→hell Filtersweep; Color schaltet auf 4-Burst-Handclap um |
| 4 | **Tom Hi** | `F` / `F` | `Pitch`, `Decay`, `Sweep`, `Level` | **Decay+** | Komplett getrennt von Tom Low |
| 5 | **Tom Low** | `G` / `G` | `Pitch`, `Decay`, `Sweep`, `Level` | **Decay+** | Komplett getrennt von Tom Hi |
| 6 | **Cymbal** | `H` / `H` | `Cym Decay`, `Tone`, `Pitch`, `Level` | **Cym Tone** | 6-Oszillator-Metall-Cluster + dunkel→hell Tilt-/Lowpass-Tone |
| 7 | **Cowbell** | `J` / `J` | `Pitch`, `Decay`, `Tone`, `Level` | **Ring** | Bandpass mit betontem Oberton und optionalem DrumSoup-Ring/Grit |
| 8 | **Closed Hat** | `K` / `K` | `Hats Tone`, `Decay`, `Metal`, `Level` | **CH Decay** | Schneidet Open Hat authentisch ab (**Choke**) |
| 9 | **Open Hat** | `L` / `L` | `OH Decay`, `Tone Trim`, `Metal`, `Level` | **Harmonics** | Hats Tone wirkt auf beide Hi-Hats. Tone Trim korrigiert nur die Open Hat. |
| 10 | **FM Drum** | `Ö` / `;` | `Mod Pitch`, `FM Amt`, `Decay`, `Carrier`, `Grit`, `Level` | **Pitch Env** | 2-Op-FM von 4,5 Hz Geigen-Vibrato bis 3,4 kHz Metall-Percussion + Pitch-Drop |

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

### Sequenzer & Doppelte Automatisierung

- **Speicher**: 4 Bänke (A–D) × 16 Patterns = **64 Patterns** (1–64 Steps, `<<`/`>>`, Pattern Follow, Extend `Shift+>>`) + **16 Songs** (Ketten aus bis zu 16 Patterns)
- **Groove & Variation**:
  - `Time Division`: `1/8`, `1/8T`, `1/16`, `1/16T`, `1/32`
  - **Polyrhythmus**: eigene Spurlänge pro Instrument
  - **Swing** (`50–75 %`, Global & pro Spur) + **Shift Timing** (`-50 %` bis `+50 %` pro Step oder Spur)
  - **Random** (`0–100 %`, Global & pro Spur + Step-Repeat-Randomizer)
  - **Touch-Strip**: **Roller** (Live & Rec), **Looper** (mit weiterlaufendem Song-Timing) und **Step Repeat** (`1–4`)
- **DAW-Automation (AUv3 & VST3)**: Alle Klangregler (samplegenau rampbar) sowie alle Zustandsschalter sind über den `AUParameterTree` bzw. als VST3-Parameter in Logic Pro, Ableton Live, GarageBand, Reason, Reaper & Co. automatisierbar.
- **Interne Step Parameter Locks**: Mit **`Ä`** (DE) bzw. **`'`** (EN) oder Rechtsklick auf einen Step beliebige Klangparameter und Schalter pro Step locken (cyanfarbener Ring am Regler & Indikator am Step). Beim nächsten ungelockten Step kehrt der Klang nahtlos auf den aktuellen Basis-/Automationswert zurück.

### VST3-Build

Das macOS-VST3 nutzt dieselbe Sound-Engine und Oberfläche wie Standalone und AUv3. Die [VST3-Build-Anleitung](VST3/README.md) beschreibt den Universal-Build und die Validierung.

### 100 % Arturia DrumBrute Impact MIDI-Kompatibilität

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

### Mehrsprachigkeit, Tastaturlayouts & Key-Learn

Über den Schalter **TASTEN DE / EN / AUS** in der Kopfzeile lässt sich die Tastatursteuerung im DAW-Betrieb jederzeit aktivieren oder freigeben. Sprache, Tastaturlayout und freie **Key-Learn**-Belegungen lassen sich jederzeit live unter **SETUP & TASTEN** umschalten.

#### Neue Sprache oder Tastaturlayout hinzufügen (ES, FR, IT, SV, PL …)

Sowohl UI-Sprachen als auch Tastaturlayouts werden beim Start **automatisch** aus den JSON-Ordnern im App- und AUv3-Bundle geladen – **ohne eine einzige Zeile Swift-Code zu ändern**:

1. **Neue UI-Sprache**: Kopiere `Shared/Resources/Locales/en.json` nach z. B. `Shared/Resources/Locales/es.json` (`fr.json`, `it.json`, `sv.json`, `pl.json` …) und passe `_meta` sowie die Texte an. Fehlende Schlüssel fallen automatisch auf Englisch zurück.
2. **Neues Tastaturlayout**: Kopiere `Shared/Resources/KeyLayouts/en-qwerty.json` nach z. B. `Shared/Resources/KeyLayouts/fr-azerty.json` oder `es-qwerty.json` und passe `id`, `name`, `shortCode`, `keyCodeFallbacks` und `bindings` an.
3. Neu bauen – Sprache und Layout erscheinen sofort automatisch unter **Setup & Tasten**!

### macOS-Installer

Alle Pakete setzen macOS 14 oder neuer voraus. Die Universal-Pakete enthalten `arm64` und `x86_64`. Die Apple-Silicon-Pakete enthalten ausschließlich `arm64`. Beide Downloads einer Zeile verwenden denselben Installationspfad.

| Format | Universal | Nur Apple Silicon |
| --- | --- | --- |
| Standalone + AUv3 | [Download](https://github.com/andreaslangsays/drumsoup/releases/download/v0.3.3/DrumSoup-Impact-0.3.3-macOS-local.pkg) | [Download](https://github.com/andreaslangsays/drumsoup/releases/download/v0.3.3/DrumSoup-Impact-0.3.3-macOS-arm64-local.pkg) |
| VST3 | [Download](https://github.com/andreaslangsays/drumsoup/releases/download/v0.3.3/DrumSoup-Impact-VST3-0.3.3-macOS-local.pkg) | [Download](https://github.com/andreaslangsays/drumsoup/releases/download/v0.3.3/DrumSoup-Impact-VST3-0.3.3-macOS-arm64-local.pkg) |

Öffne die installierte App einmal, bevor du deine AU-DAW startest. Starte für VST3 nach der Installation den Plug-in-Scan in deiner DAW neu.

Die verlinkten Pakete sind unsignierte Entwicklungs-Installer. Verwende zur Weitergabe ein mit Developer ID signiertes und notarisiertes Paket.

So baust du die Entwicklungspakete aus diesem Checkout:

```bash
./Scripts/build_installer.sh --local --au --universal
./Scripts/build_installer.sh --local --vst3 --universal
./Scripts/build_installer.sh --local --au --arm64
./Scripts/build_installer.sh --local --vst3 --arm64
```

`./Scripts/install.sh` baut und öffnet das Entwicklungspaket für Standalone und AUv3.

#### Paket zur Weitergabe bauen

Setze `DRUMSOUP_APPLICATION_IDENTITY` und `DRUMSOUP_INSTALLER_IDENTITY` auf die vollständigen Namen der Developer-ID-Application- und Developer-ID-Installer-Identitäten in deinem Schlüsselbund. Setze `DRUMSOUP_NOTARY_PROFILE` auf das mit `xcrun notarytool store-credentials` gespeicherte Profil. Führe dann den Release-Build aus:

```bash
./Scripts/build_installer.sh --release --au
./Scripts/build_installer.sh --release --vst3
```

Das Skript baut standardmäßig Universal-Pakete. Für ein reines Apple-Silicon-Paket gib `--arm64` als drittes Argument an. Das Skript signiert die Bundles mit Hardened Runtime, signiert das Paket und reicht es bei Apple zur Notarisierung ein. Nach dem Anheften und Prüfen des Tickets schreibt es das Paket nach `dist/`.

#### Nutzung in deiner DAW
- **AUv3** — AU-Instrumente → DrumSoup → DrumSoup Impact.
- **VST3** — DrumSoup Impact in der VST3-Instrumentenliste der DAW.

Beide Formate bieten einen Stereo-Hauptmix und neun optionale Stereo-Einzelausgänge.

### Lizenz & Hinweis

Dieses Projekt steht unter der **GNU General Public License v3.0 (GPLv3)** – siehe [LICENSE](LICENSE).

*Hinweis: DrumSoup Impact ist ein unabhängiges Open-Source-Projekt und steht in keiner geschäftlichen oder offiziellen Verbindung zur Arturia SA. „DrumBrute Impact“ ist eine eingetragene Marke von Arturia SA.*
