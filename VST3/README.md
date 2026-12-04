# DrumSoup VST3 for macOS

DrumSoup Impact is a VST3 instrument on macOS 14 and later. It has a MIDI
input, a main stereo mix, nine optional stereo outputs and the same SwiftUI
editor and C++ DSP as the Audio Unit. The VST3 component implements its
processor and edit controller together, so its editor can work with the same
state instance. It uses separate VST3 class and bundle identifiers.

## Build and validate

An Xcode installation, CMake 3.25 or newer, and Git are required. Run from the
repository root.

```sh
cmake -S . -B build/vst3 -G Xcode
cmake --build build/vst3 --config Release --target DrumSoupVST3 drumsoup-vst3-smoke drumsoup_core_tests
ctest --test-dir build/vst3 -C Release --output-on-failure
```

CMake fetches the pinned Steinberg VST3 SDK 3.8.1. An existing complete SDK
checkout can be supplied with `-DDRUMSOUP_VST3_SDK_ROOT=/path/to/sdk`.
The release bundle is `build/vst3/VST3/Release/DrumSoup.vst3`. It includes
both Apple Silicon and Intel architectures. The build runs the Steinberg
validator and leaves the system's plug-in directories untouched.

The smoke test loads the built bundle in an independent SDK host. It checks
MIDI onset position, all nine auxiliary stereo outputs in offline mode, the
master-level automation ramp, component-state recall and the Cocoa editor’s
attachment, resizing and removal. It compares the kick output to the AU adapter
using the same sample rate, timestamp and note. It also checks the host context
requirements and verifies the sequencer fires step zero after a backward cycle
jump. For an optional local DAW test, copy the bundle to
`~/Library/Audio/Plug-Ins/VST3/` and rescan instruments. Verify MIDI and host
transport, loop and seek behavior, automation, offline bounce, each enabled
auxiliary output and project save/reopen with multiple instances before
distributing a build.

The C++ test target can also be built without the SDK or Apple frameworks.

```sh
cmake -S . -B build/core -DDRUMSOUP_BUILD_VST3=OFF
cmake --build build/core
ctest --test-dir build/core --output-on-failure
```

## Installer packages

Build the Universal or Apple Silicon VST3 package from the repository root.

```sh
./Scripts/build_installer.sh --local --vst3 --universal
./Scripts/build_installer.sh --local --vst3 --arm64
./Scripts/build_installer.sh --release --vst3
```

The development installers for [Universal](../dist/DrumSoup-Impact-VST3-0.3.0-macOS-local.pkg) and [Apple Silicon](../dist/DrumSoup-Impact-VST3-0.3.0-macOS-arm64-local.pkg) contain a locally signed plug-in in an unsigned package. The release
command requires the Developer ID identities and notary profile described
in the [main README](../README.md#macos-installers).

The distributed bundle carries the DrumSoup GPLv3 and Steinberg VST3 SDK
MIT license texts.
