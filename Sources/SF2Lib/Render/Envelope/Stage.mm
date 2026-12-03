// Copyright © 2022 Brad Howes. All rights reserved.

#include "SF2Lib/Render/Envelope/Stage.hpp"

using namespace SF2;
using namespace SF2::Render::Envelope;

void
Stage::setConstant(int durationInSamples) noexcept
{
  durationInSamples_ = std::max(durationInSamples, 0);
  increment_ = Float(0.0);
}

void
Stage::setAttack(int durationInSamples) noexcept
{
  durationInSamples_ = std::max(durationInSamples, 1);
  increment_ = Float(1.0) / Float(durationInSamples_);
}

void
Stage::setDecay(Float sustainLevel, int durationInSamples) noexcept
{
  durationInSamples_ = std::max(durationInSamples, 1);
  if (durationInSamples_ == 1) {
    increment_ = sustainLevel - Float(1.0);
    return;
  }

  /*
   According to the spec, the duration for the decay stage is the amount of time that it takes to go from 1.0 to
   100 dB attenuation: "If the sustain level were -100dB, the Volume Envelope Decay Time would be the time spent in
   decay phase." This implies that the slope of the decay is based only on the duration, not on the sustain level.

   - First calculate the slope for a 1.0 - 0.0 descent over the given duration in samples
   - Calculate the actual duration to go from 1.0 to the sustain level
   - Recalculate the increment so that we reach the sustain level after the duration samples counts have passed.
   */
  auto span = Float(1.0) - sustainLevel;
  if (span == Float(0.0)) {
    increment_ = Float(0.0);
    return;
  }

  auto increment = -1_F / durationInSamples_;
  durationInSamples_ = std::max(static_cast<int>(floor(span / -increment)), 1);
  increment_ = (Float(1.0) - sustainLevel) / Float(-durationInSamples_);
}

void
Stage::setRelease(int durationInSamples) noexcept
{
  durationInSamples_ = std::max(durationInSamples, 1);
  increment_ = Float(-1.0) / Float(durationInSamples_);
}

void
Stage::setRamp(Float from, Float to, int fullScaleDurationInSamples) noexcept
{
  auto fullScale = Float(std::max(fullScaleDurationInSamples, 1));
  durationInSamples_ = std::max(static_cast<int>(std::floor(std::abs(to - from) * fullScale)), 1);
  increment_ = (to - from) / Float(durationInSamples_);
}
