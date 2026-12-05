# DrumSoup stabilization and VST3 implementation plan

**Goal** — preserve existing sessions and sound while making Standalone, AUv3 and VST3 dependable.

**Architecture** — keep the C++ voices and explicit parameter addresses. Share validated state, transport, event dispatch and bus routing across adapters. Give the render thread exclusive access to voices and clocks.

**Target** — macOS 14+, arm64 and x86_64. C++20, Objective-C++, SwiftUI, XCTest, CMake and Steinberg VST3 SDK.

## Work and acceptance

- [x] Add regression tests for preset validation and sparse state roundtrips. Validate external input before committing state, preserve historical version 1 saves, bound JSON import and preserve the saved bank baseline.
- [x] Add offline render tests for Note On offsets, automation, host seek, microtiming, mute and P-Locks. Define ordered render events and update AU/Standalone adapters. Move external trigger/control changes into fixed-capacity queues and make pattern edits visible at a safe synchronization point. Instrument queue overflow and test conformance with varied block sizes.
- [x] Verify stand-alone CoreMIDI traversal and AU buffer/format negotiation. Keep host and internal time domains explicit.
- [x] Add accessibility, editor focus and release handling, compact layout, undo and error feedback without changing existing drum mappings. Accessibility verification is outside the acceptance scope at the project owner's request.
- [x] Build Universal and Apple Silicon development installers for Standalone + AUv3 and VST3, verify their payloads, and link them in the README.
- [x] Build the VST3 instrument against the shared DSP and state implementation. Validate MIDI offsets, stems, editor lifecycle, automation, recall and AU/VST3 render parity with the SDK host.
- [x] Verify Standalone, AUv3 in Logic Pro and VST3 in Reason 14 on the project owner's Apple Silicon Mac.
- [x] Run the render headroom and timing probes, run the full automated suite and review the diff. Record external checks below.


## Verification

- Xcode ran 24 XCTest cases with zero failures for each architecture on macOS 26.7.3. The Intel build executed under Rosetta.
- Apple `auval` passed from native and translated host processes. Logic Pro listed DrumSoup and opened its AU editor during a separate registration smoke check.
- In Logic Pro 13.0 on Apple Silicon, Kick step 4 and a 64% Kick Decay were saved in an AUv3 project. Previously the editor showed the default 45% on reopening, although both the saved file and the restored engine held 64%. After the fix, the reopened editor showed both step 4 active and 64% decay. The regression test also refreshes the pattern before the next editor poll to cover that host event order.
- The standalone AU host probe passed for `arm64` and `x86_64` under Rosetta. It loads the registered AU out of process through AVAudioEngine, requests its editor, checks the ten-bus layout, restores the master parameter and renders a kick at sample 128 in the mix and its isolated stem at 48 kHz. A snare produces silence on the kick stem.
- At 48 kHz and 2.40 kHz oscillator frequency, the band-limited square wave reduced energy outside its five in-band odd harmonics from −13.76 dBc to −29.85 dBc. Relative to commit `d84da9b`, the RMS change across 20 deterministic single hits (ten voices, normal and Color, 8192 frames, velocity 0.9) ranged from −0.27 dB to 0.00 dB. This checks digital render behavior and level preservation. The hardware listening comparison remains open.
- The Steinberg validator passed 47 tests on both native and translated hosts. CTest passed the portable DSP and SDK-host smoke tests, including the shared CoreMIDI packet parser. The SDK-host probe verified all nine auxiliary stereo outputs in offline processing, including both hi-hat notes on the shared stem, and a backward host cycle jump. The Universal installer payload passed on native and translated hosts, and the Apple Silicon installer payload passed natively.
- The SDK host loaded two VST3 instances concurrently. Restoring the first instance's muted state preserved the second instance's master level. The second instance stayed silent while only the first received a note and produced stereo audio when it received its own note. In Reason 14.1 on Apple Silicon, a test project containing two instances of the installed VST3 0.3.0 retained their separate kick patterns after saving, closing and reopening. The first instance had step 2 on and step 3 off, and the second retained the inverse.
- Reason 14.1 (build 20457) scanned the Apple Silicon VST3 package payload from the user plug-in folder, loaded it as an instrument and opened the editor. An added kick step survived saving, closing and reopening a separate Reason project. With DrumSoup set to DAW Host Clock, Reason showed signal on the DrumSoup instrument channel during transport playback.
- In Reason's rack, the rear panel exposes all nine optional stereo pairs (outputs 3/4 through 19/20). Under Optional Inputs & Outputs, the context menu on output 3 assigned the kick stereo pair to a new mixer channel and cabled both sides while keeping outputs 1/2 on their original channel. On Apple Silicon with VST3 0.3.0, two 44.1 kHz stereo Kick 3/4 bounces with dither disabled matched exactly across the first two bars (352,800 PCM sample values) with the other drums enabled and with the kick soloed inside DrumSoup. The main-mix control retained other drums at −12.04 dBFS RMS in bar three while the kick was muted. The exported kick tail decayed to −50.36 dBFS RMS over that bar's final sixteenth, and the two bounces differ in that bar because the instrument gives Solo precedence over Mute. The SDK host verifies isolation for all nine auxiliary pairs.
- Reason listed DrumSoup's VST3 parameters and accepted a four-bar Master Level automation clip from 2% to 87%. At the start of the clip, the plug-in editor showed 2% instead of its original 85%. Reason exported the four-bar loop as an eight-second stereo AIFF at 44.1 kHz. The RMS level rose from −40.70 dBFS in bar one to −12.29 dBFS in the ramp bar and −7.94 and −7.71 dBFS in bars three and four. The offline bounce verifies that Reason automation changes the rendered signal. The SDK host also verifies the master-level ramp against rendered audio.
- Thread Sanitizer reported no races in the automated parallel DSP stress tests. The synthetic overload deliberately produced more commands than the bounded queue accepts. Render timing measurements depend on host load and are observations rather than latency guarantees.
- The Universal packages contain `arm64` and `x86_64`. The two additional Apple Silicon packages contain only `arm64` and declare only `arm64` in the Installer metadata. All four have a macOS 14 minimum, are unsigned as installer packages and contain locally signed bundles with Hardened Runtime. The packaged Apple Silicon builds passed the AU host probe and VST3 smoke test plus their respective validators.
- Version 0.3.2 was tested on a MacBookPro18,3 with macOS 26.7.3. Standalone played and stopped a pattern from the Apple Silicon installer payload. Logic Pro 13.0 reopened the AUv3 test project with Kick step 4 on and 64% Kick Decay. Reason 14.1 loaded the Apple Silicon VST3 payload from the user plug-in folder, opened its editor and applied the saved 2% Master Level automation at the clip start. The SDK host passed against the Apple Silicon VST3 payload natively and the Universal payload under Rosetta.

## Outside local acceptance

The project owner limited acceptance to the current Mac. Qualification on a physical Intel Mac, another VST3 DAW, a clean system with Developer ID-signed and notarized packages, and a listening comparison against external hardware are outside this run. The available Apple Development identity is distinct from the Developer ID Application and Installer identities needed for distribution.


### Repeat the installed AU host probe

With the current AU registered, compile the standalone host for the architecture under test. On Apple Silicon, the Intel test requires Rosetta.

```sh
probe_dir="$(mktemp -d)"
for architecture in arm64 x86_64; do
    xcrun swiftc -parse-as-library DrumSoupTests/AUOfflineHost.swift \
        -target "${architecture}-apple-macos14.0" -o "${probe_dir}/au-host-${architecture}"
    arch "-${architecture}" "${probe_dir}/au-host-${architecture}"
done
```
