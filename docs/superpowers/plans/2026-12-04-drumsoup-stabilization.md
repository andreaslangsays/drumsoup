# DrumSoup stabilization and VST3 implementation plan

**Goal** — preserve existing sessions and sound while making Standalone, AUv3 and VST3 dependable.

**Architecture** — keep the C++ voices and explicit parameter addresses. Share validated state, transport, event dispatch and bus routing across adapters. Give the render thread exclusive access to voices and clocks.

**Target** — macOS 14+, arm64 and x86_64. C++20, Objective-C++, SwiftUI, XCTest, CMake and Steinberg VST3 SDK.

## Work and acceptance

- [x] Add regression tests for preset validation and sparse state roundtrips. Validate external input before committing state, preserve historical version 1 saves, bound JSON import and preserve the saved bank baseline.
- [x] Add offline render tests for Note On offsets, automation, host seek, microtiming, mute and P-Locks. Define ordered render events and update AU/Standalone adapters. Move external trigger/control changes into fixed-capacity queues and make pattern edits visible at a safe synchronization point. Instrument queue overflow and test conformance with varied block sizes.
- [x] Verify stand-alone CoreMIDI traversal and AU buffer/format negotiation. Keep host and internal time domains explicit.
- [x] Add accessibility, editor focus and release handling, compact layout, undo and error feedback without changing existing drum mappings.
- [x] Build both universal development packages, verify their payloads, and link them in the README.
- [ ] Verify the Developer ID, notarization and clean-system installs with distribution packages.
- [x] Build the VST3 instrument against the shared DSP and state implementation. Validate MIDI offsets, stems, editor lifecycle, automation, recall and AU/VST3 render parity with the SDK host.
- [ ] Complete the DAW matrix and test on a physical Intel Mac.
- [x] Run the render headroom and timing probes, run the full automated suite and review the diff. Record external checks below.


## Verification

- Xcode ran 23 XCTest cases with zero failures for each architecture on macOS 26.7.3. The Intel build executed under Rosetta.
- Apple `auval` passed from native and translated host processes. Logic Pro listed DrumSoup and opened its AU editor during a separate registration smoke check.
- The Steinberg validator passed 47 tests on both native and translated hosts. CTest passed the portable DSP and SDK-host smoke tests, including the shared CoreMIDI packet parser.
- Thread Sanitizer reported no races in the automated parallel DSP stress tests. The synthetic overload deliberately produced more commands than the bounded queue accepts. Render timing measurements depend on host load and are observations rather than latency guarantees.
- Both development installers expand to universal bundles with valid local signatures and Hardened Runtime. The packages use macOS 14 as their minimum and are unsigned.
- Distribution signing and notarization require Developer ID identities and a notary profile. The DAW matrix still needs end-to-end sessions in two VST3 DAWs, physical Intel hardware, and clean-system installation. VoiceOver speech and listening comparisons against hardware remain open.
