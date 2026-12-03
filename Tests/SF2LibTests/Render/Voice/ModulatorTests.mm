// Copyright © 2020 Brad Howes. All rights reserved.

#include <iostream>
#include <memory>

#include "SampleBasedContexts.hpp"

#include "SF2File/Entity/Generator/Index.hpp"
#include "SF2File/Entity/Modulator/Modulator.hpp"
#include "SF2Lib/Render/Voice/State/Modulator.hpp"
#include "SF2Lib/Render/Voice/State/State.hpp"

using namespace SF2;
using namespace SF2::Entity::Modulator;
using namespace SF2::Render;
using namespace SF2::Render::Voice;
using namespace SF2::Entity::Generator;

/// Tolerance for modulator values (in cents or centibels, up to ~12700). An absolute 1e-6 is finer than a float can
/// resolve at those magnitudes, so use a relative tolerance of 1e-6, a few float ULPs.
static double relativeAccuracy(double expected) { return std::abs(expected) * 1.0e-6; }

@interface ModulatorTests : SamplePlayingTestCase
@property (nonatomic) MIDI::ChannelState* channelState;
@property (nonatomic) State::State* state;
@end

@implementation ModulatorTests

@synthesize channelState;
@synthesize state;

- (void)setUp {
  [super setUp]; // creates `contexts`
  self.epsilon = PresetTestContextBase::epsilonValue();
  self.channelState = new MIDI::ChannelState();
  self.state = new State::State(44100.0);
}

- (void)tearDown {
  [super tearDown];
}

- (void)testKeyVelocityToInitialAttenuation {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[0]};
  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, -1);

  State::Modulator modulator{config};
  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, 127);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);

  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, 64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 119.049498788827904,
                             relativeAccuracy(119.049498788827904));

  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, 1);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 841.521488382382699,
                             relativeAccuracy(841.521488382382699));

  // std::cout << modulator.description() << '\n';
  XCTAssertEqual("Sv: velocity(uni/+-/concave) Av: none(uni/-+/linear) dest: initialAttenuation amount: 960 trans: linear",
                 modulator.description());
}

- (void)testKeyVelocityToFilterCutoff {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[1]};
  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, -1);

  State::Modulator modulator{config};
  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, 127);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), -18.75, self.epsilon);

  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, 64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), -1200.0, self.epsilon);

  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, 1);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), config.amount() * 127.0 / 128.0, self.epsilon);
}

- (void)testChannelPressureToVibratoLFOPitchDepth {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[2]};
  State::Modulator modulator{config};
  self.channelState->setChannelPressure(0);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);

  self.channelState->setChannelPressure(64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 25.0, self.epsilon);

  self.channelState->setChannelPressure(127);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), config.amount() * 127.0 / 128.0, self.epsilon);
}

- (void)testCC1ToVibratoLFOPitchDepth {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[3]};
  XCTAssertEqual(1, config.source().ccIndex().value);
  State::Modulator modulator{config};

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::modulationWheelMSB, 0);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::modulationWheelMSB, 64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 25.0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::modulationWheelMSB, 127);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), config.amount() * 127.0 / 128.0, self.epsilon);
}

- (void)testCC7ToInitialAttenuation {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[4]};
  XCTAssertEqual(7, config.source().ccIndex().value);

  State::Modulator modulator{config};

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::volumeMSB, 0);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 960.0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::volumeMSB, 64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 119.049498788827904,
                             relativeAccuracy(119.049498788827904));

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::volumeMSB, 127);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);
}

- (void)testCC10ToPanPosition {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[5]};
  XCTAssertEqual(10, config.source().ccIndex().value);
  State::Modulator modulator{config};

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::panMSB, 0);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), -500, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::panMSB, 64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::panMSB, 127);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState),
                             config.amount() * DSPHeaders::DSP::unipolarToBipolar(127.0 / 128.0),
                             self.epsilon);
}

- (void)testCC11ToInitialAttenuation {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[6]};
  XCTAssertEqual(11, config.source().ccIndex().value);
  State::Modulator modulator{config};

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::expressionMSB, 0);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 960.0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::expressionMSB, 64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 119.049498788827904,
                             relativeAccuracy(119.049498788827904));

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::expressionMSB, 127);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);
}

- (void)testCC91ToReverbSend {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[7]};
  XCTAssertEqual(91, config.source().ccIndex().value);
  State::Modulator modulator{config};

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::effectsDepth1, 0);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::effectsDepth1, 64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 100.0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::effectsDepth1, 127);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), config.amount() * 127.0 / 128.0, self.epsilon);
}

- (void)testCC93ToChorusSend {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[8]};
  XCTAssertEqual(93, config.source().ccIndex().value);
  State:: Modulator modulator{config};

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::effectsDepth3, 0);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::effectsDepth3, 64);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 100.0, self.epsilon);

  self.channelState->setContinuousControllerValue(MIDI::ControlChange::effectsDepth3, 127);
  XCTAssertEqualWithAccuracy( modulator.value(*self.state, *self.channelState), config.amount() * 127.0 / 128.0, self.epsilon);
}

- (void)testPitchWheelToInitialPitch {
  const Entity::Modulator::Modulator& config{Entity::Modulator::Modulator::defaults[9]};
  XCTAssertEqual(Entity::Modulator::Source::GeneralIndex::pitchWheel, config.source().generalIndex());
  State::Modulator modulator{config};

  self.channelState->setPitchWheelSensitivity(0);

  self.channelState->setPitchWheelValue(0);
  XCTAssertEqualWithAccuracy( modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);
  self.channelState->setPitchWheelValue(64);
  XCTAssertEqualWithAccuracy( modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);
  self.channelState->setPitchWheelValue(127);
  XCTAssertEqualWithAccuracy( modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);

  self.channelState->setPitchWheelSensitivity(127);

  self.channelState->setPitchWheelValue(0);
  XCTAssertEqualWithAccuracy( modulator.value(*self.state, *self.channelState), -12600.78125, self.epsilon);
  self.channelState->setPitchWheelValue(8192);
  XCTAssertEqualWithAccuracy( modulator.value(*self.state, *self.channelState), 0.0, self.epsilon);
  self.channelState->setPitchWheelValue(SF2::MIDI::ChannelState::maxPitchWheelValue);
  XCTAssertEqualWithAccuracy(modulator.value(*self.state, *self.channelState), 12599.2430686950684,
                             relativeAccuracy(12599.2430686950684));
}

- (void)testKeyValueProvider {
  auto src = Source(Source::GeneralIndex::noteOnKey);
  State::Modulator mod{Modulator(src, Index::sustainVolumeEnvelope, 3.0, Source(), Transformer())};
  XCTAssertEqualWithAccuracy(0.0, mod.value(*self.state, *self.channelState), self.epsilon);
  self.sst.setValue(*self.state, Index::forcedMIDIKey, 64);
  XCTAssertEqualWithAccuracy(1.5, mod.value(*self.state, *self.channelState), self.epsilon);
  self.sst.setValue(*self.state, Index::forcedMIDIKey, 127);
  XCTAssertEqualWithAccuracy(2.9765625, mod.value(*self.state, *self.channelState), self.epsilon);
}

- (void)testVelocityValueProvider {
  auto src = Source(Source::GeneralIndex::noteOnVelocity);
  State::Modulator mod{Modulator(src, Index::sustainVolumeEnvelope, 3.0, Source(), Transformer())};
  XCTAssertEqualWithAccuracy(0.0, mod.value(*self.state, *self.channelState), self.epsilon);
  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, 64);
  XCTAssertEqualWithAccuracy(1.5, mod.value(*self.state, *self.channelState), self.epsilon);
  self.sst.setValue(*self.state, Index::forcedMIDIVelocity, 127);
  XCTAssertEqualWithAccuracy(2.9765625, mod.value(*self.state, *self.channelState), self.epsilon);
}

- (void)testKeyPressureValueProvider {
  auto state{self.contexts->context0.makeState(0, 60, 100)};
  auto src = Source(Source::GeneralIndex::keyPressure);
  State::Modulator mod{Modulator(src, Index::sustainVolumeEnvelope, 3.0, Source(), Transformer())};
  XCTAssertEqualWithAccuracy(0.0, mod.value(state, *self.channelState), self.epsilon);
  self.channelState->setNotePressure(60, 64);
  XCTAssertEqualWithAccuracy(1.5, mod.value(state, *self.channelState), self.epsilon);
  self.channelState->setNotePressure(60, 127);
  XCTAssertEqualWithAccuracy(2.9765625, mod.value(state, *self.channelState), self.epsilon);
}

- (void)testKeyPressureFollowsPlayedKeyNotForcedKey {
  // Polyphonic Key Pressure is addressed to the key that was played. A zone's forcedMIDIKey (8.1.2 #46) changes the key
  // used for DSP, but must not change which key's pressure a voice follows. This used to read the forced key.
  //
  // `State::Modulator` keeps a reference to its configuration, so it must outlive `state`.
  const Modulator config{Source(Source::GeneralIndex::keyPressure), Index::chorusEffectSend, 1000, Source(),
                         Transformer()};
  auto state{self.contexts->context0.makeState(0, 60, 100)};
  self.sst.setValue(state, Index::forcedMIDIKey, 100);
  XCTAssertEqual(100, state.key());
  XCTAssertEqual(60, state.eventKey());

  self.sst.addModulator(state, config);
  state.updateStateMods(*self.channelState);
  auto unpressed = state.modulated(Index::chorusEffectSend);

  // Pressure on the forced key has no effect.
  self.channelState->setNotePressure(100, 127);
  state.updateStateMods(*self.channelState);
  XCTAssertEqualWithAccuracy(unpressed, state.modulated(Index::chorusEffectSend), self.epsilon);

  // Pressure on the played key does.
  self.channelState->setNotePressure(60, 127);
  state.updateStateMods(*self.channelState);
  XCTAssertEqualWithAccuracy(unpressed + 1000.0 * 127.0 / 128.0, state.modulated(Index::chorusEffectSend),
                             self.epsilon);
}

@end
