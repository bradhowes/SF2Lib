// Copyright © 2026 Brad Howes. All rights reserved.

#include <cmath>

#include <XCTest/XCTest.h>

#include "SampleBasedContexts.hpp"
#include "SF2Builder.hpp"

using namespace SF2;
using Index = SF2::Entity::Generator::Index;

// The per-slice initialAttenuation gain used to round to whole centibels. Modulators make the value fractional (the
// default CC 7 and velocity modulators use a concave curve), so a volume change could be off by up to 0.58%.

static constexpr AUAudioFrameCount renderFrames = 2'400;

/// One render: the left channel and the initialAttenuation (in cB) of the voice that played it.
struct Rendered {
  std::vector<AUValue> left;
  Float attenuation;
};

/**
 Play one note with no delay, an instant attack and the filter bypassed, after setting CC 7 (volume) to `volume`.
 */
static Rendered render(uint8_t volume)
{
  constexpr uint16_t genInitialFilterCutoff = 8;
  constexpr uint16_t genDelayVolEnv = 33;
  constexpr uint16_t genAttackVolEnv = 34;
  auto builder = SF2Builder::minimal();
  auto none = uint16_t(int16_t(-32'768));
  builder.igen = {{genInitialFilterCutoff, 13'600}, {genDelayVolEnv, none}, {genAttackVolEnv, none},
    {SF2Builder::genSampleModes, 1}, {SF2Builder::genSampleID, 0}, {0, 0}};
  builder.ibag = {{0, 0}, {5, 0}};
  auto path = std::string(NSTemporaryDirectory().UTF8String) + "SF2LibInitialAttenuation.sf2";
  builder.writeTo(path);

  auto harness{TestEngineHarness{48000.0}};
  harness.load(path, 0);
  auto mixer{harness.createMixer(double(renderFrames) / 48000.0)};
  harness.sendRaw(std::array<uint8_t, 3>{0xB0, 7, volume});
  harness.sendNoteOn(69, 127);
  harness.renderToEnd(mixer);

  Float attenuation = -1_F;
  for (size_t index = 0; index < Render::Engine::traits::maxVoiceCount; ++index) {
    auto& voice = harness.voice(index);
    if (voice.isActive()) attenuation = voice.state().modulated(Index::initialAttenuation);
  }
  const AUValue* data = harness.dryBuffer().floatChannelData[0];
  return {std::vector<AUValue>(data, data + renderFrames), attenuation};
}

@interface InitialAttenuationTests : XCTestCase
@end

@implementation InitialAttenuationTests

- (void)testFractionalAttenuationIsNotRounded {
  // The output at CC 7 = 100 against CC 7 = 127 must be scaled by exactly 10^(-difference / 200), where the difference
  // is the (fractional) change in initialAttenuation. Rounding each to whole centibels was off by up to 0.58%.
  auto full = render(127);
  auto lower = render(100);
  XCTAssertGreaterThanOrEqual(full.attenuation, 0_F);
  auto difference = double(lower.attenuation) - double(full.attenuation);
  // Guard against a vacuous test: the change is fractional, so rounding would show.
  XCTAssertGreaterThan(std::abs(difference - std::round(difference)), 0.1, @"difference %f", difference);
  auto expected = std::pow(10.0, -difference / 200.0);
  size_t checked = 0;
  for (size_t index = 0; index < renderFrames; ++index) {
    if (std::abs(full.left[index]) < 0.05) continue;
    XCTAssertEqualWithAccuracy(double(lower.left[index]) / double(full.left[index]), expected, 4.0e-5 * expected,
                               @"frame %zu", index);
    ++checked;
  }
  XCTAssertGreaterThan(checked, size_t(1'000));
}

@end
