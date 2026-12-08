// Copyright © 2022, 2026 Brad Howes. All rights reserved.

#pragma once

#include <os/log.h>
#include <cmath>

#include "SF2Util/DSP.hpp"
#include "SF2File/Entity/Generator/Index.hpp"
#include "SF2Lib/Render/Voice/State/State.hpp"

namespace SF2::Render {

/**
 Implementation of a low-frequency triangular oscillator.

 By design, this LFO emits bipolar values from -1.0 to 1.0 in order to be useful in SF2 processing.
 One can obtain unipolar values via the DSP::bipolarToUnipolar method.
 An LFO can be configured to delay oscillating for N samples. During that time it will emit 0.0. After the optional
 delay setting, the LFO will start emitting the positive ascending edge of the waveform, starting at 0.0, in order
 to smoothly transition from a paused LFO into a running one. This is by design and per SF2 spec.

 Most of the API is protected -- use the VibLFO and ModLFO value-typed variants instead.
 */
class LFO {
public:
  /**
   Restart from a known zero state.
   */
  void reset() noexcept {
    counter_ = 0_F;
    if (increment_ < 0) increment_ = -increment_;
  }

protected:
  /**
   Construct new LFO. It will have no frequency so it will never return a non-zero value.

   @param logTag the name of the LFO
   */
  LFO(const char* logTag) noexcept : log_{Log::create(logTag)} {}

  /**
   Construct new LFO. NOTE: this is only used in tests.

   @param sampleRate the sample rate being used
   @param logTag the name of the LFO
   @param frequency the frequency of the LFO in cycles per second (Hz)
   @param delay the number of seconds to delay the start of the LFO
   */
  LFO(Float sampleRate, const char* logTag, Float frequency, Float delay) : log_{Log::create(logTag)}
  {
    configure(sampleRate, frequency, delay);
  }

  /**
   Advance the current value of the LFO to the next value. NOTE: this is automatically done by `getNextValue` method.
   */
  [[gnu::always_inline]] void increment() noexcept {
    if (delaySampleCount_ > 0) {
      --delaySampleCount_;
      return;
    }

    counter_ += increment_;
    if (counter_ >= Float(1.0)) {
      increment_ = -increment_;
      counter_ = Float(2.0) - counter_;
    }
    else if (counter_ <= -1_F) {
      increment_ = -increment_;
      counter_ = Float(-2.0) - counter_;
    }
  }

  /**
   Obtain the value of the oscillator and advance it before returning.

   @returns next waveform value to use
   */
  [[gnu::always_inline]] Float getNextValue() noexcept {
    auto counter = counter_;
    increment();
    return counter;
  }

  /**
   Obtain the current value of the oscillator.

   @returns current waveform value
   */
  Float value() const noexcept { return counter_; }

  void configure(Float sampleRate, Float frequency, Float delay);

  /**
   Configure the LFO from the modulated values of its frequency and delay generators.

   @param state the voice state to read
   @param frequency the frequency generator (cents)
   @param delay the delay generator (timecents)
   */
  void configure(const Voice::State::State& state, Entity::Generator::Index frequency,
                 Entity::Generator::Index delay) noexcept {
    frequencyCents_ = state.modulated(frequency);
    delayTimecents_ = state.modulated(delay);
    configure(state.sampleRate(), DSP::lfoCentsToFrequency(frequencyCents_),
              DSP::lfoDelayTimecentsToSeconds(delayTimecents_));
  }

  /**
   Apply changed frequency and delay generator values to a running LFO (SF2.01 9.5: modulators act in real time).
   Does nothing if they are unchanged. A new frequency keeps the current phase and direction, so the waveform does not
   jump. A new delay only matters while the LFO is still delayed: the time already spent counts against it. Once the
   LFO runs, it is not paused again.

   @param state the voice state to read
   @param frequency the frequency generator (cents)
   @param delay the delay generator (timecents)
   */
  void update(const Voice::State::State& state, Entity::Generator::Index frequency,
              Entity::Generator::Index delay) noexcept {
    auto frequencyCents = state.modulated(frequency);
    auto delayTimecents = state.modulated(delay);
    if (frequencyCents == frequencyCents_ && delayTimecents == delayTimecents_) return;
    frequencyCents_ = frequencyCents;
    delayTimecents_ = delayTimecents;

    auto magnitude = DSP::lfoCentsToFrequency(frequencyCents) / state.sampleRate() * Float(4.0);
    increment_ = increment_ < 0_F ? -magnitude : magnitude;
    if (delaySampleCount_ > 0) {
      // Still delayed: keep the samples already spent waiting, and wait out whatever is left of the new delay.
      auto elapsed = delayDurationInSamples_ - delaySampleCount_;
      auto newDuration = static_cast<size_t>(state.sampleRate() * DSP::lfoDelayTimecentsToSeconds(delayTimecents));
      delaySampleCount_ = newDuration > elapsed ? newDuration - elapsed : 0;
      delayDurationInSamples_ = newDuration;
    }
  }

  Float counter_{0_F};
  Float increment_{0_F};

  /// Samples of delay still to wait out. Set to `delayDurationInSamples_` by `configure`, counted down by `increment`;
  /// the LFO oscillates once it reaches 0.
  size_t delaySampleCount_{0};

  /// The full length of the delay in samples. It does not count down: `update` uses it, minus `delaySampleCount_`, to
  /// find how much of the delay has already passed.
  size_t delayDurationInSamples_{0};
  /// The generator values last applied by `configure` or `update`
  Float frequencyCents_{0_F};
  Float delayTimecents_{0_F};

  const os_log_t log_;
};

} // namespace SF2::Render
