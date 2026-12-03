// Copyright © 2020, 2025 Brad Howes. All rights reserved.

#include <AVFoundation/AVFoundation.h>

#include <iomanip>
#include <iostream>

#include "SampleBasedContexts.hpp"

#include "SF2Util/Types.hpp"
#include "SF2Lib/Configuration.hpp"
#include "SF2Lib/Render/Preset.hpp"
#include "SF2Lib/Render/Voice/Sample/Generator.hpp"
#include "SF2Lib/Render/Voice/State/State.hpp"
#include "SF2Lib/Render/Voice/Voice.hpp"

using namespace SF2;
using namespace SF2::Render;
using namespace SF2::Render::Voice::State;

@interface VoiceTests : SamplePlayingTestCase
@end

@implementation VoiceTests

- (void)setUp {
  [super setUp];
}

- (void)testVoiceRepeatedRenderGeneratesSameOutputRolandPiano {
  auto harness{TestEngineHarness{48000.0}};
  harness.load(self.contexts->context2.path(), 0);

  double seconds = 4.0;
  int repetitions = 14;
  auto mixer{harness.createMixer(seconds)};

  auto playing = seconds / 2;
  auto noteDuration = playing / repetitions;

  std::vector<AUValue> samples;
  uint8_t note = 64;
  for (auto iteration = 1; iteration <= repetitions; ++iteration) {
    harness.sendNoteOn(note);
    harness.renderForDuration(mixer, noteDuration);
    samples.push_back(harness.lastDrySample());
    harness.sendNoteOff(note);
    note = note == 64 ? 65 : 64;
  }

  harness.renderToEnd(mixer);
  samples.push_back(harness.lastDrySample());

  [self dumpSamples: samples];

  std::cout << std::setprecision(12);

  XCTAssertEqualWithAccuracy(0.0412077158689, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00816250219941, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0109026562423, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0207519177347, samples[3], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00488018617034, samples[4], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0225872602314, samples[5], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00458248332143, samples[6], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0228808987886, samples[7], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00417254446074, samples[8], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0231730397791, samples[9], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00404740171507, samples[10], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0232111308724, samples[11], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00404841126874, samples[12], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0231988821179, samples[13], self.epsilon);
  XCTAssertEqualWithAccuracy(5.66141170566e-06, samples[14], self.epsilon);

  [self playSamples: harness.dryBuffer() count: harness.duration()];
}

- (void)testVoiceRepeatedRenderGeneratesSameOutputChimes {
  TestVoiceCollection voices{self.contexts->context0.makeVoiceCollection(163, 69)};

  int seconds = 5;
  AVAudioFrameCount repetitions = 5;
  auto sampleCount = AVAudioFrameCount(voices.sampleRate() * seconds);

  AVAudioPCMBuffer* buffer = [self allocateBufferFor:voices capacity:sampleCount];
  auto voiceSampleCount{AVAudioFrameCount(sampleCount / repetitions)};
  auto keyReleaseCount{AVAudioFrameCount(voiceSampleCount * 0.95)};

  std::vector<AUValue> samples;

  for (AVAudioFrameCount iteration = 0; iteration < repetitions; ++iteration) {
    voices.start();
    auto start = iteration * voiceSampleCount;
    auto keyReleased = [self renderInto:buffer voices:voices forCount: keyReleaseCount startingAt: start];
    samples.push_back([buffer left][start]);
    voices.releaseKey();
    auto end = [self renderInto:buffer voices:voices forCount: voiceSampleCount - keyReleaseCount startingAt: keyReleased];
    samples.push_back([buffer left][keyReleased]);
    samples.push_back([buffer left][end - 1]);
    voices.stop();
  }

  [self dumpSamples: samples];

  XCTAssertEqual(repetitions * 3, samples.size());

  for (size_t index = 0; index < samples.size(); ++index) {
    switch (index % 3) {
      case 0: XCTAssertEqualWithAccuracy(0.0000000000, samples[index], self.epsilon); break;
      case 1: XCTAssertEqualWithAccuracy(-0.0104686310515, samples[index], self.epsilon); break;
      case 2: XCTAssertEqualWithAccuracy(-0.00128030823544, samples[index], self.epsilon); break;
    }
  }

  [self playSamples: buffer count: sampleCount];
}

- (void)testRolandPianoRender {
  auto notes = self.contexts->context2.makeVoicesCollection(0, {69, 73, 76});
  int seconds = 1;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  AVAudioFrameCount voiceSampleCount{AVAudioFrameCount(sampleCount / 3)};
  AVAudioFrameCount keyReleaseCount{AVAudioFrameCount(voiceSampleCount * 0.95)};

  std::vector<AUValue> samples;
  size_t start = 0;

  for (auto& note : notes) {
    note.start();
    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: start];
    note.releaseKey();
    [self renderInto:buffer voices:note forCount: voiceSampleCount - keyReleaseCount
          startingAt: start + keyReleaseCount];

    samples.push_back([buffer left][start]);
    samples.push_back([buffer left][start + keyReleaseCount - 1]);
    samples.push_back([buffer left][start + keyReleaseCount]);
    samples.push_back([buffer left][start + voiceSampleCount - 1]);

    start += voiceSampleCount;
  }

  [self dumpSamples:samples];

  XCTAssertEqual(4 * notes.size(), samples.size());

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0239214394242, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0216789841652, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0200794618577, samples[3], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[4], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0231955386698, samples[5], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0218007769436, samples[6], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00369929359294, samples[7], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[8], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00159661495127, samples[9], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00103596458212, samples[10], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0031135242898, samples[11], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testRolandReleaseDuration {
  auto notes = self.contexts->context0.makeVoicesCollection(0, {69});
  int seconds = 10;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  AVAudioFrameCount voiceSampleCount = sampleCount;
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(voiceSampleCount * 0.05);

  std::vector<AUValue> samples;
  size_t start = 0;

  for (auto& note : notes) {
    note.start();
    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: start];
    note.releaseKey();
    [self renderInto:buffer voices:note forCount: voiceSampleCount - keyReleaseCount
          startingAt: start + keyReleaseCount];

    samples.push_back([buffer left][start]);
    samples.push_back([buffer left][start + keyReleaseCount - 1]);
    samples.push_back([buffer left][start + keyReleaseCount]);
    samples.push_back([buffer left][start + voiceSampleCount - 1]);

    start += voiceSampleCount;
  }

  [self dumpSamples:samples];

  XCTAssertEqual(4 * notes.size(), samples.size());

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00103237584699, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00101689063013, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[3], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testYamahaRender {
  auto notes = self.contexts->context0.makeVoicesCollection(0, {69, 73, 76});
  int seconds = 3;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.3);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  std::vector<AUValue> samples;
  for (auto& note : notes) {
    note.start();

    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: 0];

    note.releaseKey();

    [self renderInto:buffer voices:note forCount:sampleCount - keyReleaseCount startingAt:keyReleaseCount];

    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount - 1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][sampleCount - 1]);
  }

  // [buffer normalize:notes.size()];
  XCTAssertEqual(4 * notes.size(), samples.size());

  [self dumpSamples: samples];

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00103454000782, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00102019624319, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[3], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[4], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00433401949704, samples[5], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00436109025031, samples[6], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[7], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[8], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00858376827091, samples[9], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00854424200952, samples[10], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[11], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testOrganRender {
  auto notes = self.contexts->context0.makeVoicesCollection(18, {69, 73, 76});
  int seconds = 2;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.95);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  std::vector<AUValue> samples;
  for (auto& note : notes) {
    note.start();

    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: 0];

    note.releaseKey();

    [self renderInto:buffer voices:note forCount:sampleCount - keyReleaseCount startingAt:keyReleaseCount];

    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount - 1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][sampleCount - 1]);
  }

  // [buffer normalize:notes.size()];
  XCTAssertEqual(4 * notes.size(), samples.size());

  [self dumpSamples: samples];

  auto epsilon = self.epsilon;

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0119175994769, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(0.00995138846338, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[3], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[4], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0365896262228, samples[5], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0334408804774, samples[6], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[7], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[8], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0335229597986, samples[9], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0294022746384, samples[10], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[11], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testCelloRenderOneNote {
  auto notes = self.contexts->context0.makeVoicesCollection(42, {48, 55});
  auto seconds = 1.5;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.95);
  AVAudioPCMBuffer* buffer = [self allocateBuffer:notes.front().sampleRate() numberOfChannels:1 capacity:sampleCount];

  std::vector<AUValue> samples;
  for (auto& note : notes) {
    note.start();
    [self renderInto:buffer mono:note[0] forCount:keyReleaseCount startingAt:0];

    note.releaseKey();

    [self renderInto:buffer mono:note[0] forCount: sampleCount - keyReleaseCount startingAt: keyReleaseCount];

    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount - 1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][keyReleaseCount + 1]);
    samples.push_back([buffer left][sampleCount - 1]);
  }

  [self dumpSamples: samples];

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0101604787633, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00933800172061, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00845691561699, samples[3], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00221575144678, samples[4], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[5], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0194043908268, samples[6], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0195864904672, samples[7], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0198498405516, samples[8], self.epsilon);
  XCTAssertEqualWithAccuracy(0.000492343911901, samples[9], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testViolinRenderChord {
  auto notes = self.contexts->context0.makeVoicesCollection(49, {76, 79, 83});
  auto seconds = 2.0;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.5);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  std::vector<AUValue> samples;
  for (auto& note : notes) {
    note.start();
    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: 0];

    note.releaseKey();

    [self renderInto:buffer voices:note forCount: sampleCount - keyReleaseCount startingAt: keyReleaseCount];

    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount - 1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][sampleCount - 1]);
  }

  XCTAssertEqual(4 * notes.size(), samples.size());

  [self dumpSamples: samples];

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0193674303591, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0205088723451, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(1.98221478058e-05, samples[3], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[4], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0277536213398, samples[5], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0290929190814, samples[6], self.epsilon);
  XCTAssertEqualWithAccuracy(4.73874970339e-05, samples[7], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[8], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0345921739936, samples[9], self.epsilon);
  XCTAssertEqualWithAccuracy(0.034634269774, samples[10], self.epsilon);
  XCTAssertEqualWithAccuracy(1.3055967429e-05, samples[11], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testViolinRenderWithVibrato {
  auto notes = self.contexts->context0.makeVoicesCollection(49, {76, 79, 83});
  int seconds = 3;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.95);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  std::vector<AUValue> samples;
  for (auto& note : notes) {
    note.start();
    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: 0 afterRenderSample:^(size_t index) {
      int vibrato = int(100.0 * Float(index) / sampleCount);
      self.sst.setValue(note[0].state(), Voice::State::State::Index::vibratoLFOToPitch, vibrato);
    }];

    note.releaseKey();

    [self renderInto:buffer voices:note forCount: sampleCount - keyReleaseCount startingAt: keyReleaseCount afterRenderSample:^(size_t index) {
      int vibrato = int(100.0 * Float(index) / sampleCount);
      self.sst.setValue(note[0].state(), Voice::State::State::Index::vibratoLFOToPitch, vibrato);
    }];

    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount - 1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][sampleCount - 1]);
  }

  XCTAssertEqual(4 * notes.size(), samples.size());

  [self dumpSamples: samples];

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00696591567248, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00833469443023, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.000841104309075, samples[3], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[4], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00270814681426, samples[5], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00565548473969, samples[6], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00645599002019, samples[7], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[8], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0126605220139, samples[9], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.013272180222, samples[10], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0128267984837, samples[11], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testViolinRenderWithSlowAttackRelease {
  auto notes = self.contexts->context0.makeVoicesCollection(40, {64, 68, 71});
  int seconds = 3;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.5);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  // Configure note to take 1.5s to attack and release
  for (auto& note : notes) {
    for (size_t voiceIndex = 0; voiceIndex < note.count(); ++voiceIndex) {
      self.sst.setValue(note[voiceIndex].state(), Voice::State::State::Index::attackVolumeEnvelope, int(::DSP::secondsToCents(1.5)));
      self.sst.setValue(note[voiceIndex].state(), Voice::State::State::Index::releaseVolumeEnvelope, int(::DSP::secondsToCents(1.5)));
      self.sst.setValue(note[voiceIndex].state(), Voice::State::State::Index::sampleModes, 1);
    }
    note.start();
  }

  std::vector<AUValue> samples;

  for (auto& note : notes) {
    note.start();

    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: 0];

    note.releaseKey();

    [self renderInto:buffer voices:note forCount: sampleCount - keyReleaseCount startingAt: keyReleaseCount];

    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount-1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][sampleCount - 1]);
  }

  XCTAssertEqual(4 * notes.size(), samples.size());

  [self dumpSamples: samples];
  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00599074969068, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00641427468508, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[3], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[4], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0103777376935, samples[5], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00836076121777, samples[6], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[7], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[8], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00819536671042, samples[9], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.00305257411674, samples[10], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[11], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testSlowAttackRelease {
  auto notes = self.contexts->context0.makeVoicesCollection(197, {64});
  int seconds = 4;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(notes.front().sampleRate() * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.5);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  std::vector<AUValue> samples;

  for (auto& note : notes) {

    for (size_t voiceIndex = 0; voiceIndex < note.count(); ++voiceIndex) {
      // Configure volume envelope for 2s attack.
      self.sst.setValue(note[voiceIndex].state(), Voice::State::State::Index::attackVolumeEnvelope, 1200);
      self.sst.setAdjustment(note[voiceIndex].state(), Voice::State::State::Index::attackVolumeEnvelope, 0);
      // Configure volume envelope for 2s release.
      self.sst.setValue(note[voiceIndex].state(), Voice::State::State::Index::releaseVolumeEnvelope, 1200);
      self.sst.setAdjustment(note[voiceIndex].state(), Voice::State::State::Index::releaseVolumeEnvelope, 0);
      // Configure sample generator to loop until volume envelope is done.
      self.sst.setValue(note[voiceIndex].state(), Voice::State::State::Index::sampleModes, 1);
      note[voiceIndex].start();
    }
    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: 0];
    note.releaseKey();

    [self renderInto:buffer voices:note forCount: sampleCount - keyReleaseCount startingAt: keyReleaseCount];

    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount-1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][sampleCount - 1]);
  }

  XCTAssertEqual(4 * notes.size(), samples.size());

  [self dumpSamples: samples];

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0486569851637, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(-0.0484636239707, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[3], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testCelesta {
  auto notes = self.contexts->context0.makeVoicesCollection(11, {64}, 127);
  auto sampleRate = notes.front().sampleRate();
  int seconds = 2;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(sampleRate * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.25);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  std::vector<AUValue> samples;
  for (auto& note : notes) {
    note.start();
    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: 0];
    note.releaseKey();
    [self renderInto:buffer voices:note forCount: sampleCount - keyReleaseCount startingAt: keyReleaseCount];
    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount-1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][sampleCount - 1]);
    note.stop();
  }

  XCTAssertEqual(4 * notes.size(), samples.size());

  [self dumpSamples: samples];

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0222382768989, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0185310393572, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(0, samples[3], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testHarp {
  auto notes = self.contexts->context0.makeVoicesCollection(46, {76});
  auto sampleRate = notes.front().sampleRate();
  int seconds = 3;
  AVAudioFrameCount sampleCount = AVAudioFrameCount(sampleRate * seconds);
  AVAudioFrameCount keyReleaseCount = AVAudioFrameCount(sampleCount * 0.5);
  AVAudioPCMBuffer* buffer = [self allocateBufferFor:notes.front() capacity:sampleCount];

  std::vector<AUValue> samples;
  for (auto& note : notes) {
    note.start();
    [self renderInto:buffer voices:note forCount: keyReleaseCount startingAt: 0];
    note.releaseKey();
    [self renderInto:buffer voices:note forCount: sampleCount - keyReleaseCount startingAt: keyReleaseCount];
    samples.push_back([buffer left][0]);
    samples.push_back([buffer left][keyReleaseCount-1]);
    samples.push_back([buffer left][keyReleaseCount]);
    samples.push_back([buffer left][sampleCount - 1]);
    note.stop();
  }

  XCTAssertEqual(4 * notes.size(), samples.size());

  [self dumpSamples: samples];

  XCTAssertEqualWithAccuracy(0, samples[0], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0143447853625, samples[1], self.epsilon);
  XCTAssertEqualWithAccuracy(0.0152121530846, samples[2], self.epsilon);
  XCTAssertEqualWithAccuracy(1.51938675117e-05, samples[3], self.epsilon);

  [self playSamples: buffer count: sampleCount];
}

- (void)testLoopingModes {
  auto state = self.contexts->context2.makeVoiceCollection(0, 60);
  auto& voice = state[0];

  XCTAssertEqual(Voice::Voice::LoopingMode::none, voice.loopingMode());
  self.sst.setValue(voice.state(), Voice::State::State::Index::sampleModes, -1);
  XCTAssertEqual(Voice::Voice::LoopingMode::none, voice.loopingMode());
  self.sst.setValue(voice.state(), Voice::State::State::Index::sampleModes, 1);
  XCTAssertEqual(Voice::Voice::LoopingMode::activeEnvelope, voice.loopingMode());
  self.sst.setValue(voice.state(), Voice::State::State::Index::sampleModes, 2);
  XCTAssertEqual(Voice::Voice::LoopingMode::none, voice.loopingMode());
  self.sst.setValue(voice.state(), Voice::State::State::Index::sampleModes, 3);
  XCTAssertEqual(Voice::Voice::LoopingMode::duringKeyPress, voice.loopingMode());
  self.sst.setValue(voice.state(), Voice::State::State::Index::sampleModes, 4);
  XCTAssertEqual(Voice::Voice::LoopingMode::none, voice.loopingMode());
}

- (void)testSostenuto {
  auto state = self.contexts->context0.makeVoiceCollection(0, 60);
  auto& voice = state[0];
  voice.start();
  while (voice.renderSample() == 0.0) ;
  XCTAssertTrue(voice.isKeyDown());
  voice.useSostenuto();
  XCTAssertTrue(voice.isKeyDown());
  voice.renderSample();

  // Key up while sostenuto holds the voice: release is postponed.
  voice.releaseKey({1, {false, true, false}});
  voice.renderSample();
  XCTAssertFalse(voice.isKeyDown());
  XCTAssertTrue(voice.isReleasePostponed());
  XCTAssertFalse(voice.isReleased());

  // Sustain going up while sostenuto is still down does not release the voice.
  voice.pedalReleased({false, true, false});
  voice.renderSample();
  XCTAssertTrue(voice.isReleasePostponed());
  XCTAssertFalse(voice.isReleased());

  // Sostenuto going up releases it.
  voice.pedalReleased({false, false, false});
  voice.renderSample();
  XCTAssertFalse(voice.isReleasePostponed());
  XCTAssertTrue(voice.isReleased());
}

- (void)testSostenutoDoesNotHoldVoiceThatWasNotCaptured {
  auto state = self.contexts->context0.makeVoiceCollection(0, 60);
  auto& voice = state[0];
  voice.start();
  while (voice.renderSample() == 0.0) ;

  // Sostenuto is down but this voice was not held when it went down, so key up releases it straight away.
  voice.releaseKey({1, {false, true, false}});
  XCTAssertFalse(voice.isReleasePostponed());
  XCTAssertTrue(voice.isReleased());
}

- (void)testSustain {
  auto state = self.contexts->context0.makeVoiceCollection(0, 60);
  auto& voice = state[0];
  voice.start();
  XCTAssertTrue(voice.isKeyDown());
  while (voice.renderSample() == 0.0) ;

  voice.releaseKey({1, {true, false, false}});
  voice.renderSample();
  XCTAssertFalse(voice.isKeyDown());
  XCTAssertTrue(voice.isReleasePostponed());
  XCTAssertFalse(voice.isReleased());

  // Sostenuto going up while sustain is still down does not release the voice.
  voice.pedalReleased({true, false, false});
  voice.renderSample();
  XCTAssertTrue(voice.isReleasePostponed());
  XCTAssertFalse(voice.isReleased());

  voice.pedalReleased({false, false, false});
  voice.renderSample();
  XCTAssertFalse(voice.isReleasePostponed());
  XCTAssertTrue(voice.isReleased());
}

- (void)testPedalReleaseDoesNotReleaseHeldKey {
  auto state = self.contexts->context0.makeVoiceCollection(0, 60);
  auto& voice = state[0];
  voice.start();
  while (voice.renderSample() == 0.0) ;

  // Sustain (and sostenuto) went down and came back up while the key stayed down.
  voice.useSostenuto();
  voice.pedalReleased({false, false, false});
  voice.renderSample();
  XCTAssertTrue(voice.isKeyDown());
  XCTAssertFalse(voice.isReleasePostponed());
  XCTAssertFalse(voice.isReleased());

  // The real note-off still releases it.
  voice.releaseKey({1, {false, false, false}});
  XCTAssertFalse(voice.isKeyDown());
  XCTAssertTrue(voice.isReleased());
}

- (void)testSostenutoIsForgottenWhenPedalLifts {
  auto state = self.contexts->context0.makeVoiceCollection(0, 60);
  auto& voice = state[0];
  voice.start();
  while (voice.renderSample() == 0.0) ;

  // Captured by sostenuto, which then lifts while the key is still down.
  voice.useSostenuto();
  voice.pedalReleased({false, false, false});

  // A later sostenuto press that did not capture this voice must not hold it.
  voice.releaseKey({1, {false, true, false}});
  XCTAssertFalse(voice.isReleasePostponed());
  XCTAssertTrue(voice.isReleased());
}

- (void)testStartClearsPedalState {
  auto state = self.contexts->context0.makeVoiceCollection(0, 60);
  auto& voice = state[0];
  voice.start();
  while (voice.renderSample() == 0.0) ;
  voice.useSostenuto();
  voice.releaseKey({1, {true, true, false}});
  XCTAssertTrue(voice.isReleasePostponed());

  // Recycle the voice for a new note. It must not inherit sostenuto or the postponed release from the last one.
  voice.start();
  XCTAssertTrue(voice.isKeyDown());
  XCTAssertFalse(voice.isReleasePostponed());
  XCTAssertFalse(voice.isReleased());
  while (voice.renderSample() == 0.0) ;

  voice.releaseKey({1, {false, true, false}});
  XCTAssertFalse(voice.isReleasePostponed());
  XCTAssertTrue(voice.isReleased());
}

@end
