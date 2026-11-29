// Copyright © 2022, 2026 Brad Howes. All rights reserved.

#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <iosfwd>

#include "DSPHeaders/DSP.hpp"
#include "SF2Util/Types.hpp"

/// Functions and constants for general-purpose signal processing specific to SF2 realm. More general-purpose routines
/// are in the DSPHeaders::DSP namespace of AUv3Support package.
namespace SF2::DSP {

/// Maximum absolute cents that will be used for frequencies. This corresponds to 20 kHz.
static constexpr int MaximumAbsoluteCents = 13'508;

/// Number of cents in an octave
static constexpr int CentsPerOctave = 1'200;

/// Attenuated samples at or below this value should be inaudible at 100 dB dynamic range.
static constexpr Float NoiseFloor = Float(0.00001_F);
static constexpr Float NoiseFloorCentiBels = Float(960_F);

/// Maximum attenuation defined by SF2 spec.
static constexpr Float MaximumAttenuationCentiBels = Float(1'440_F);

/// Lowest note frequency that we can generate. This corresponds to C-1 in MIDI nomenclature
/// (440 * pow(2.0, (N - 69) / 12))
static constexpr Float LowestNoteFrequency = Float(8.17579891564370697665253828745335_F);

constexpr Float clamp(Float value, Float lowerBounds, Float upperBounds) noexcept {
  return std::clamp(value, lowerBounds, upperBounds);
}

/**
 Lookup table for converting centibels to attenuation.
 */
struct AttenuationLookup {
  static constexpr Float query(int centibels) noexcept {
    return lookup_[static_cast<size_t>(std::clamp<int>(centibels, 0, int(TableSize - 1)))];
  }

private:
  static constexpr size_t TableSize = size_t(MaximumAttenuationCentiBels + 1);
  static constexpr Float generator(size_t index) {
    // Equivalent to pow(10.0, Float(index) / -200.0)
    return DSPHeaders::ConstMath::exp(Float(index) / Float(-200.0) * DSPHeaders::ConstMath::Constants<Float>::ln10);
  }

  inline static const auto lookup_ = DSPHeaders::ConstMath::make_array<Float, TableSize>(generator);
};

/**
 Convert centibels [0-1440] into an attenuation value from [1.0-0.0].

 - Zero indicates no attenuation (1.0)
 - 20 centibels (-2 dB) gives approximately 0.794 attenuation
 - 60 centibels (-6 dB) gives approximately 0.501 attenuation
 - 120 centibels (-12 dB) gives approximately 0.251 attenuation

 and every 200 is a reduction by a power of 10 (200 = 0.1, 400 = 0.01, etc.)

 NOTE: attenuation greater than 96 dB is in the noise floor for 16-bit samples.

 @param value value in centibels to convert
 @returns attenuation value
 */
static constexpr Float centibelsToAttenuation(Float value) noexcept {
  if (value >= MaximumAttenuationCentiBels) return 0_F;
  if (value <= 0_F) return 1_F;
  return AttenuationLookup::query(int(nearbyint(value)));
}

/**
 Convert a floating-point centibels value into an attenuation, interpolating linearly between the whole-centibel
 entries of the lookup table instead of rounding to the nearest one (a step of about 0.1 dB, or 1.15% in amplitude).
 Like `centibelsToAttenuation`, values at or below 0 give 1 and values at or above `MaximumAttenuationCentiBels` give 0.

 @param value value in centibels to convert
 @returns attenuation value
 */
static constexpr Float centibelsToAttenuationInterpolated(Float value) noexcept {
  // `int` truncates toward zero, so without this a value in (-1, 0) would extrapolate above 1.
  if (value <= 0_F) return 1_F;
  if (value >= MaximumAttenuationCentiBels) return 0_F;
  auto index = int(value);
  auto partial = value - Float(index);
  return Float(DSPHeaders::DSP::Interpolation::linear(partial,
                                                      centibelsToAttenuation(Float(index)),
                                                      centibelsToAttenuation(Float(index + 1))));
}

/**
 Lookup table definition for cents to frequency values in range [0 - 1200).
 */
struct CentsPartialLookup {
  /// @return the value frequency for the given cents.
  static constexpr Float query(int cents) noexcept {
    return lookup_[static_cast<size_t>(std::clamp<int>(cents, 0, int(TableSize - 1)))];
  }

private:
  static constexpr size_t TableSize = size_t(CentsPerOctave);
  static constexpr Float generator(size_t index) {
    // 6.875 x 2^(index / 1200) ==> 6.875 x e^(index / 1200 * ln(2))
    return Float(6.875) * DSPHeaders::ConstMath::exp(Float(index) / Float(CentsPerOctave) *
                                                DSPHeaders::ConstMath::Constants<Float>::ln2);
  }

  inline static const auto lookup_ = DSPHeaders::ConstMath::make_array<Float, TableSize>(generator);
};

/**
 Convert a cents value in range [0-1200) into frequency.

 @param value value to convert
 @returns converted value
 */
inline static Float centsPartialLookup(int value) noexcept { return CentsPartialLookup::query(value); }

/**
 Lookup table definition for power of 2 values. The range covers [-12,000, +12,000] cents, which is overly broad for
 well-designed SF2 files.
 */
struct Power2Lookup {
  /// @return the value 2 ^ cents
  static constexpr Float query(int cents) noexcept {
    return lookup_[static_cast<size_t>(std::clamp<int>(cents + Offset, 0, int(TableSize - 1)))];
  }

  /// @return the value 2 ^ cents, interpolated between the one-cent table entries
  static Float query(Float cents) noexcept {
    auto clamped{std::clamp<Float>(cents, -Float(Offset), Float(Offset))};
    auto lowerCents{int(std::floor(clamped))};
    auto lower{query(lowerCents)};
    if (lowerCents == Offset) return lower;

    auto fraction{clamped - Float(lowerCents)};
    return lower + fraction * (query(lowerCents + 1) - lower);
  }

private:
  static constexpr int Range = CentsPerOctave * 10 * 2 + 1;
  static constexpr int Offset = Range / 2;
  static constexpr size_t TableSize = Range;
  static constexpr Float generator(size_t index) {
    return DSPHeaders::ConstMath::pow<Float>(2_F, Float(int(index) - Offset) / Float(CentsPerOctave));
  }

  inline static const auto lookup_ = DSPHeaders::ConstMath::make_array<Float, TableSize>(generator);
};

inline static Float power2Lookup(int cents) noexcept { return Power2Lookup::query(cents); }
inline static Float power2LookupInterpolated(Float cents) noexcept { return Power2Lookup::query(cents); }

/**
 Lookup table for SF2 pan values, where -500 means only left-channel, and +500 means only right channel. Other values
 give attenuation values for the left and right channels between 0.0 and 1.0. These values come from the sine function
 for a pleasing audio experience when panning.

 NOTE: FluidSynth has a table size of 1002 for some reason. Thus its values are slightly off from what this table
 contains. I don't see a reason for the one extra element.
 */
struct PanLookup {
  static constexpr void query(Float pan, Float& left, Float& right) noexcept {
    int index = std::clamp(static_cast<int>(std::round(pan)), -500, 500);
    left = lookup_[static_cast<size_t>(-index + 500)];
    right = lookup_[static_cast<size_t>(index + 500)];
  }

private:
  static constexpr size_t TableSize = 500 + 500 + 1;
  static constexpr Float Scaling = DSPHeaders::ConstMath::Constants<Float>::HalfPI / (TableSize - 1);
  static constexpr Float generator(size_t index) { return DSPHeaders::ConstMath::sin(Float(index) * Scaling); }

  inline static const auto lookup_ = DSPHeaders::ConstMath::make_array<Float, TableSize>(generator);
};

/**
 Calculate the amount of left and right signal gain in [0.0-1.0] for the given `pan` value which is in range
 [-500, +500]. A `pan` of -500 is only left, and +500 is only right. A `pan` of 0 should result in ~0.7078 for both,
 but moving left/right will increase one channel to 1.0 while the other falls off to 0.0.

 @param value the value to convert
 @param left reference to storage for the left gain
 @param right reference to storage for the right gain
 */
static constexpr void panLookup(Float value, Float& left, Float& right) noexcept {
  PanLookup::query(value, left, right);
}

/**
 Convert cents value into a power of 2. There are 1200 cents per power of 2.

 @param value the value to convert
 @returns power of 2 value
 */
static constexpr Float centsToPower2(Float value) noexcept { return std::exp2(value / CentsPerOctave); }

/**
 Convert cents value into seconds, where there are 1200 cents per power of 2.

 @param value the number to convert in time cents
 @returns duration in seconds
 */
static constexpr Float centsToSeconds(Float value) noexcept { return centsToPower2(value); }

/**
 Convert seconds into log2 cents. This is the inverse of `centsToSeconds`.

 @param value the number to convert in seconds
 @returns duration in time cents
 */
static constexpr Float secondsToCents(Float value) noexcept { return CentsPerOctave * std::log2(value); }

/**
 Convert cents to frequency, with 0 being 8.175798 Hz. Values are clamped to [-16000, 4500].

 @param value the value to convert
 @returns frequency in Hz
 */
static constexpr Float lfoCentsToFrequency(Float value) noexcept {
  return LowestNoteFrequency * centsToPower2(clamp(value, -16'000_F, 4'500_F));
}

/**
 Convert an LFO delay in timecents to seconds. Values are clamped to the generator range [-12000, 5000] (SF2.01 8.1.2
 #21, #23; 10.5), except that -32768 or lower means no delay at all, as for the envelope delays.

 @param value the delay in timecents
 @returns delay in seconds
 */
static constexpr Float lfoDelayTimecentsToSeconds(Float value) noexcept {
  return value <= -32'768_F ? 0_F : centsToSeconds(clamp(value, -12'000_F, 5'000_F));
}

/**
 Convert centiBels to resonance (Q) value for use in low-pass filter calculations. The input is clamped to the range
 given in SF2.01 spec #8.1.3. The factor being subtracted comes from FluidSynth code to conform to spec.

 @param value the value to convert
 */
static constexpr Float centibelsToResonance(Float value) noexcept {
  return Float(std::pow(10_F, (clamp(value, 0_F, 960_F) - 30.1_F) / 200_F));
}

/**
 Restrict lowpass filter cutoff value to be between 1500 and 20000, inclusive.

 @param value cutoff value
 @returns clamped cutoff value
 */
static constexpr Float clampFilterCutoff(Float value) noexcept { return clamp(value, 1'500_F, 20'000_F); }

/**
 Convert integer from integer [0-1000] into [0.0-1.0]

 @param value percentage value expressed as tenths
 @returns normalized value between 0 and 1.
 */
static constexpr Float tenthPercentageToNormalized(Float value) noexcept {
  return clamp(value * Float(0.001_F), 0_F, 1_F);
}

/**
 Quickly convert absolute cents value into a frequency. Valid inputs are 0 - 13,508 which translates to
 6.875 Hz - 28 kHz (28,143.74). Higher values could be supported but for no real reason in SF2Lib.

 @param value the value in cents to convert
 @returns frequency of the given cents value
 */
inline static Float centsToFrequency(Float value) noexcept {
  if (value < 0_F) return 1_F;
  if (value > MaximumAbsoluteCents) value = MaximumAbsoluteCents;
  auto cents = int(value + 300);
  auto whole = cents / 1'200;
  auto partial = cents % 1'200;
  // Limit of 13508 means that `whole` will not be larger than 11, so this should be safe on all machines that we will
  // run on.
  return Float(1u << whole) * centsPartialLookup(partial);
}

} // SF2::DSP namespaces
