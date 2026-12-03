// Copyright © 2022 Brad Howes. All rights reserved.

#pragma once

#include <algorithm>
#include <array>
#include <cmath>

#include "DSPHeaders/Types.hpp"
#include "SF2File/Entity/Generator/Index.hpp"
#include "SF2Lib/MIDI/MIDI.hpp"
#include "SF2Lib/MIDI/Note.hpp"

namespace SF2::MIDI {

/**
 Collection of state values that pertains to a specific MIDI channel. Holds values for general MIDI controllers and for
 continuous controllers (CC). Also provides a way to translate NPRN values into a generator index, which can then be
 used to deposit modulator values for any of the defined sound font generators.
 */
class ChannelState {
public:
  /// Largest value of the 14-bit MIDI v1 pitch wheel. The wheel at rest reports `(maxPitchWheelValue + 1) / 2` (8192).
  inline static const int maxPitchWheelValue = 16'383;

  /**
   Construct new channel.
   */
  ChannelState() noexcept { reset(); }

  ChannelState(ChannelState&&) noexcept = default;

  /// Put channel state in original state.
  void reset() noexcept;

  /**
   Set the pressure for a given note. This should only apply for an actively-playing note, and not a new one which
   should use the velocity component.

   A key or value above 127 is not a MIDI v1 Polyphonic Key Pressure message: it is ignored and `false` is returned.

   @param key the key (note) to set
   @param value the pressure value to record
   @returns `true` if valid and the pressure for the key changed
   */
  bool setNotePressure(int key, uint8_t value) noexcept {
    if (!isValidKey(key) || value > 127) return false;
    auto& entry{notePressureValues_[size_t(key)]};
    if (entry == value) return false;
    entry = value;
    return true;
  }

  /**
   Get the pressure for a given key.

   @param key the key to get
   @returns the current pressure value for a key, or 0 if the key is not a MIDI key
   */
  uint8_t notePressure(int key) const noexcept { return isValidKey(key) ? notePressureValues_[size_t(key)] : 0; }

  /**
   Set the channel pressure.

   @param value the pressure value to record
   */
  void setChannelPressure(uint8_t value) noexcept { channelPressure_ = value; }

  /// @returns the current channel pressure
  uint8_t channelPressure() const noexcept { return channelPressure_; }

  /**
   Set the pitch wheel value. For MIDI v1 this is a 14-bit value [0-16383] and at rest, it should report out a value
   of 8192 (0x2000) which when mapped to bipolar range [-1 - 1) will give 0 as an output value.

   @param value the pitch wheel value
   */
  void setPitchWheelValue(int value) noexcept {
    pitchWheelValue_ = std::clamp(value, 0, maxPitchWheelValue);
  }

  /// @returns the current pitch wheel value
  int pitchWheelValue() const noexcept { return pitchWheelValue_; }

  /**
   Set the pitch wheel sensitivity in semitones. The default is 2, a 2-semitone bend in either direction. This is the
   value of the "pitch wheel sensitivity" modulator source (SF2.01 8.2.1, index 16). Over MIDI it is set with RPN 0
   (see `setContinuousControllerValue`).

   @param value the sensitivity in semitones (0-127)
   */
  void setPitchWheelSensitivity(int value) noexcept { pitchWheelSensitivity_ = value; }

  /**
   Respond to MIDI Reset All Controllers (CC 121) as described by MIDI RP-015: modulation, expression, the pedals
   (64-67), pitch bend, channel and key pressure, and the RPN/NRPN numbers are reset. Bank select, volume, pan, the
   sound and effects controllers, and RPN/NRPN values (e.g. pitch wheel sensitivity) are kept. Controllers RP-015
   lists in neither group (e.g. 2-5, 8-9, 68-69, 80-90) are also kept. Unlike `reset` this is not a power-on reset.
   */
  void resetControllers() noexcept;

  /// @returns the current pitch wheel sensitivity value
  int pitchWheelSensitivity() const noexcept { return pitchWheelSensitivity_; }

  /**
   Set the continuous controller value.

   A controller ID or value above 127 is not a MIDI v1 controller message: it is ignored and `false` is returned. A
   valid value is always recorded, but the change is only reported as meaningful when it can alter a sounding voice:

   - the value of a controller that may be a modulator source (SF2.01 8.2.1) changed, or
   - a Data Entry changed the value of a SoundFont 2.01 NRPN (9.6) or of RPN 0, the pitch wheel sensitivity.

   Bank select, RPN/NRPN selection, LSB values and repeated values therefore return `false`. Pedal state is updated
   either way; callers should compare `pedalState` before and after to act on pedal changes.

   @param id the controller ID
   @param value the value to set for the controller
   @returns `true` if valid and meaningful change
   */
  bool setContinuousControllerValue(MIDI::ControlChange id, uint8_t value) noexcept;

  /**
   Get a continuous controller value.

   @param cc the controller ID to get
   @returns the controller value
   */
  uint8_t continuousControllerValue(MIDI::ControlChange cc) const noexcept {
    return continuousControllerValues_[cc];
  }

  /**
   Get the NRPN value for associated with a generator.

   @param index the generator ID to fetch
   @returns the NRPN value for the generator
   */
  int nrpnValue(Entity::Generator::Index index) const noexcept { return nrpnValues_[index]; }

  /// @returns true if currently decoding a generator index
  bool isActivelyDecoding() const noexcept { return activeDecoding_; }

  /// @returns the currently decoded generator index
  size_t nrpnIndex() const noexcept { return nrpnIndex_; }

  /**
   State of control pedals -- those that have ON/OFF values.
   */
  struct PedalState {
    bool sustainPedalActive{false};
    bool sostenutoPedalActive{false};
    bool softPedalActive{false};
  };

  /// @returns current state of control pedals.
  PedalState pedalState() const noexcept { return pedalState_; }

  void dump() const;

private:
  using ContinuousControllerValues = DSPHeaders::EnumIndexableValueArray<uint8_t, ControlChange, 128>;
  using NotePressureValues = std::array<uint8_t, Note::Max + 1>;

  /// @returns true if `key` is a MIDI key and so a valid index into `notePressureValues_`
  static bool isValidKey(int key) noexcept { return key >= 0 && key <= Note::Max; }

  /// Track SF2 NRPN selection and apply Data Entry values to it. @returns true if an NRPN value changed.
  bool decodeNRPN(MIDI::ControlChange cc, uint8_t value) noexcept;

  /// Apply a Data Entry MSB value to the currently selected RPN, if it is one we support. @returns true if a value
  /// changed.
  bool applyRPNDataEntry(uint8_t value) noexcept;

  ContinuousControllerValues continuousControllerValues_{};
  NotePressureValues notePressureValues_{};
  Entity::Generator::GeneratorValueArray<int> nrpnValues_{};

  uint8_t channelPressure_{0};
  int pitchWheelValue_{0};
  int pitchWheelSensitivity_{2};
  size_t nrpnIndex_{0};
  PedalState pedalState_{false, false, false};
  bool activeDecoding_{false};

  /// True if an RPN was selected more recently than an NRPN, and is not the "RPN null" (127/127). Unlike NRPN decoding,
  /// unrelated controllers do not clear this: an RPN stays selected until another RPN or NRPN is selected.
  bool rpnSelected_{false};
};

} // namespace SF2::MIDI
