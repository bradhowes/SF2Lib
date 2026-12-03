// Copyright © 2022, 2026 Brad Howes. All rights reserved.

#pragma once

#include <cmath>
#include <iostream>
#include <limits>

#include "SF2Util/DSP.hpp"

namespace SF2::Render::Envelope {

/**
 Configuration for a single stage of an envelope. Each Stage holds a duration in samples and an increment value: the
 change in the envelope value per sample. The envelope counts the samples down, and moves to the next stage when the
 count reaches zero.

 The envelope value is only changed by the increments in the Stage instances. The envelope works the value out as the
 value at the start of the stage plus the increment times the samples so far (see `Generator::segmentValue`), rather
 than by adding the increment to the previous value, which drifts in 32-bit arithmetic.
 */
class Stage
{
public:
  /**
   Generate a configuration that will emit a constant value for a fixed or indefinite time.

   @param durationInSamples number of samples to report out the constant value.
   */
  void setConstant(int durationInSamples) noexcept;

  /**
   Generate a configuration for the delay stage.

   @param durationInSamples number of samples to spend in this stage
   */
  void setDelay(int durationInSamples) noexcept { setConstant(durationInSamples); }

  /**
   Generate a configuration for the attack stage. NOTE: there is always at least one sample in order to transition from
   0.0 to 1.0.

   @param durationInSamples number of samples to spend in this stage
   */
  void setAttack(int durationInSamples) noexcept;

  /**
   Generate a configuration for the hold stage. This "holds" the envelope at a 1.0 value for a given number of samples
   before entering the decay stage.

   @param durationInSamples number of samples to spend in this stage
   */
  void setHold(int durationInSamples) noexcept { setConstant(durationInSamples); }

  /**
   Generate a configuration for the decay stage. There is always at least 1 sample in this stage to support the
   transition from 1.0 to the sustainLevel.

   @param sustainLevel the sustain level to descend to from 1.0 peak.
   @param durationInSamples number of samples to spend in this stage
   */
  void setDecay(Float sustainLevel, int durationInSamples) noexcept;

  /**
   Generate a configuration for the sustain stage. This is the envelope level to report out while the envelope gate is
   true (MIDI key is down).
   */
  void setSustain() noexcept { setConstant(std::numeric_limits<int>::max()); }

  /**
   Generate a configuration for the release stage. The spec says that this is a 100% change in the volume envelope,
   going from 0 to -100dB attenuation if the sustain level is set to 0. Thus if sustainLevel (0.0-1.0) is non-zero,
   calculate the actual number of samples to spend in the stage to reach 0.0 envelope. Like the attack stage, there is
   always at least 1 sample in this stage so that we can transition from sustainLevel to 0.0.

   @param durationInSamples number of samples to spend in this stage
   */
  void setRelease(int durationInSamples) noexcept;

  /**
   Generate a configuration that moves from one level to another at the rate of a full-scale (1.0 to 0.0) change over
   `fullScaleDurationInSamples`. Used to continue a decay, or to reach a new sustain level, from the current envelope
   value when the generator values change while a note sounds. There is always at least 1 sample in this stage.

   @param from the current envelope value
   @param to the level to reach
   @param fullScaleDurationInSamples number of samples for a change of 1.0
   */
  void setRamp(Float from, Float to, int fullScaleDurationInSamples) noexcept;

  /// @returns the increment to apply to reach the next envelope value
  Float increment() const noexcept { return increment_; }

  /// @returns the duration of the stage in samples
  int durationInSamples() const noexcept { return durationInSamples_; }

private:
  Float increment_{0_F};
  int durationInSamples_{0};
};

} // namespace SF2::Render::Envelope
