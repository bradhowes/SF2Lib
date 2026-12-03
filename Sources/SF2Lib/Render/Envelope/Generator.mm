// Copyright © 2022 Brad Howes. All rights reserved.

#include "SF2Lib/Render/Envelope/Generator.hpp"

using namespace SF2;
using namespace SF2::Render::Envelope;

static constexpr Float lowerBoundTimecents = -12'000.0;

const Generator::StateNameArray Generator::stageNames_ = {
  "DELAY",
  "ATTACK",
  "HOLD",
  "DECAY",
  "SUSTAIN",
  "RELEASE",
  "IDLE"
};

/**
 Obtain a generator value that is scaled by the MIDI key value. Per the spec, key 60 is unchanged. Keys higher will
 scale positively, and keys lower than 60 will scale negatively.

 @param gen the generator holding the timecents/semitone scaling factor
 @returns result of generator value x (60 - key)
 */
constexpr Float midiKeyEnvelopeScaling(const Generator::State& state, Generator::Index gen) noexcept {
  auto value = state.modulatedInRange(gen);  // +/-1200 (SF2.01 8.1.2 #31, 32, 39, 40; 10.5)
  auto scaling = Float(60 - state.key());
  return value * scaling;
}

constexpr Float delayTimecentsToSeconds(Float value) noexcept {
  return (value <= -32'768.0) ? 0.0 : ::DSP::centsToSeconds(::DSP::clamp(value, lowerBoundTimecents, 5'000.0));
}

constexpr Float attackTimecentsToSeconds(Float value) noexcept {
  return (value <= -32'768.0) ? 0.0 : ::DSP::centsToSeconds(::DSP::clamp(value, lowerBoundTimecents, 8'000.0));
}

/**
 Convert a hold time to seconds. SF2.01 8.1.2 #27 holdModEnv / #35 holdVolEnv: "The most negative number (-32768)
 conventionally indicates no hold phase." That applies to the generator value itself, so it is checked before the key
 number scaling (#31, #39) is added; otherwise any scaling would turn it back into a 1 ms hold.

 @param value the hold generator value in timecents
 @param keyAdjustment the key number scaling to add, in timecents
 @returns hold time in seconds
 */
constexpr Float holdTimecentsToSeconds(Float value, Float keyAdjustment) noexcept {
  if (value <= -32'768.0) return 0.0;
  return ::DSP::centsToSeconds(::DSP::clamp(value + keyAdjustment, lowerBoundTimecents, 5'000.0));
}

constexpr Float decayTimecentsToSeconds(Float value) noexcept {
  return ::DSP::centsToSeconds(::DSP::clamp(value, lowerBoundTimecents, 8'000.0));
}

constexpr Float releaseTimecentsToSeconds(Float value) noexcept {
  return ::DSP::centsToSeconds(::DSP::clamp(value, lowerBoundTimecents, 8'000.0));
}

constexpr Float midiKeyVolumeEnvelopeHoldAdjustment(const Generator::State& state) noexcept {
  return midiKeyEnvelopeScaling(state, Generator::Index::midiKeyToVolumeEnvelopeHold);
}

constexpr Float midiKeyVolumeEnvelopeDecayAdjustment(const Generator::State& state) noexcept {
  return midiKeyEnvelopeScaling(state, Generator::Index::midiKeyToVolumeEnvelopeDecay);
}

constexpr Float midiKeyModulatorEnvelopeHoldAdjustment(const Generator::State& state) noexcept {
  return midiKeyEnvelopeScaling(state, Generator::Index::midiKeyToModulatorEnvelopeHold);
}

constexpr Float midiKeyModulatorEnvelopeDecayAdjustment(const Generator::State& state) noexcept {
  return midiKeyEnvelopeScaling(state, Generator::Index::midiKeyToModulatorEnvelopeDecay);
}

Generator::Generator(const char* logTag) noexcept : noteAbortReleaseDurationInSamples_{0}, log_{Log::create(logTag)} {}

Generator::Generator(Float sampleRate, const char* logTag, Float delay, Float attack, Float hold, Float decay, int sustain,
                     Float release) noexcept : log_{Log::create(logTag)}
{
  sustainLevel_ = Float(1.0) - Float(sustain) / Float(1'000.0);
  noteAbortReleaseDurationInSamples_ = int(round(sampleRate * noteAbortReleaseDuration));
  stages_[StageIndex::delay].setDelay(int(round(sampleRate * delay)));
  stages_[StageIndex::attack].setAttack(int(round(sampleRate * attack)));
  stages_[StageIndex::hold].setHold(int(round(sampleRate * hold)));
  stages_[StageIndex::decay].setDecay(sustainLevel_, int(round(sampleRate * decay)));
  stages_[StageIndex::sustain].setSustain();
  stages_[StageIndex::release].setRelease(int(round(sampleRate * release)));
}

void
Generator::noteAborted() noexcept
{
  // SF2.01 8.1.2 #57 exclusiveClass: other notes of the class are "rapidly terminated". Use a short release (from the
  // current value, so there is no jump) instead of stopping outright, which clicks. This also applies to a note that
  // is already in its release phase.
  if (stageIndex_ != StageIndex::idle) {
    aborted_ = true;
    stages_[StageIndex::release].setRelease(noteAbortReleaseDurationInSamples_);
    enterStage(StageIndex::release);
  }
}

void
Generator::noteReleased() noexcept
{
  if (stageIndex_ != StageIndex::idle) {
    enterStage(StageIndex::release);
  }
}

void
Generator::start() noexcept {
  value_ = 0_F;
  attackProgress_ = 0_F;
  aborted_ = false;
  enterStage(StageIndex::delay);
}

Float
Generator::stop() noexcept
{
  stageIndex_ = StageIndex::idle;
  counter_ = 0;
  value_ = 0_F;
  return value_;
}

Generator::Inputs
Generator::volumeEnvelopeInputs(const State& state) noexcept
{
  /*
   Spec 8.1.2 sustainVolEnv

   This is the decrease in level, expressed in centibels, to which the Volume Envelope value ramps during the decay
   phase. For the Volume Envelope, the sustain level is best expressed in centibels of attenuation from full scale.
   A value of 0 indicates the sustain level is full level; this implies a zero duration of decay phase regardless of
   decay time. A positive value indicates a decay to the corresponding level. Values less than zero are to be
   interpreted as zero; conventionally 1000 indicates full attenuation. For example, a sustain level which
   corresponds to an absolute value 12dB below of peak would be 120.

   Our stages work in normalized values that are linear in dB (see `volumeEnvelopeToCentibels`), so the sustain level
   must be expressed in that same domain. NOTE: do *not* convert to an amplitude ratio here -- the voice converts the
   envelope value to centibels, so an amplitude-ratio sustain level would be applied twice (120 cB would become
   ~720 cB).
   */
  return {
    centibelsToVolumeEnvelope(state.modulated(Index::sustainVolumeEnvelope)),
    state.modulated(Index::delayVolumeEnvelope),
    state.modulated(Index::attackVolumeEnvelope),
    state.modulated(Index::holdVolumeEnvelope),
    midiKeyVolumeEnvelopeHoldAdjustment(state),
    state.modulated(Index::decayVolumeEnvelope) + midiKeyVolumeEnvelopeDecayAdjustment(state),
    state.modulated(Index::releaseVolumeEnvelope)
  };
}

Generator::Inputs
Generator::modulationEnvelopeInputs(const State& state) noexcept
{
  /*
   Spec 8.1.2 sustainModEnv

   This is the decrease in level, expressed in 0.1% units, to which the Modulation Envelope value ramps during the
   decay phase. For the Modulation Envelope, the sustain level is properly expressed in percent of full scale.
   Because the volume envelope sustain level is expressed as an attenuation from full scale, the sustain level is
   analogously expressed as a decrease from full scale. A value of 0 indicates the sustain level is full level; this
   implies a zero duration of decay phase regardless of decay time. A positive value indicates a decay to the
   corresponding level. Values less than zero are to be interpreted as zero; values above 1000 are to be interpreted
   as 1000. For example, a sustain level which corresponds to an absolute value 40% of peak would be 600.

   Our stages always work in normalized values, so convert percentage to a sustain level.
   */
  return {
    Float(1.0) - DSP::tenthPercentageToNormalized(state.modulated(Index::sustainModulatorEnvelope)),
    state.modulated(Index::delayModulatorEnvelope),
    state.modulated(Index::attackModulatorEnvelope),
    state.modulated(Index::holdModulatorEnvelope),
    midiKeyModulatorEnvelopeHoldAdjustment(state),
    state.modulated(Index::decayModulatorEnvelope) + midiKeyModulatorEnvelopeDecayAdjustment(state),
    state.modulated(Index::releaseModulatorEnvelope)
  };
}

void
Generator::applyInputs(const Inputs& inputs, Float sampleRate) noexcept
{
  auto durationInSamples = [=](Float duration) { return int(round(sampleRate * duration)); };

  inputs_ = inputs;
  sustainLevel_ = inputs.sustainLevel;
  stages_[StageIndex::delay].setDelay(durationInSamples(delayTimecentsToSeconds(inputs.delayTimecents)));
  stages_[StageIndex::attack].setAttack(durationInSamples(attackTimecentsToSeconds(inputs.attackTimecents)));
  auto holdSeconds = holdTimecentsToSeconds(inputs.holdTimecents, inputs.holdKeyAdjustmentTimecents);
  stages_[StageIndex::hold].setHold(durationInSamples(holdSeconds));
  decayFullScaleDurationInSamples_ = durationInSamples(decayTimecentsToSeconds(inputs.decayTimecents));
  stages_[StageIndex::decay].setDecay(sustainLevel_, decayFullScaleDurationInSamples_);
  stages_[StageIndex::sustain].setSustain();
  stages_[StageIndex::release].setRelease(durationInSamples(releaseTimecentsToSeconds(inputs.releaseTimecents)));
  noteAbortReleaseDurationInSamples_ = durationInSamples(noteAbortReleaseDuration);
}

void
Generator::configureVolumeEnvelope(const State& state) noexcept
{
  applyInputs(volumeEnvelopeInputs(state), state.sampleRate());
  start();
}

void
Generator::configureModulationEnvelope(const State& state) noexcept
{
  applyInputs(modulationEnvelopeInputs(state), state.sampleRate());
  start();
}

void
Generator::applyChangedInputs(const Inputs& inputs, Float sampleRate) noexcept
{
  // SF2.01 9.5 describes modulators as acting in real time, so a MIDI controller routed to an envelope generator must
  // change a sounding note. Rebuilding the stages is cheap, but `start` would restart the note, so only the stage being
  // played is adjusted, and always from the current value so that there is no step in the output.
  if (stageIndex_ == StageIndex::idle || inputs == inputs_) return;

  // For the constant stages, the samples already spent in the stage (`counter_` started at its duration).
  auto elapsed = stages_[stageIndex_].durationInSamples() - counter_;

  applyInputs(inputs, sampleRate);

  switch (stageIndex_) {
    case StageIndex::delay:
    case StageIndex::hold:
      // A counter of 0 moves on to the next stage on the next sample.
      counter_ = std::max(stages_[stageIndex_].durationInSamples() - elapsed, 0);
      startSegment();
      break;

    case StageIndex::attack: {
      // The attack stage ramps its progress (`attackProgress_` for the convex volume attack, otherwise the value) from
      // 0 to 1 by `1 / duration` per sample. Keep the progress, and count the samples left at the new rate.
      auto progress = convexAttack_ ? attackProgress_ : value_;
      auto duration = Float(stages_[StageIndex::attack].durationInSamples());
      counter_ = std::max(static_cast<int>(std::ceil((1_F - progress) * duration)), 1);
      startSegment();
      break;
    }

    case StageIndex::sustain:
      if (value_ == sustainLevel_) break;
      [[fallthrough]];

    case StageIndex::decay:
      // Head for the (new) sustain level from where the envelope is now, at the (new) decay rate. In the sustain stage
      // this goes back to the decay stage, which enters the sustain stage again once the level is reached. If the
      // sustain level was raised above the current value, the ramp goes up at the same rate.
      stages_[StageIndex::decay].setRamp(value_, sustainLevel_, decayFullScaleDurationInSamples_);
      stageIndex_ = StageIndex::decay;
      counter_ = stages_[StageIndex::decay].durationInSamples();
      startSegment();
      break;

    case StageIndex::release:
      if (aborted_) {
        // Keep the short release of an aborted note (exclusive class, or voices shed to meet the time budget). Its
        // increment is the same as before, so the current segment carries on.
        stages_[StageIndex::release].setRelease(noteAbortReleaseDurationInSamples_);
      } else {
        // The release falls at a fixed rate (see the class comment), so the full-scale duration is enough samples to
        // reach 0 from any value. The envelope stops when its value goes below 0.
        counter_ = stages_[StageIndex::release].durationInSamples();
        startSegment();
      }
      break;

    case StageIndex::idle:
      break;
  }
}
