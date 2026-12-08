# ``SF2Lib``

Read SoundFont 2 (SF2) files and render audio from them in real time.

## Overview

SF2Lib parses SF2 files that comply with the [SoundFont 2.01 specification](https://github.com/bradhowes/SF2Lib/blob/main/SoundFont%20Spec%202.01.pdf)
and contains a real-time synthesizer that renders audio samples from MIDI events. It is written in C++23 and shipped
as a Swift package made up of these libraries:

- term SF2File: Loads an SF2 file according to the RIFF container definitions in the spec (`SF2::IO`) and exposes the
  spec entities such as presets, instruments, zones, generators and modulators (`SF2::Entity`).
- term SF2Lib: The rendering engine (`SF2::Render`), including voices, envelopes, LFOs, the low-pass filter and the
  MIDI state that controls them (`SF2::MIDI`).
- term SF2Util: DSP lookup tables and value conversions used by the other libraries (`SF2::DSP`).
- term Engine: Wrappers that use Swift/C++ bridging annotations so that Swift code can drive the engine (`SF2Engine`).

The main client is an AUv3 instrument, so the render path runs on a real-time audio thread. Functions suffixed `_RT`
are meant to be called from that thread and do not allocate memory, take locks or perform file I/O.

The library does not contain chorus or reverb effects. Instead, the engine renders into a mixer with a main *dry* bus
plus two effect-send busses whose levels follow the `chorusEffectSend` and `reverbEffectSend` generators.

## Topics

### Rendering

- ``SF2/Render/Engine/Engine``
- ``SF2/Render``
- ``SF2/MIDI``

### Loading SF2 Files

- ``SF2/IO/File``
- ``SF2/IO``
- ``SF2/Entity``

### Utilities

- ``SF2/DSP``

### Swift Interface

- ``SF2Engine``
- ``SF2FileInfo``
- ``SF2PresetInfo``

### Namespaces

- ``SF2``
