// Copyright © 2022, 2026 Brad Howes. All rights reserved.

#pragma once

#include "SF2Lib/Render/LFO.hpp"

namespace SF2::Render {

/**
 LFO for vibrato purposes in the audio rendering flow.
 */
class VibLFO : public LFO
{
public:
  // Typed boxed value to help ensure correctness in signal processing calls.
  struct Value {
    const Float val;
  };

  explicit VibLFO() noexcept : LFO("ModLFO") {}

  /**
   Configure the vibrato LFO using the state parameters.

   @param state the state parameters to use
   */
  void configure(Voice::State::State& state) noexcept {
    LFO::configure(state, Entity::Generator::Index::frequencyVibratoLFO, Entity::Generator::Index::delayVibratoLFO);
  }

  /**
   Apply changed frequency or delay values to the running LFO (see `LFO::update`).

   @param state the state parameters to use
   */
  void update(const Voice::State::State& state) noexcept {
    LFO::update(state, Entity::Generator::Index::frequencyVibratoLFO, Entity::Generator::Index::delayVibratoLFO);
  }

  /**
   Obtain the value of the oscillator and advance it before returning.

   @returns next waveform value to use
   */
  [[gnu::always_inline]] Value getNextValue() noexcept { return {LFO::getNextValue()}; }

  /**
   Obtain the current value of the oscillator.

   @returns current waveform value
   */
  Value value() const noexcept { return {LFO::value()}; }

private:
  VibLFO(Float sampleRate, Float frequency, Float delay) : LFO(sampleRate, "VibLFO", frequency, delay) {}

  friend struct LFOTestInjector;
};

} // namespace SF2::Render
