#include <iostream>

#import <Foundation/Foundation.h>
#import <XCTest/XCTest.h>
#import "TestResources.hpp"
#import "SF2Engine.hpp"
#import "SF2Lib/MIDI/GeneratorOverride.hpp"

/// Test-only access to the engine's shared pointer (declared a friend of SF2Engine).
struct SF2EngineTestAccess {
  static long useCount(const SF2Engine& engine) { return engine.impl_.use_count(); }
};

@interface EngineTests : XCTestCase
@property (nonatomic) SF2Engine* engine;
@end

@implementation EngineTests

@synthesize engine;

- (void)setUp {
  self.engine = new SF2Engine();
}

- (void)tearDown {
}

- (void)testDestruction {
  delete self.engine;
  self.engine = nullptr;
}

- (void)testRenderBlockKeepsEngineAlive {
  // The render block used to capture the raw engine pointer, which dangled once the SF2Engine was destroyed while
  // CoreAudio still held the block. It now holds its own reference.
  auto audioFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000.0 channels:2];
  XCTAssertTrue(self.engine->setRenderingFormat(3, audioFormat, 512));
  XCTAssertEqual(SF2EngineTestAccess::useCount(*self.engine), 1);

  AUInternalRenderBlock block = self.engine->getRenderBlock();
  XCTAssertEqual(SF2EngineTestAccess::useCount(*self.engine), 2);

  delete self.engine;
  self.engine = nullptr;

  // The engine is still alive and still knows its format: more frames than the 512 it was set up for are refused.
  auto timestamp = AudioTimeStamp();
  AudioUnitRenderActionFlags actionFlags = kAudioUnitRenderAction_PreRender;
  auto audioBufferList = AudioBufferList();
  XCTAssertEqual(block(&actionFlags, &timestamp, 4096, 0, &audioBufferList, nullptr, nullptr),
                 kAudioUnitErr_TooManyFramesToProcess);
  block = nil;
}

- (void)testAuxiliaryOutputUsesOwnedStorage {
  auto format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000.0 channels:2];
  const AUAudioFrameCount frames = 512;
  XCTAssertTrue(self.engine->setRenderingFormat(3, format, frames));
  auto timestamp = AudioTimeStamp();

  AVAudioPCMBuffer* previousOutput = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:frames];
  auto previousList = previousOutput.mutableAudioBufferList;
  for (UInt32 channel = 0; channel < previousList->mNumberBuffers; ++channel) {
    std::fill_n(static_cast<AUValue*>(previousList->mBuffers[channel].mData), frames, 7.0f);
  }
  XCTAssertEqual(self.engine->processAndRender(&timestamp, frames, 2, previousList, nullptr, nullptr), noErr);

  // The host may reuse or release the previous output as soon as its render call returns.
  for (UInt32 channel = 0; channel < previousList->mNumberBuffers; ++channel) {
    std::fill_n(static_cast<AUValue*>(previousList->mBuffers[channel].mData), frames, 7.0f);
  }
  AVAudioPCMBuffer* mainOutput = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:frames];
  XCTAssertEqual(self.engine->processAndRender(&timestamp, frames, 0, mainOutput.mutableAudioBufferList, nullptr, nullptr), noErr);
  for (UInt32 channel = 0; channel < previousList->mNumberBuffers; ++channel) {
    auto samples = static_cast<AUValue*>(previousList->mBuffers[channel].mData);
    XCTAssertEqual(std::count(samples, samples + frames, 7.0f), frames);
  }

  AVAudioPCMBuffer* sendOutput = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:frames];
  auto sendList = sendOutput.mutableAudioBufferList;
  for (UInt32 channel = 0; channel < sendList->mNumberBuffers; ++channel) {
    std::fill_n(static_cast<AUValue*>(sendList->mBuffers[channel].mData), frames, 9.0f);
  }
  XCTAssertEqual(self.engine->processAndRender(&timestamp, frames, 2, sendList, nullptr, nullptr), noErr);
  for (UInt32 channel = 0; channel < sendList->mNumberBuffers; ++channel) {
    auto samples = static_cast<AUValue*>(sendList->mBuffers[channel].mData);
    XCTAssertEqual(std::count(samples, samples + frames, 0.0f), frames);
  }
}

- (void)testSetRenderingFormat {
  auto audioFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000.0 channels:2];
  XCTAssertTrue(self.engine->setRenderingFormat(3, audioFormat, 512));
}

- (void)testActivePresetName {
  auto value = self.engine->activePresetName();
  XCTAssertEqual("", value);
}

- (void)testCreateLoadFileUseIndexNoOverrides {
  auto path = [TestResources getResourcePath:0];
  // auto overrides = std::vector<SF2::MIDI::GeneratorOverride>();
  auto data = self.engine->createLoadFileUsePresetPayload(path, 123, {});
  XCTAssertTrue(data.size() > path.size());
}

- (void)testCreateLoadBookmarkPresetPayload {
  uint8_t bytes[] = {1, 2, 3, 4, 5, 6};
  auto data = [NSData dataWithBytes: bytes length: 6];
  auto payload = self.engine->createLoadBookmarkUsePresetPayload(data, 123, {});
  XCTAssertEqual(payload[0], 240);
  XCTAssertEqual(payload[1], 124);
  XCTAssertEqual(payload[2], 1);
  XCTAssertEqual(payload[3], 101);
  XCTAssertEqual(payload[4], 119);
  XCTAssertEqual(payload[5], 65);
  XCTAssertEqual(payload[6], 65);
  XCTAssertEqual(payload[7], 65);
  XCTAssertEqual(payload[8], 65);
  XCTAssertEqual(payload[9], 65);
  XCTAssertEqual(payload[10], 65);
  XCTAssertEqual(payload[11], 65);
  XCTAssertEqual(payload[12], 65);
  XCTAssertEqual(payload[13], 65);
  XCTAssertEqual(payload[14], 65);
  XCTAssertEqual(payload[15], 65);
  XCTAssertEqual(payload[16], 65);
  XCTAssertEqual(payload[17], 65);
  XCTAssertEqual(payload[18], 65);
  XCTAssertEqual(payload[19], 65);
  XCTAssertEqual(payload[20], 65);
  XCTAssertEqual(payload[21], 65);
  XCTAssertEqual(payload[22], 65);
  XCTAssertEqual(payload[23], 65);
  XCTAssertEqual(payload[24], 65);
  XCTAssertEqual(payload[25], 69);
  XCTAssertEqual(payload[26], 67);
  XCTAssertEqual(payload[27], 65);
  XCTAssertEqual(payload[28], 119);
  XCTAssertEqual(payload[29], 81);
  XCTAssertEqual(payload[30], 70);
  XCTAssertEqual(payload[31], 66);
  XCTAssertEqual(payload[32], 103);
}

- (void)testLoadFileNameAndPreset {
  auto path = [TestResources getResourcePath:0];
  auto result = self.engine->loadFileAndPreset(path, 0);
  XCTAssertEqual(result, SF2::IO::LoadResponse::ok);
  XCTAssertTrue("Piano 1" == self.engine->activePresetName());
  result = self.engine->loadFileAndPreset("", 1);
  XCTAssertEqual(result, SF2::IO::LoadResponse::ok);
  XCTAssertTrue("Piano 2" == self.engine->activePresetName());
}

- (void)testLoadFileDescriptorAndPreset {
  auto path = [TestResources getResourcePath:0];
  auto fd = ::open(path.c_str(), O_RDONLY);
  auto result = self.engine->loadFileAndPreset(fd, 0);
  XCTAssertEqual(result, SF2::IO::LoadResponse::ok);
  XCTAssertTrue("Piano 1" == self.engine->activePresetName());
}

- (void)testLoadFileAndPresetNotFound {
  auto result = self.engine->loadFileAndPreset(std::string("this does not exist"), 0);
  XCTAssertEqual(result, SF2::IO::File::LoadResponse::notFound);
}

- (void)testLoadBookmarkUsePresetNotFound {
  uint8_t bytes[] = {1, 2, 3, 4, 5, 6};
  auto data = [NSData dataWithBytes: bytes length: 6];
  auto result = self.engine->loadBookmarkAndPreset(data, 123);
  XCTAssertEqual(result, SF2::IO::File::LoadResponse::notFound);
}

- (void)testCreateLoadFileUseIndexWithOverrides {
  auto url = [TestResources getResourceUrl:0];
  auto overrides = std::vector<SF2::MIDI::GeneratorOverride>();
  overrides.emplace_back(123, 456);
  overrides.emplace_back(124, -23);
  auto data = engine->createLoadFileUsePresetPayload(url.path.UTF8String, 123, overrides);
  XCTAssertTrue(data.size() > url.path.length);
}

- (void)testCreateResetCommand {
  auto data = self.engine->createResetCommandPayload();
  XCTAssertEqual(size_t(1), data.size());
}

- (void)testCreateUseBankProgram {
  auto data = self.engine->createUseBankProgramPayload(1, 43);
  XCTAssertEqual(size_t(9), data.size());
}

- (void)testCreateChannelMessage {
  auto data = self.engine->createChannelMessagePayload(0xFE, 0x01);
  XCTAssertEqual(size_t(3), data.size());
}

- (void)testActiveVoiceCount {
  XCTAssertEqual(size_t(0), self.engine->activeVoiceCount());
}

- (void)testMonophonicModeEnabled {
  XCTAssertEqual(false, self.engine->monophonicModeEnabled());
}

- (void)testPolyphonicModeEnabled {
  XCTAssertEqual(true, self.engine->polyphonicModeEnabled());
}

- (void)testPortamentoModeEnabled {
  XCTAssertEqual(false, self.engine->portamentoModeEnabled());
}

- (void)testkOneVoicePerKeyModeEnabled {
  XCTAssertEqual(false, self.engine->oneVoicePerKeyModeEnabled());
}

- (void)testRetriggerModeEnabled {
  XCTAssertEqual(true, self.engine->retriggerModeEnabled());
}

- (void)testGetRenderBlock {
  auto audioFormat = [[AVAudioFormat alloc]
                      initStandardFormatWithSampleRate:48000.0
                      channelLayout:[[AVAudioChannelLayout alloc] initWithLayoutTag:kAudioChannelLayoutTag_Mono]];
  self.engine->setRenderingFormat(3, audioFormat, 512);

  auto block = self.engine->getRenderBlock();
  XCTAssertTrue(block != nullptr);
  auto timestamp = AudioTimeStamp();
  AudioUnitRenderActionFlags actionFlags = kAudioUnitRenderAction_PreRender;
  auto audioBufferList = AudioBufferList();
  auto result = block(&actionFlags, &timestamp, 4096, 0, &audioBufferList, nullptr, nullptr);
  XCTAssertEqual(result, kAudioUnitErr_TooManyFramesToProcess);
}

- (void)testProcessAndRender {
  auto audioFormat = [[AVAudioFormat alloc]
                      initStandardFormatWithSampleRate:48000.0
                      channelLayout:[[AVAudioChannelLayout alloc] initWithLayoutTag:kAudioChannelLayoutTag_Mono]];
  self.engine->setRenderingFormat(3, audioFormat, 512);

  auto timestamp = AudioTimeStamp();
  auto audioBufferList = AudioBufferList();
  auto result = self.engine->processAndRender(&timestamp, 4096, 0, &audioBufferList, nullptr, nullptr);
  XCTAssertEqual(result, kAudioUnitErr_TooManyFramesToProcess);
}

- (void)testGetParameterTree {
  XCTAssertNotNil(self.engine->getParameterTree());
}

- (void)testCreateAllNotesOffPayload {
  auto payload = engine->createAllNotesOffPayload();
  auto expected = std::array<uint8_t, 3>{0xB0, 0x7B, 0};
  XCTAssertTrue(payload == expected);
}

- (void)testCreateAllSoundOffPayload {
  auto payload = engine->createAllSoundOffPayload();
  auto expected = std::array<uint8_t, 3>{0xB0, 0x78, 0};
  XCTAssertTrue(payload == expected);
}

- (void)testMinimumNoteDuration {
  // Default is 10 ms; the setter must be seen by the getter, including before and after a rendering format is set.
  XCTAssertEqual(self.engine->minimumNoteDuration(), size_t(10));
  self.engine->setMinimumNoteDuration(25);
  XCTAssertEqual(self.engine->minimumNoteDuration(), size_t(25));
  auto audioFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100.0 channels:2];
  XCTAssertTrue(self.engine->setRenderingFormat(3, audioFormat, 512));
  XCTAssertEqual(self.engine->minimumNoteDuration(), size_t(25));
  self.engine->setMinimumNoteDuration(0);
  XCTAssertEqual(self.engine->minimumNoteDuration(), size_t(0));
}

- (void)testRenderingTimeBudgetScaling {
  // Default is 1.0 (budgeting on); a negative value disables budgeting and must read back unchanged.
  XCTAssertEqual(self.engine->renderingTimeBudgetScaling(), 1.0);
  self.engine->setRenderingTimeBudgetScaling(0.85);
  XCTAssertEqual(self.engine->renderingTimeBudgetScaling(), 0.85);
  self.engine->setRenderingTimeBudgetScaling(-1.0);
  XCTAssertEqual(self.engine->renderingTimeBudgetScaling(), -1.0);

  // Setting the rendering format must not reset the scaling.
  auto audioFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000.0 channels:2];
  XCTAssertTrue(self.engine->setRenderingFormat(3, audioFormat, 512));
  XCTAssertEqual(self.engine->renderingTimeBudgetScaling(), -1.0);
}

@end
