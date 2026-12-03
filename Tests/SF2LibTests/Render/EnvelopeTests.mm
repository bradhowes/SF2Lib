// Copyright © 2020 Brad Howes. All rights reserved.

#include <random>

#include <XCTest/XCTest.h>

#include "SampleBasedContexts.hpp"

#include "SF2Util/DSP.hpp"
#include "SF2Lib/Render/Envelope/Generator.hpp"
#include "SF2Lib/Render/Envelope/Stage.hpp"
#include "SF2Lib/Render/Voice/State/State.hpp"

using namespace SF2;
using namespace SF2::Render;
using namespace SF2::Render::Voice;
using namespace SF2::Render::Envelope;

namespace SF2::Render::Envelope {

template <typename T>
concept EnvelopeGenerator = std::derived_from<T, SF2::Render::Envelope::Generator>;

struct EnvelopeTestInjector {
  static Volume DAHDSR(Float delay, Float attack, Float hold, Float decay, int sustain, Float release) {
    return Volume(1.0, delay, attack, hold, decay, sustain, release);
  }

  static Modulation modDAHDSR(Float delay, Float attack, Float hold, Float decay, int sustain, Float release) {
    return Modulation(1.0, delay, attack, hold, decay, sustain, release);
  }

  template <EnvelopeGenerator T>
  static Float sustain(const T& gen) { return gen.sustainLevel(); }
};
}

@interface EnvelopeTests : SamplePlayingTestCase
@end

/**
 Run two copies of the same envelope for `total` samples: one with `getNextValue`, the other with `fillBlock` in random
 block sizes from 1 to 64. At `releaseAt` the note is released (or aborted, if `abort`), between two blocks as in the
 engine. The values and the stages must match exactly, except that during the volume envelope's attack `fillBlock`
 reports the amplitude fraction (`attackAmplitude`). Every value after the attack, including a release that interrupts
 it, must still match `getNextValue`.
 */
template <EnvelopeGenerator T>
static void checkFillBlockMatches(EnvelopeTests* self, T perSample, T blocked, std::mt19937& random, int total,
                                  int releaseAt, bool abort, NSString* label) {
  std::uniform_int_distribution<int> blockSizes(1, 64);
  perSample.start();
  blocked.start();
  int position = 0;
  bool released = false;
  while (position < total) {
    if (!released && position == releaseAt) {
      if (abort) { perSample.noteAborted(); blocked.noteAborted(); }
      else { perSample.noteReleased(); blocked.noteReleased(); }
      released = true;
    }
    int count = std::min(blockSizes(random), total - position);
    if (!released && releaseAt < position + count) count = releaseAt - position;
    Float values[64];
    StageIndex stages[64];
    if constexpr (std::is_same_v<T, Volume>) {
      blocked.fillBlock(values, stages, size_t(count));
    } else {
      blocked.fillBlock(values, size_t(count));
    }
    for (int index = 0; index < count; ++index) {
      auto expected = perSample.getNextValue().val;
      if constexpr (std::is_same_v<T, Volume>) {
        // During the convex attack `fillBlock` reports the amplitude fraction instead of the shaped value.
        if (perSample.activeIndex() == StageIndex::attack) expected = perSample.attackAmplitude();
      }
      if (values[index] != expected) {
        XCTFail(@"%@: sample %d: %.9g != %.9g", label, position + index, values[index], expected);
        return;
      }
      if constexpr (std::is_same_v<T, Volume>) {
        if (stages[index] != perSample.activeIndex()) {
          XCTFail(@"%@: sample %d: stage %zu != %zu", label, position + index, size_t(stages[index]),
                  size_t(perSample.activeIndex()));
          return;
        }
      }
    }
    position += count;
    XCTAssertTrue(blocked.activeIndex() == perSample.activeIndex(), @"%@", label);
    XCTAssertEqual(blocked.counter(), perSample.counter(), @"%@", label);
  }
}

/**
 Configure `gen` from a voice state (the production path), with a 2 s release, and check `noteAborted` (exclusiveClass,
 SF2.01 8.1.2 #57). It must fade from the current value rather than jump to 0, and finish within about 5 ms, both when
 sustaining and when already in a (slow) release.
 */
template <EnvelopeGenerator T>
static void checkNoteAborted(EnvelopeTests* self, T& gen, State::State& state, State::State::Index release) {
  self.sst.setValue(state, release, 1200);
  gen.configure(state);
  const int abortSamples = int(std::round(state.sampleRate() * Generator::noteAbortReleaseDuration));
  XCTAssertGreaterThan(abortSamples, 100);

  auto samplesUntilIdle = [&]() {
    int count = 0;
    while (gen.isActive() && count < state.sampleRate()) {
      gen.getNextValue();
      ++count;
    }
    return count;
  };

  // Aborted while sustaining at full scale.
  gen.start();
  for (int index = 0; index < 1000; ++index) gen.getNextValue();
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.value().val, self.epsilon);
  gen.noteAborted();
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  XCTAssertGreaterThan(gen.getNextValue().val, 0.99);
  auto count = samplesUntilIdle();
  XCTAssertGreaterThan(count, abortSamples / 2);
  XCTAssertLessThanOrEqual(count, abortSamples + 2);

  // Aborted part way through a release that would otherwise take 2 seconds. `noteAborted` replaced the release stage, so
  // configure again, as `Voice::start` does for every note.
  gen.configure(state);
  gen.start();
  for (int index = 0; index < 1000; ++index) gen.getNextValue();
  gen.noteReleased();
  for (int index = 0; index < 100; ++index) gen.getNextValue();
  auto before = gen.value().val;
  XCTAssertGreaterThan(before, 0.9);
  gen.noteAborted();
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  XCTAssertGreaterThan(gen.getNextValue().val, before - 0.01);
  XCTAssertLessThanOrEqual(samplesUntilIdle(), abortSamples + 2);
}

@implementation EnvelopeTests

- (void)setUp {
  [super setUp];
  self.epsilon = PresetTestContextBase::epsilonValue();
}

- (void)testGateOnOff {
  auto gen = EnvelopeTestInjector::DAHDSR(0, 0, 2, 2, 1, 3);
  XCTAssertEqual(0.0, gen.value().val);
  XCTAssertEqual(StageIndex::idle, gen.activeIndex());
  XCTAssertEqual(0.0, gen.getNextValue().val);
  XCTAssertEqual(StageIndex::idle, gen.activeIndex());
  XCTAssertTrue(!gen.isGated());
  gen.start();
  XCTAssertTrue(gen.isGated());
  XCTAssertEqual(StageIndex::delay, gen.activeIndex());
  XCTAssertEqual(1.0, gen.getNextValue().val);
  XCTAssertEqual(StageIndex::hold, gen.activeIndex());
  XCTAssertTrue(gen.isGated());
  gen.noteReleased();
  XCTAssertTrue(!gen.isGated());
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
}

- (void)testDelay {
  auto gen = EnvelopeTestInjector::DAHDSR(3, 0, 0, 0, 0, 0);
  XCTAssertEqual(0.0, gen.value().val);
  XCTAssertEqual(StageIndex::idle, gen.activeIndex());
  XCTAssertEqual(0.0, gen.getNextValue().val);
  gen.start();
  XCTAssertEqual(StageIndex::delay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::attack, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
}

- (void)testDelayAborted {
  auto gen = EnvelopeTestInjector::DAHDSR(3, 0, 0, 0, 0, 0);
  XCTAssertEqual(0.0, gen.value().val);
  XCTAssertEqual(StageIndex::idle, gen.activeIndex());
  XCTAssertEqual(0.0, gen.getNextValue().val);
  gen.start();
  XCTAssertEqual(StageIndex::delay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::delay, gen.activeIndex());
gen.noteReleased();
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::idle, gen.activeIndex());
}

- (void)testNoDelayNoAttack {
  auto gen = EnvelopeTestInjector::DAHDSR(0, 0, 1, 0, 0, 0);
  gen.start();
  XCTAssertEqual(StageIndex::delay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::hold, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
}

- (void)testAttack {
  // SF2.01 8.1.2 #34: the volume envelope attack is "convex" so that the resulting gain is linear in amplitude. Each
  // value is the normalised-dB envelope value whose gain equals the progress through the attack.
  auto gen = EnvelopeTestInjector::DAHDSR(0, 10, 0, 0, 0, 0);
  gen.start();
  for (int step = 1; step <= 10; ++step) {
    auto value = gen.getNextValue().val;
    auto progress = step / 10.0;
    XCTAssertEqualWithAccuracy(value, volumeEnvelopeAttackCurve(Float(progress)), self.epsilon, @"step %d", step);
    // The gain the voice derives from this value (exact, without the 1 cB lookup table) is linear in the progress.
    auto gain = std::pow(10.0, -volumeEnvelopeToCentibels(value) / 200.0);
    XCTAssertEqualWithAccuracy(gain, progress, progress * 1.0e-5, @"step %d", step);
    if (step < 10) XCTAssertEqual(StageIndex::attack, gen.activeIndex());
  }
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
}

- (void)testAttackCurveShape {
  // Half way through the attack the gain is half of full scale (-6 dB), not -48 dB as with a linear-in-dB ramp.
  XCTAssertEqualWithAccuracy(volumeEnvelopeToCentibels(volumeEnvelopeAttackCurve(0.5_F)), 60.206, 0.001);
  XCTAssertEqual(volumeEnvelopeAttackCurve(0_F), 0_F);
  XCTAssertEqual(volumeEnvelopeAttackCurve(-1_F), 0_F);
  XCTAssertEqual(volumeEnvelopeAttackCurve(1_F), 1_F);
  // Below the 96 dB noise floor the curve is 0.
  XCTAssertEqual(volumeEnvelopeAttackCurve(1.0e-6_F), 0_F);
}

- (void)testModulationEnvelopeAttackStaysLinear {
  // The modulation envelope (gen 26) keeps a linear attack (see `Generator::enableConvexAttack`).
  auto gen = EnvelopeTestInjector::modDAHDSR(0, 10, 0, 0, 0, 0);
  gen.start();
  for (int step = 1; step <= 10; ++step) {
    XCTAssertEqualWithAccuracy(step / 10.0, gen.getNextValue().val, self.epsilon, @"step %d", step);
  }
}

- (void)testAttackAborted {
  auto gen = EnvelopeTestInjector::DAHDSR(0, 10, 0, 0, 200, 3);
  gen.start();
  XCTAssertEqualWithAccuracy(volumeEnvelopeAttackCurve(0.1_F), gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(volumeEnvelopeAttackCurve(0.2_F), gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(volumeEnvelopeAttackCurve(0.3_F), gen.getNextValue().val, self.epsilon);
  auto atRelease = gen.getNextValue().val;
  XCTAssertEqualWithAccuracy(volumeEnvelopeAttackCurve(0.4_F), atRelease, self.epsilon);
  gen.noteReleased();
  XCTAssertFalse(gen.isAttack());
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  // The release starts from the shaped value actually being heard (gain 0.4), not from the raw attack progress, so
  // there is no jump in level.
  XCTAssertEqualWithAccuracy(atRelease - 1.0 / 3.0, gen.getNextValue().val, self.epsilon);
}

- (void)testHold {
  auto gen = EnvelopeTestInjector::DAHDSR(0, 0, 3, 0, 200, 0);
  gen.start();
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::hold, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::hold, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.8, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
}

- (void)testDecay {
  auto gen = EnvelopeTestInjector::DAHDSR(0, 0, 0, 5, 500, 5);
  gen.start();
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.75, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.5, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.5, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.5, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  gen.noteReleased();
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.3, gen.getNextValue().val, self.epsilon);
}

- (void)testDecayAborted {
  auto gen = EnvelopeTestInjector::DAHDSR(0, 0, 0, 5, 500, 5);
  gen.start();
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.75, gen.getNextValue().val, self.epsilon);
  gen.noteReleased();
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.55, gen.getNextValue().val, self.epsilon);
}

- (void)testSustain {
  auto gen = EnvelopeTestInjector::DAHDSR(0, 0, 0, 0, 500, 0);
  gen.start();
  XCTAssertEqual(1, gen.getNextValue().val);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqual(0.5, gen.getNextValue().val);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  XCTAssertEqual(0.5, gen.getNextValue().val);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  XCTAssertEqual(0.5, gen.getNextValue().val);
  gen.noteReleased();
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  XCTAssertEqual(0.0, gen.getNextValue().val);
}

- (void)testRelease {
  auto gen = EnvelopeTestInjector::DAHDSR(0, 0, 0, 0, 600, 5);
  gen.start();
  XCTAssertEqualWithAccuracy(1.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.4, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.4, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  gen.noteReleased();
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.2, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::idle, gen.activeIndex());
  XCTAssertEqualWithAccuracy(0.0, gen.getNextValue().val, self.epsilon);
  XCTAssertEqual(StageIndex::idle, gen.activeIndex());
}

- (void)testVolumeEnvelopeNoteAborted {
  State::State state{self.contexts->context2.makeState(0, 64, 32)};
  auto gen = Volume();
  checkNoteAborted(self, gen, state, State::State::Index::releaseVolumeEnvelope);
}

- (void)testModulationEnvelopeNoteAborted {
  State::State state{self.contexts->context2.makeState(0, 64, 32)};
  auto gen = Modulation();
  checkNoteAborted(self, gen, state, State::State::Index::releaseModulatorEnvelope);
}

- (void)testVolumeEnvelopeSustainLevel {
  State::State state{self.contexts->context2.makeState(0, 64, 32)};
  auto gen = Volume();
  gen.configure(state);

  self.sst.setValue(state, State::State::Index::sustainVolumeEnvelope, 0);
  gen.configure(state);
  XCTAssertEqualWithAccuracy(1.0, EnvelopeTestInjector::sustain(gen), self.epsilon);

  self.sst.setValue(state, State::State::Index::sustainVolumeEnvelope, 120);
  gen.configure(state);

  std::cout << std::setprecision(15) << EnvelopeTestInjector::sustain(gen) <<'\n';
  XCTAssertEqualWithAccuracy(1.0 - 120.0 / 960.0, EnvelopeTestInjector::sustain(gen), self.epsilon);

  self.sst.setValue(state, State::State::Index::sustainVolumeEnvelope, 500);
  gen.configure(state);
  std::cout << std::setprecision(15) << EnvelopeTestInjector::sustain(gen) <<'\n';
  XCTAssertEqualWithAccuracy(1.0 - 500.0 / 960.0, EnvelopeTestInjector::sustain(gen), self.epsilon);

  self.sst.setValue(state, State::State::Index::sustainVolumeEnvelope, 900);
  gen.configure(state);
  std::cout << std::setprecision(15) << EnvelopeTestInjector::sustain(gen) <<'\n';
  XCTAssertEqualWithAccuracy(1.0 - 900.0 / 960.0, EnvelopeTestInjector::sustain(gen), self.epsilon);

  self.sst.setValue(state, State::State::Index::sustainVolumeEnvelope, 960);
  gen.configure(state);
  XCTAssertEqualWithAccuracy(0.0, EnvelopeTestInjector::sustain(gen), self.epsilon);

  self.sst.setValue(state, State::State::Index::sustainVolumeEnvelope, 1440);
  gen.configure(state);
  XCTAssertEqualWithAccuracy(0.0, EnvelopeTestInjector::sustain(gen), self.epsilon);
}

- (void)testVolumeEnvelopeSustainRoundTripsThroughVoiceGainMapping {
  // The sustain level stored in the envelope must convert back to the generator's centibel value via the same mapping
  // the voice uses to compute gain.
  State::State state{self.contexts->context2.makeState(0, 64, 32)};
  auto gen = Volume();
  for (int centibels : {0, 60, 120, 480, 900}) {
    self.sst.setValue(state, State::State::Index::sustainVolumeEnvelope, centibels);
    gen.configure(state);
    XCTAssertEqualWithAccuracy(Float(centibels), volumeEnvelopeToCentibels(EnvelopeTestInjector::sustain(gen)),
                               self.epsilon);
  }
  XCTAssertEqualWithAccuracy(1.0, centibelsToVolumeEnvelope(-10.0), self.epsilon);
  XCTAssertEqualWithAccuracy(0.0, centibelsToVolumeEnvelope(1'440.0), self.epsilon);
  XCTAssertEqualWithAccuracy(0.251188643151, SF2::DSP::centibelsToAttenuation(volumeEnvelopeToCentibels(1.0 - 120.0 / 960.0)),
                             self.epsilon);
}

- (void)testModulationEnvelopeSustainLevel {
  State::State state{self.contexts->context2.makeState(0, 64, 32)};
  auto gen = Modulation();
  gen.configure(state);

  self.sst.setValue(state, State::State::Index::sustainModulatorEnvelope, 0);
  gen.configure(state);
  std::cout << std::setprecision(15) << EnvelopeTestInjector::sustain(gen) <<'\n';
  XCTAssertEqualWithAccuracy(1.0, EnvelopeTestInjector::sustain(gen), self.epsilon);

  self.sst.setValue(state, State::State::Index::sustainModulatorEnvelope, 100);
  gen.configure(state);
  std::cout << std::setprecision(15) << EnvelopeTestInjector::sustain(gen) <<'\n';
  XCTAssertEqualWithAccuracy(0.9, EnvelopeTestInjector::sustain(gen), self.epsilon);

  self.sst.setValue(state, State::State::Index::sustainModulatorEnvelope, 500);
  gen.configure(state);
  std::cout << std::setprecision(15) << EnvelopeTestInjector::sustain(gen) <<'\n';
  XCTAssertEqualWithAccuracy(0.5, EnvelopeTestInjector::sustain(gen), self.epsilon);

  self.sst.setValue(state, State::State::Index::sustainModulatorEnvelope, 900);
  gen.configure(state);
  std::cout << std::setprecision(15) << EnvelopeTestInjector::sustain(gen) <<'\n';
  XCTAssertEqualWithAccuracy(0.1, EnvelopeTestInjector::sustain(gen), self.epsilon);
}

- (void)testKeyToMod {
  auto s1 = self.contexts->context2.makeState(0, 60, 32);
  auto gen = Volume();

  // 1s hold duration
  self.sst.setValue(s1, State::State::Index::holdVolumeEnvelope, 0);
  gen.configure(s1);
  auto duration = gen.stage(StageIndex::hold).durationInSamples();
  XCTAssertEqualWithAccuracy(s1.sampleRate(), duration, self.epsilon);

  // Track keyboard such that octave increase results in 0.5 x hold duration
  self.sst.setValue(s1, State::State::Index::midiKeyToVolumeEnvelopeHold, 100);
  // For key 60 there is no scaling so no adjustment to hold duration
  gen.configure(s1);
  duration = gen.stage(StageIndex::hold).durationInSamples();
  XCTAssertEqualWithAccuracy(s1.sampleRate(), duration, self.epsilon);

  // An octave increase should halve the duration.
  auto s2 = self.contexts->context2.makeState(0, 72, 32);
  self.sst.setValue(s2, State::State::Index::holdVolumeEnvelope, 0);
  self.sst.setValue(s2, State::State::Index::midiKeyToVolumeEnvelopeHold, 100);
  gen.configure(s2);
  duration = gen.stage(StageIndex::hold).durationInSamples();
  XCTAssertEqualWithAccuracy(s2.sampleRate() / 2.0, duration, self.epsilon);

  // An octave decrease should double the duration.
  auto s3 = self.contexts->context2.makeState(0, 48, 32);
  self.sst.setValue(s3, State::State::Index::holdVolumeEnvelope, 0);
  self.sst.setValue(s3, State::State::Index::midiKeyToVolumeEnvelopeHold, 100);
  gen.configure(s3);
  duration = gen.stage(StageIndex::hold).durationInSamples();
  XCTAssertEqualWithAccuracy(s3.sampleRate() * 2.0, duration, self.epsilon);

  // Validate spec scenario
  auto s4 = self.contexts->context2.makeState(0, 36, 32);
  self.sst.setValue(s4, State::State::Index::midiKeyToVolumeEnvelopeHold, 50);
  self.sst.setValue(s4, State::State::Index::holdVolumeEnvelope, -7973);
  gen.configure(s4);
  duration = gen.stage(StageIndex::hold).durationInSamples();
  XCTAssertEqualWithAccuracy(960, duration, 0.000001);
}

- (void)testFillBlockMatchesGetNextValue {
  // `fillBlock` (render path) must give exactly what per-sample `getNextValue` gives, for both envelope kinds, across
  // zero-length and long stages, releases and aborts at any point (including before the attack ends), ramps that
  // overshoot 1 or go below 0, and the idle tail.
  std::mt19937 random{20261127};
  std::uniform_int_distribution<int> shortStage(0, 6);
  std::uniform_int_distribution<int> longStage(0, 90);
  std::uniform_int_distribution<int> sustainLevel(0, 1000);
  std::uniform_int_distribution<int> releasePoint(0, 300);
  for (int trial = 0; trial < 400; ++trial) {
    Float delay = Float(shortStage(random));
    Float attack = Float(longStage(random));
    Float hold = Float(shortStage(random));
    Float decay = Float(longStage(random));
    int sustain = sustainLevel(random);
    Float release = Float(longStage(random));
    int releaseAt = releasePoint(random);
    bool abort = (trial % 3) == 0;
    auto label = [NSString stringWithFormat:@"trial %d (%g %g %g %g %d %g, release at %d%@)", trial, delay, attack,
                  hold, decay, sustain, release, releaseAt, abort ? @", aborted" : @""];
    checkFillBlockMatches(self, EnvelopeTestInjector::DAHDSR(delay, attack, hold, decay, sustain, release),
                          EnvelopeTestInjector::DAHDSR(delay, attack, hold, decay, sustain, release), random, 500,
                          releaseAt, abort, [@"volume " stringByAppendingString:label]);
    checkFillBlockMatches(self, EnvelopeTestInjector::modDAHDSR(delay, attack, hold, decay, sustain, release),
                          EnvelopeTestInjector::modDAHDSR(delay, attack, hold, decay, sustain, release), random, 500,
                          releaseAt, abort, [@"modulation " stringByAppendingString:label]);
  }
}

- (void)testFillBlockHoldsSustainWithoutTransitions {
  // The common case for a held note: a whole block in sustain is one fill, and the counter moves on by the block size.
  auto gen = EnvelopeTestInjector::DAHDSR(0, 1, 0, 1, 200, 10);
  gen.start();
  for (int index = 0; index < 4; ++index) gen.getNextValue();
  XCTAssertTrue(gen.activeIndex() == StageIndex::sustain);
  auto counter = gen.counter();
  auto level = gen.value().val;
  Float values[64];
  StageIndex stages[64];
  gen.fillBlock(values, stages, 64);
  for (int index = 0; index < 64; ++index) {
    XCTAssertEqual(values[index], level);
    XCTAssertTrue(stages[index] == StageIndex::sustain);
  }
  XCTAssertEqual(gen.counter(), counter - 64);
}

- (void)testFillBlockReportsAttackAsAmplitude {
  // A 10-sample convex attack: while the envelope is still in the attack, `fillBlock` reports the linear progress
  // (1/10, 2/10, ...). The sample that ends the attack is the shaped value, which the 3-sample hold then keeps.
  auto gen = EnvelopeTestInjector::DAHDSR(0, 10, 3, 5, 200, 20);
  gen.start();
  Float values[12];
  StageIndex stages[12];
  gen.fillBlock(values, stages, 12);
  for (int index = 0; index < 9; ++index) {
    XCTAssertTrue(stages[index] == StageIndex::attack, @"sample %d", index);
    XCTAssertEqualWithAccuracy(values[index], Float(index + 1) / 10_F, 1.0e-6, @"sample %d", index);
  }
  for (int index = 9; index < 12; ++index) {
    XCTAssertTrue(stages[index] == StageIndex::hold, @"sample %d", index);
    XCTAssertEqual(values[index], gen.value().val, @"sample %d", index);
  }
  XCTAssertEqualWithAccuracy(gen.value().val, 1.0, 1.0e-6);
}

- (void)testReleaseDuringBlockAttackStartsFromShapedLevel {
  // `fillBlock` does not shape attack samples, so the release must work out the shaped level when it interrupts the
  // attack: the same level `getNextValue` would have reached, with no jump.
  auto gen = EnvelopeTestInjector::DAHDSR(0, 100, 0, 5, 200, 50);
  gen.start();
  Float values[30];
  StageIndex stages[30];
  gen.fillBlock(values, stages, 30);
  XCTAssertTrue(gen.activeIndex() == StageIndex::attack);
  auto progress = gen.attackAmplitude();
  XCTAssertEqualWithAccuracy(progress, 0.3, 1.0e-6);
  gen.noteReleased();
  XCTAssertTrue(gen.activeIndex() == StageIndex::release);
  XCTAssertEqual(gen.value().val, volumeEnvelopeAttackCurve(progress));
}

- (void)testHoldOfMinus32768IsNoHold {
  // SF2.01 8.1.2 #27 / #35: "The most negative number (-32768) conventionally indicates no hold phase." This used to be
  // clamped to -12000, a 1 ms hold. Key number scaling must not bring the hold back.
  for (int key : {36, 60, 96}) {
    auto state = self.contexts->context2.makeState(0, key, 32);
    self.sst.setValue(state, State::State::Index::holdVolumeEnvelope, -32'768);
    self.sst.setValue(state, State::State::Index::midiKeyToVolumeEnvelopeHold, 100);
    self.sst.setValue(state, State::State::Index::holdModulatorEnvelope, -32'768);
    self.sst.setValue(state, State::State::Index::midiKeyToModulatorEnvelopeHold, 100);
    auto volume = Volume();
    volume.configure(state);
    XCTAssertEqual(volume.stage(StageIndex::hold).durationInSamples(), 0, @"key %d", key);
    auto modulation = Modulation();
    modulation.configure(state);
    XCTAssertEqual(modulation.stage(StageIndex::hold).durationInSamples(), 0, @"key %d", key);

    // One timecent more is the shortest hold the range allows (1 ms), with key scaling applied as before.
    self.sst.setValue(state, State::State::Index::holdVolumeEnvelope, -12'000);
    volume.configure(state);
    XCTAssertGreaterThan(volume.stage(StageIndex::hold).durationInSamples(), 0, @"key %d", key);
  }
}

/// Make a key 60 state (no key number scaling) whose volume envelope stages all last 1 second, with full sustain.
static State::State makeOneSecondStagesState(EnvelopeTests* self) {
  using Index = State::State::Index;
  auto state = self.contexts->context2.makeState(0, 60, 32);
  for (auto index : {Index::delayVolumeEnvelope, Index::attackVolumeEnvelope, Index::holdVolumeEnvelope,
                     Index::decayVolumeEnvelope, Index::releaseVolumeEnvelope, Index::sustainVolumeEnvelope}) {
    self.sst.setValue(state, index, 0);
  }
  return state;
}

/// Accuracy for an envelope level at the end of a ramp. The envelope works each value out from the start of the ramp
/// (`Generator::segmentValue`), so the error is a few `Float` ulps whatever the length of the ramp.
static constexpr double levelAccuracy = 1e-6;

/// @returns the number of samples for a time in timecents, as the envelope works it out
static int samplesFor(const State::State& state, Float timecents) {
  return int(std::round(state.sampleRate() * DSP::centsToSeconds(timecents)));
}

- (void)testUpdateWithUnchangedValuesDoesNothing {
  // `Voice::channelStateChanged` updates every envelope on every meaningful MIDI change. With no change to the
  // envelope's generators, nothing about the envelope may change.
  auto state = makeOneSecondStagesState(self);
  auto gen = Volume();
  gen.configure(state);
  for (int index = 0; index < 70'000; ++index) gen.getNextValue();
  XCTAssertEqual(StageIndex::attack, gen.activeIndex());
  auto counter = gen.counter();
  auto increment = gen.stage(StageIndex::attack).increment();
  gen.update(state);
  XCTAssertEqual(StageIndex::attack, gen.activeIndex());
  XCTAssertEqual(counter, gen.counter());
  XCTAssertEqual(increment, gen.stage(StageIndex::attack).increment());
}

- (void)testUpdateDuringDelayAndHoldCountsTimeAlreadySpent {
  using Index = State::State::Index;
  auto state = makeOneSecondStagesState(self);
  auto gen = Volume();
  gen.configure(state);
  auto oneSecond = samplesFor(state, 0);

  // Delay: 1000 samples in, shortened to 0.5 s.
  for (int index = 0; index < 1000; ++index) gen.getNextValue();
  XCTAssertEqual(StageIndex::delay, gen.activeIndex());
  self.sst.setValue(state, Index::delayVolumeEnvelope, -1200);
  gen.update(state);
  XCTAssertEqual(StageIndex::delay, gen.activeIndex());
  XCTAssertEqual(samplesFor(state, -1200) - 1000, gen.counter());

  // Shortened to less than the time already spent: the attack starts on the next sample, from 0.
  self.sst.setValue(state, Index::delayVolumeEnvelope, -32'768);
  gen.update(state);
  XCTAssertEqual(0, gen.counter());
  gen.getNextValue();
  XCTAssertEqual(StageIndex::attack, gen.activeIndex());

  // Hold: 1000 samples in, lengthened to 2 s.
  while (gen.activeIndex() != StageIndex::hold) gen.getNextValue();
  for (int index = 0; index < 1000; ++index) gen.getNextValue();
  XCTAssertEqual(oneSecond - 1000, gen.counter());
  self.sst.setValue(state, Index::holdVolumeEnvelope, 1200);
  gen.update(state);
  XCTAssertEqual(StageIndex::hold, gen.activeIndex());
  XCTAssertEqual(samplesFor(state, 1200) - 1000, gen.counter());
  XCTAssertEqualWithAccuracy(1.0, gen.value().val, self.epsilon);
}

- (void)testUpdateDuringAttackKeepsProgress {
  using Index = State::State::Index;
  auto state = makeOneSecondStagesState(self);
  self.sst.setValue(state, Index::delayVolumeEnvelope, -32'768);
  auto gen = Volume();
  gen.configure(state);
  auto oneSecond = samplesFor(state, 0);

  // A quarter of the way through a 1 s attack, make it 4 s long: the remaining 3/4 take 3 s.
  for (int index = 0; index < oneSecond / 4; ++index) gen.getNextValue();
  XCTAssertEqual(StageIndex::attack, gen.activeIndex());
  auto progress = gen.attackAmplitude();
  XCTAssertEqualWithAccuracy(0.25, progress, 1e-3);
  self.sst.setValue(state, Index::attackVolumeEnvelope, 2400);
  gen.update(state);
  XCTAssertEqual(StageIndex::attack, gen.activeIndex());
  XCTAssertEqual(progress, gen.attackAmplitude());
  auto fourSeconds = samplesFor(state, 2400);
  XCTAssertEqual(int(std::ceil((1.0 - progress) * fourSeconds)), gen.counter());
  gen.getNextValue();
  XCTAssertEqualWithAccuracy(progress + 1.0 / fourSeconds, gen.attackAmplitude(), 1e-6);

  // The attack still ends at full scale.
  while (gen.activeIndex() == StageIndex::attack) gen.getNextValue();
  XCTAssertEqual(StageIndex::hold, gen.activeIndex());
  XCTAssertEqualWithAccuracy(1.0, gen.value().val, levelAccuracy);
}

- (void)testUpdateOfSustainLevelRampsFromCurrentValue {
  using Index = State::State::Index;
  auto state = makeOneSecondStagesState(self);
  for (auto index : {Index::delayVolumeEnvelope, Index::attackVolumeEnvelope, Index::holdVolumeEnvelope}) {
    self.sst.setValue(state, index, -32'768);
  }
  self.sst.setValue(state, Index::sustainVolumeEnvelope, 480); // half way to the noise floor
  auto gen = Volume();
  gen.configure(state);
  while (gen.activeIndex() != StageIndex::sustain) gen.getNextValue();
  auto first = centibelsToVolumeEnvelope(480);
  XCTAssertEqualWithAccuracy(first, gen.value().val, levelAccuracy);

  // Lower the sustain level while sustaining: back into the decay stage, from the current value, at the decay rate.
  auto current = gen.value().val;
  self.sst.setValue(state, Index::sustainVolumeEnvelope, 720);
  gen.update(state);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqual(current, gen.value().val);
  auto second = centibelsToVolumeEnvelope(720);
  auto oneSecond = samplesFor(state, 0);
  XCTAssertEqual(int(std::floor((current - second) * oneSecond)), gen.counter());
  auto before = gen.value().val;
  auto after = gen.getNextValue().val;
  XCTAssertLessThan(after, before);
  XCTAssertEqualWithAccuracy(before - after, 1.0 / oneSecond, 1e-6);
  while (gen.activeIndex() == StageIndex::decay) gen.getNextValue();
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  XCTAssertEqualWithAccuracy(second, gen.value().val, levelAccuracy);

  // Raise it again: the envelope rises to it at the same rate.
  self.sst.setValue(state, Index::sustainVolumeEnvelope, 240);
  gen.update(state);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  before = gen.value().val;
  after = gen.getNextValue().val;
  XCTAssertEqualWithAccuracy(after - before, 1.0 / oneSecond, 1e-6);
  while (gen.activeIndex() == StageIndex::decay) gen.getNextValue();
  XCTAssertEqualWithAccuracy(centibelsToVolumeEnvelope(240), gen.value().val, levelAccuracy);
}

- (void)testUpdateDuringReleaseChangesRateButNotAbortedRelease {
  using Index = State::State::Index;
  auto state = makeOneSecondStagesState(self);
  for (auto index : {Index::delayVolumeEnvelope, Index::attackVolumeEnvelope, Index::holdVolumeEnvelope}) {
    self.sst.setValue(state, index, -32'768);
  }
  auto gen = Volume();
  gen.configure(state);
  for (int index = 0; index < 100; ++index) gen.getNextValue();
  gen.noteReleased();
  for (int index = 0; index < 1000; ++index) gen.getNextValue();
  auto oneSecond = samplesFor(state, 0);

  // Make the release 4 times faster. The value carries on from where it was.
  self.sst.setValue(state, Index::releaseVolumeEnvelope, -2400);
  gen.update(state);
  XCTAssertEqual(StageIndex::release, gen.activeIndex());
  auto quarterSecond = samplesFor(state, -2400);
  XCTAssertEqual(quarterSecond, gen.counter());
  auto before = gen.value().val;
  XCTAssertEqualWithAccuracy(1.0 - 1000.0 / oneSecond, before, levelAccuracy);
  auto after = gen.getNextValue().val;
  XCTAssertEqualWithAccuracy(before - after, 1.0 / quarterSecond, 1e-6);

  // An aborted note keeps its short release whatever the release generator says.
  gen.noteAborted();
  auto abortSamples = int(std::round(state.sampleRate() * Generator::noteAbortReleaseDuration));
  auto counter = gen.counter();
  XCTAssertEqual(abortSamples, counter);
  self.sst.setValue(state, Index::releaseVolumeEnvelope, 2400);
  gen.update(state);
  XCTAssertEqual(counter, gen.counter());
  XCTAssertEqualWithAccuracy(-1.0 / abortSamples, gen.stage(StageIndex::release).increment(), 1e-9);
}

- (void)testModulationEnvelopeUpdateDuringDecay {
  using Index = State::State::Index;
  auto state = self.contexts->context2.makeState(0, 60, 32);
  for (auto index : {Index::delayModulatorEnvelope, Index::attackModulatorEnvelope, Index::holdModulatorEnvelope}) {
    self.sst.setValue(state, index, -32'768);
  }
  self.sst.setValue(state, Index::decayModulatorEnvelope, 0);
  self.sst.setValue(state, Index::sustainModulatorEnvelope, 1000); // decay to 0
  auto gen = Modulation();
  gen.configure(state);
  auto oneSecond = samplesFor(state, 0);
  while (gen.activeIndex() != StageIndex::decay) gen.getNextValue();
  for (int index = 0; index < oneSecond / 4; ++index) gen.getNextValue();
  auto before = gen.value().val;

  // Decay half as fast to a sustain level of 50%: carry on from the current value.
  self.sst.setValue(state, Index::decayModulatorEnvelope, 1200);
  self.sst.setValue(state, Index::sustainModulatorEnvelope, 500);
  gen.update(state);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqual(before, gen.value().val);
  auto twoSeconds = samplesFor(state, 1200);
  XCTAssertEqual(int(std::floor((before - 0.5) * twoSeconds)), gen.counter());
  auto after = gen.getNextValue().val;
  XCTAssertEqualWithAccuracy(before - after, 1.0 / twoSeconds, 1e-6);
  while (gen.activeIndex() == StageIndex::decay) gen.getNextValue();
  XCTAssertEqualWithAccuracy(0.5, gen.value().val, levelAccuracy);
}

/// The generators of one envelope that `checkKeyScalingUpdate` uses
struct EnvelopeGenerators {
  State::State::Index delay;
  State::State::Index attack;
  State::State::Index hold;
  State::State::Index keyToHold;
  State::State::Index decay;
  State::State::Index keyToDecay;
  State::State::Index sustain;
};

/**
 Changing the key number scaling of the hold (#31, #39) or decay (#32, #40) time while the envelope is in that stage
 changes the stage from where it is, like a change of the time itself. Key 72 is 12 keys above 60, so a scaling of 100
 timecents per key shortens a stage by 1200 timecents, to half its length.
 */
template <EnvelopeGenerator T>
static void checkKeyScalingUpdate(EnvelopeTests* self, T& gen, const EnvelopeGenerators& gens, int sustain,
                                  Float sustainLevel) {
  auto state = self.contexts->context2.makeState(0, 72, 32);
  self.sst.setValue(state, gens.delay, -32'768);
  self.sst.setValue(state, gens.attack, -32'768);
  self.sst.setValue(state, gens.hold, 0);      // 1 s
  self.sst.setValue(state, gens.keyToHold, 0);
  self.sst.setValue(state, gens.decay, 0);     // 1 s full scale
  self.sst.setValue(state, gens.keyToDecay, 0);
  self.sst.setValue(state, gens.sustain, sustain);
  gen.configure(state);
  auto oneSecond = samplesFor(state, 0);
  auto halfSecond = samplesFor(state, -1200);

  // Hold: 1000 samples in, then scale by key.
  while (gen.activeIndex() != StageIndex::hold) gen.getNextValue();
  for (int index = 0; index < 1000; ++index) gen.getNextValue();
  XCTAssertEqual(oneSecond - 1000, gen.counter());
  self.sst.setValue(state, gens.keyToHold, 100);
  gen.update(state);
  XCTAssertEqual(StageIndex::hold, gen.activeIndex());
  XCTAssertEqual(halfSecond - 1000, gen.counter());

  // A hold of -32768 means no hold, whatever the key scaling (8.1.2 #27, #35), so the decay starts on the next sample.
  self.sst.setValue(state, gens.hold, -32'768);
  gen.update(state);
  XCTAssertEqual(0, gen.counter());
  gen.getNextValue();
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());

  // Decay: 1000 samples in at 1 s full scale, then scale by key. It carries on from the current value at twice the rate.
  for (int index = 0; index < 999; ++index) gen.getNextValue();
  auto before = gen.value().val;
  XCTAssertEqualWithAccuracy(1.0 - 1000.0 / oneSecond, before, levelAccuracy);
  self.sst.setValue(state, gens.keyToDecay, 100);
  gen.update(state);
  XCTAssertEqual(StageIndex::decay, gen.activeIndex());
  XCTAssertEqual(before, gen.value().val);
  XCTAssertEqual(int(std::floor((before - sustainLevel) * halfSecond)), gen.counter());
  auto after = gen.getNextValue().val;
  XCTAssertEqualWithAccuracy(before - after, 1.0 / halfSecond, 1e-6);
  while (gen.activeIndex() == StageIndex::decay) gen.getNextValue();
  XCTAssertEqual(StageIndex::sustain, gen.activeIndex());
  XCTAssertEqualWithAccuracy(sustainLevel, gen.value().val, levelAccuracy);

  // Back at key 60 the scaling has no effect, so changing it there leaves a sounding envelope alone.
  auto key60 = self.contexts->context2.makeState(0, 60, 32);
  for (auto index : {gens.delay, gens.attack, gens.hold, gens.decay}) self.sst.setValue(key60, index, 0);
  gen.configure(key60);
  for (int index = 0; index < 1000; ++index) gen.getNextValue();
  auto counter = gen.counter();
  auto stage = gen.activeIndex();
  self.sst.setValue(key60, gens.keyToHold, 100);
  self.sst.setValue(key60, gens.keyToDecay, 100);
  gen.update(key60);
  XCTAssertEqual(stage, gen.activeIndex());
  XCTAssertEqual(counter, gen.counter());
}

- (void)testVolumeEnvelopeUpdateOfKeyScaling {
  using Index = State::State::Index;
  auto gen = Volume();
  checkKeyScalingUpdate(self, gen, {Index::delayVolumeEnvelope, Index::attackVolumeEnvelope, Index::holdVolumeEnvelope,
                                    Index::midiKeyToVolumeEnvelopeHold, Index::decayVolumeEnvelope,
                                    Index::midiKeyToVolumeEnvelopeDecay, Index::sustainVolumeEnvelope},
                        480, centibelsToVolumeEnvelope(480));
}

- (void)testModulationEnvelopeUpdateOfKeyScaling {
  using Index = State::State::Index;
  auto gen = Modulation();
  checkKeyScalingUpdate(self, gen, {Index::delayModulatorEnvelope, Index::attackModulatorEnvelope,
                                    Index::holdModulatorEnvelope, Index::midiKeyToModulatorEnvelopeHold,
                                    Index::decayModulatorEnvelope, Index::midiKeyToModulatorEnvelopeDecay,
                                    Index::sustainModulatorEnvelope},
                        500, 0.5);
}

- (void)testLongDecayEndsOnSustainLevel {
  // The envelope used to add the increment to the previous value every sample. In 32-bit `Float` that drifted: a decay
  // of 8000 timecents (about 101.6 s, the longest) ended up to 6.4e-2 (about 6 dB) away from its sustain level, and
  // even a 1 s decay missed by 7e-4. Each value is now worked out from the start of the stage. Check both ways of
  // running the envelope, sample by sample and in blocks, which must also agree exactly.
  using Index = State::State::Index;
  for (int decay : {0, 3'600, 5'885, 8'000}) { // 1 s, 8 s, 30 s, 101.6 s
    auto state = self.contexts->context2.makeState(0, 60, 32);
    for (auto index : {Index::delayVolumeEnvelope, Index::attackVolumeEnvelope, Index::holdVolumeEnvelope}) {
      self.sst.setValue(state, index, -32'768);
    }
    self.sst.setValue(state, Index::decayVolumeEnvelope, decay);
    self.sst.setValue(state, Index::sustainVolumeEnvelope, 480);
    auto level = centibelsToVolumeEnvelope(480);

    auto bySample = Volume();
    bySample.configure(state);
    size_t samples = 0;
    while (bySample.activeIndex() != StageIndex::sustain) {
      bySample.getNextValue();
      ++samples;
    }
    XCTAssertEqualWithAccuracy(level, bySample.value().val, levelAccuracy, @"decay %d", decay);
    XCTAssertGreaterThan(samples, size_t(0.3 * samplesFor(state, decay)), @"decay %d", decay);

    auto byBlock = Volume();
    byBlock.configure(state);
    constexpr size_t blockSize = 64;
    Float values[blockSize];
    StageIndex stages[blockSize];
    size_t blockSamples = 0;
    Float last = 0_F;
    while (blockSamples < samples) {
      auto count = std::min(blockSize, samples - blockSamples);
      byBlock.fillBlock(values, stages, count);
      blockSamples += count;
      last = values[count - 1];
    }
    XCTAssertEqual(StageIndex::sustain, byBlock.activeIndex(), @"decay %d", decay);
    XCTAssertEqual(bySample.value().val, last, @"decay %d", decay);
  }
}

@end
