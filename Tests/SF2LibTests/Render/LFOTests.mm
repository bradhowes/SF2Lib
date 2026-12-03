// Copyright © 2021 Brad Howes. All rights reserved.

#include <vector>

#include "SampleBasedContexts.hpp"

#include "SF2File/Entity/Generator/Index.hpp"
#include "SF2Lib/Render/LFO.hpp"
#include "SF2Lib/Render/Voice/State/State.hpp"

using namespace SF2::Entity;
using namespace SF2::Render;
using namespace SF2::Render::Voice;

namespace SF2::Render {

struct LFOTestInjector {
  static ModLFO makeMod(Float sampleRate, Float frequency, Float delay) { return ModLFO(sampleRate, frequency, delay); }
  static VibLFO makeVib(Float sampleRate, Float frequency, Float delay) { return VibLFO(sampleRate, frequency, delay); }

  ModLFO::Value delaySampleCount(ModLFO& lfo) const noexcept { return ModLFO::Value(Float(lfo.delaySampleCount_)); }
  ModLFO::Value increment(ModLFO& lfo) const noexcept { return ModLFO::Value(lfo.increment_); }

  VibLFO::Value delaySampleCount(VibLFO& lfo) const noexcept { return VibLFO::Value(Float(lfo.delaySampleCount_)); }
  VibLFO::Value increment(VibLFO& lfo) const noexcept { return VibLFO::Value(lfo.increment_); }
};
}

@interface LFOTests : SamplePlayingTestCase
@end

@implementation LFOTests

- (void)setUp {
  self.epsilon = PresetTestContextBase::epsilonValue();
  [super setUp];
}

- (void)tearDown {
  [super tearDown];
}

- (void)testSamples {
  auto osc = LFOTestInjector::makeMod(8.0, 1.0, 0.0);
  XCTAssertEqualWithAccuracy(osc.value().val, 0.0, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.value().val, 0.5, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.value().val, 0.5, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.5, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.value().val, 1.0, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.value().val, 1.0, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, 1.0, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.5, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, -0.5, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, -1.0, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, -0.5, self.epsilon);
  XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
}

- (void)testDelay {
  {
    auto osc = LFOTestInjector::makeMod(8.0, 1.0, 0.125);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.5, self.epsilon);
  }
  {
    auto osc = LFOTestInjector::makeMod(8.0, 1.0, 0.25);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.5, self.epsilon);
  }
}

- (void)testConfig {
  {
    auto osc = LFOTestInjector::makeMod(8.0, 1.0, 0.125);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.5, self.epsilon);
  }
  {
    auto osc = LFOTestInjector::makeMod(8.0, 1.0, 0.0);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.5, self.epsilon);
  }
  {
    auto osc = LFOTestInjector::makeMod(8.0, 2.0, 0.0);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 1.0, self.epsilon);
  }
  {
    auto osc = LFOTestInjector::makeMod(8.0, 1.0, 0.0);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.0, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 0.5, self.epsilon);
    XCTAssertEqualWithAccuracy(osc.getNextValue().val, 1.0, self.epsilon);
  }
}

- (void)testConfigFromState {
  LFOTestInjector lti;
  State::State state{self.contexts->context2.makeState(0, 64, 32)};
  auto osc = VibLFO();

  self.sst.setValue(state, Generator::Index::delayVibratoLFO, -32768);
  self.sst.setValue(state, Generator::Index::frequencyVibratoLFO, 0);
  osc.configure(state);

  XCTAssertEqual(lti.delaySampleCount(osc).val, 0);
  XCTAssertEqualWithAccuracy(lti.increment(osc).val, 0.000681316576304, self.epsilon);

  self.sst.setValue(state, Generator::Index::delayVibratoLFO, -7972); // ~10 msec
  osc.configure(state);

  XCTAssertEqual(lti.delaySampleCount(osc).val, 480);
  self.sst.setValue(state, Generator::Index::delayVibratoLFO, 0);
}

- (void)testUpdateKeepsPhaseAndDirection {
  // SF2.01 9.5: modulators act in real time, so a change of LFO frequency while a note sounds must apply without
  // restarting the LFO or making its value jump.
  LFOTestInjector lti;
  State::State state{self.contexts->context2.makeState(0, 64, 32)};
  self.sst.setValue(state, Generator::Index::delayModulatorLFO, -32768);
  self.sst.setValue(state, Generator::Index::frequencyModulatorLFO, 0);
  auto osc = ModLFO();
  osc.configure(state);
  auto increment = lti.increment(osc).val;

  // Run past the first peak, so the LFO is heading down.
  int samples = int(1.5 / increment);
  for (int index = 0; index < samples; ++index) osc.getNextValue();
  auto value = osc.value().val;
  XCTAssertLessThan(lti.increment(osc).val, 0.0);

  // Unchanged values change nothing.
  osc.update(state);
  XCTAssertEqual(lti.increment(osc).val, -increment);

  // One octave up: twice the rate, same direction and value.
  self.sst.setValue(state, Generator::Index::frequencyModulatorLFO, 1200);
  osc.update(state);
  XCTAssertEqual(osc.value().val, value);
  // `lfoCentsToFrequency` uses a lookup table, so allow for its precision in the doubled rate.
  XCTAssertEqualWithAccuracy(lti.increment(osc).val, -2.0 * increment, 1e-6);
  XCTAssertEqual(osc.getNextValue().val, value);
  XCTAssertEqual(osc.value().val, value + lti.increment(osc).val);
}

- (void)testUpdateOfDelayCountsTimeAlreadySpent {
  LFOTestInjector lti;
  State::State state{self.contexts->context2.makeState(0, 64, 32)};
  self.sst.setValue(state, Generator::Index::delayVibratoLFO, 0); // 1 second
  auto osc = VibLFO();
  osc.configure(state);
  auto oneSecond = lti.delaySampleCount(osc).val;
  XCTAssertEqualWithAccuracy(oneSecond, state.sampleRate(), 1.0);

  for (int index = 0; index < 1000; ++index) osc.getNextValue();
  self.sst.setValue(state, Generator::Index::delayVibratoLFO, 1200); // 2 seconds
  osc.update(state);
  auto twoSeconds = size_t(state.sampleRate() * SF2::DSP::lfoDelayTimecentsToSeconds(1200));
  XCTAssertEqual(lti.delaySampleCount(osc).val, SF2::Float(twoSeconds - 1000));

  // Shorter than the time already spent: the LFO starts on the next sample.
  self.sst.setValue(state, Generator::Index::delayVibratoLFO, -32768);
  osc.update(state);
  XCTAssertEqual(lti.delaySampleCount(osc).val, 0);
  osc.getNextValue();
  XCTAssertGreaterThan(osc.value().val, 0.0);

  // Once running, a new delay does not pause it again.
  self.sst.setValue(state, Generator::Index::delayVibratoLFO, 1200);
  osc.update(state);
  XCTAssertEqual(lti.delaySampleCount(osc).val, 0);
}

@end
