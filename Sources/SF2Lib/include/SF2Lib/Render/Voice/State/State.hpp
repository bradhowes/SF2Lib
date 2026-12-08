// Copyright © 2022, 2026 Brad Howes. All rights reserved.

#pragma once

#include <algorithm>
#include <array>
#include <numeric>
#include <vector>

#include "SF2File/Entity/Generator/Generator.hpp"
#include "SF2File/Entity/Generator/Index.hpp"
#include "SF2Lib/MIDI/ChannelState.hpp"
#include "SF2Lib/Render/Voice/State/GenValue.hpp"
#include "SF2Lib/Render/Voice/State/Modulator.hpp"

namespace SF2::Render::Zone {
class Instrument;
class Preset;
}

namespace SF2::Render::Voice::State {

class Config;

/**
 Generator values for a rendering voice. Most of the values originally come from generators defined in an SF2
 instrument or preset entity, with default values used if not explicitly set. Values can change over time via one or
 more modulators being applied to them, but the internal state is always read-only during the life of a Voice to which
 it uniquely belongs.

 The intent for the `State` class is to treat it just as a collection of generator values, and to let other classes
 perform transformations on the values held here. As such, generator-specific functionality should not exist here but
 in function-specific classes such as Envelope::Generator or Voice::Sample::Pitch.

 State values can also change due to external MIDI events via MIDI CC mappings through defined modulators. Further,
 state values can change due to AUParameterTree changes, with values changed by a UI control or by MIDI event mapping.

 Remember that this is a per-voice setting, and each voice only operates with one SF2 instrument. This makes it somewhat
 tedious right now to manipulate a generator like the VCA attack across all instruments assigned to a key.
 */
class State
{
public:
  using Amount = Entity::Generator::Amount;
  using Index = Entity::Generator::Index;
  using Definition = Entity::Generator::Definition;

  struct Tester;
  friend struct Tester;

  /// Number of modulators each voice has room for before installing one would allocate
  static constexpr size_t modulatorReserve = 64;

  /**
   Create new state vector with a given sample rate.

   @param sampleRate the sample rate of audio being rendered
   */
  State(Float sampleRate = 0_F) noexcept : sampleRate_{sampleRate}, eventKey_{}, eventVelocity_{}
  {
    // Reserve room for the default modulators plus the usual instrument and preset ones, so that configuring a voice
    // on the render thread does not normally allocate.
    modulators_.reserve(modulatorReserve);
    clear();
  }

  /**
   Create new state vector for testing purposes.

   @param sampleRate the sample rate of audio being rendered
   @param key the MIDI key to use
   @param velocity the MIDI velocity to use
   */
  State(Float sampleRate, int key, int velocity = 64) noexcept
  : sampleRate_{sampleRate}, eventKey_{key}, eventVelocity_{velocity}
  {
    modulators_.reserve(modulatorReserve);
    clear();
  }

  /// Allow move operations during construction to support std::vector
  State(State&&) noexcept = default;

  /**
   Set the sample rate to use for rendering

   @param sampleRate new value to use.
   */
  void setSampleRate(Float sampleRate) noexcept { sampleRate_ = sampleRate; }

  /**
   Configure the state to be used by a voice for sample rendering.

   @param config the preset / instrument configuration to apply to the state
   @param channelState the MIDI channel state to use for the voice
   */
  void prepareForVoice(const Config& config, const MIDI::ChannelState& channelState) noexcept;

  /**
   Configure the state with the settings from the given instrument. Sets absolute generator values and creates
   any custom modulators defined in the instrument.

   @param instrument the instrument to use
   */

  void configureWith(const Zone::Instrument& instrument) noexcept;

  /**
   Refine the state with settings from the given preset. Adds adjustments to the generator values.

   @param preset the preset to use
   */
  void configureWith(const Zone::Preset& preset) noexcept;

  /**
   Apply the modulators of the preset zones (SF2.01 7.4, 9.5.1). Must be called after the instrument zones have been
   applied. A modulator in the local preset zone supersedes an identical one in the global preset zone. Each remaining
   preset modulator then *adds* its amount to an identical instrument-level (or default) modulator, or is added as a
   new modulator if there is none.

   @param globalPreset the global preset zone, if there is one
   @param preset the local preset zone
   */
  void addPresetModulators(const Zone::Preset* globalPreset, const Zone::Preset& preset) noexcept;

  /**
   Set a generator value with a value from a MIDI NPRN controller or AUParameterTree node.

   @param gen the generator to set
   @param value the value to use
   */
  void setLiveValue(Index gen, int value) noexcept { gens_[gen].setLiveValue(value); }

  /**
   Obtain a generator value without any adjustments from modulators. This is the sum of values set by zone generator
   definitions and so it is expressed as an integer.

   NOTE: no range checking is done here.

   @param gen the index of the generator
   @returns configured value of the generator
   */
  int unmodulated(Index gen) const noexcept { return gens_[gen].unmodulated(); }

  /**
   Obtain a generator value that includes the changes added by attached modulators.

   NOTE: no range checking is done here.

   @param gen the index of the generator
   @returns current value of the generator
   */
  Float modulated(Index gen) const noexcept { return gens_[gen].modulated(); }

  /**
   Obtain a generator value that includes the changes added by attached modulators, clamped to the generator's range.
   SF2.01 10.5: out-of-range values, including ones that result from "the summation of instrument and preset values",
   "should be handled by substituting the nearest perceptually relevant or realizable value". Use this where the
   consumer does not already limit the value itself.

   @param gen the index of the generator
   @returns current value of the generator, limited to the range given in SF2.01 8.1.3
   */
  Float modulatedInRange(Index gen) const noexcept {
    return Entity::Generator::Definition::definition(gen).valueRange().clamp(modulated(gen));
  }

  /// @returns MIDI key that started a voice to begin emitting samples. For DSP this is *not* what is desired. See
  /// `key` method below.
  int eventKey() const noexcept { return eventKey_; }

  /// @returns key value to use for DSP. A generator can force it to be fixed to a set value.
  int key() const noexcept {
    int key{unmodulated(Index::forcedMIDIKey)};
    return key >= 0 ? key : eventKey_;
  }

  /// @returns velocity to use for DSP. A generator can force it to be fixed to a set value.
  int velocity() const noexcept {
    int velocity{unmodulated(Index::forcedMIDIVelocity)};
    return velocity >= 0 ? velocity : eventVelocity_;
  }

  /// @returns sample rate defined at construction
  Float sampleRate() const noexcept { return sampleRate_; }

  /// Update the modulator values due to a change in the channel state.
  void updateStateMods(const MIDI::ChannelState& channelState) noexcept;

  /// @returns number of unique attached modulators
  size_t modulatorCount() const noexcept { return modulators_.size(); }

  /// Show content of state.
  void dump();

private:
  /**
   Set a generator value. Should only be called with a value from an InstrumentZone. It can be set twice, once by a
   global instrument generator setting, and again by a non-global instrument generator setting, the latter one
   replacing the first.

   @param gen the generator to set
   @param value the value to use
   */
  void setValue(Index gen, int value) noexcept { gens_[gen].setValue(value); }

  /**
   Set a generator's adjustment value. Should only be called with a value from a PresetZone. It can be invoked twice,
   once by a global preset setting, and again by a non-global preset generator setting, the latter one replacing the
   first.

   @param gen the generator to set
   @param value the value to use
   */
  void setAdjustment(Index gen, int value) noexcept { gens_[gen].setAdjustment(value); }

  /**
   Install a modulator.

   @param modulator the modulator to install
   */
  void addModulator(const Entity::Modulator::Modulator& modulator) noexcept;

  /**
   Add a preset-level modulator: add its amount to an identical existing modulator, or install it if there is none.

   @param modulator the modulator to add
   */
  void addPresetModulator(const Entity::Modulator::Modulator& modulator) noexcept;

  /// @returns true if the modulator can be used: valid sources, and a destination that is a known generator (8.2).
  static bool isUsable(const Entity::Modulator::Modulator& modulator) noexcept;

  void clear() noexcept;

  Entity::Generator::GeneratorValueArray<GenValue> gens_;
  std::vector<Modulator> modulators_;

  Float sampleRate_;
  int eventKey_;
  int eventVelocity_;
};

} // namespace SF2::Render
