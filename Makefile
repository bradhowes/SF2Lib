PLATFORM_IOS = iOS Simulator,name=iPad mini (A20 Pro)
IOS_SIM = 4DF1AA75-A2F8-4E1A-AF15-154F8671CBBC
PLATFORM_MACOS = macOS
SCHEME = 'SF2Lib-Package (Release)'
XCCOV = xcrun xccov view --report --only-targets
WORKSPACE = $(PWD)/.workspace
BUILD_FLAGS = -skipMacroValidation \
	      -skipPackagePluginValidation \
	      -enableCodeCoverage YES \
	      -collect-test-diagnostics never \
	      -scheme $(SCHEME) \
	      -clonedSourcePackagesDirPath "$(WORKSPACE)"

ifeq ($(GITHUB_ENV),)
XCB = | xcbeautify --renderer github-actions
endif

default: report

report: percentage-iOS percentage-macOS
	@if [[ -n "$$GITHUB_ENV" ]]; then \
          echo "PERCENTAGE=$$(< coverage/percentage_macOS.txt)" >> $$GITHUB_ENV; \
	fi

percentage-iOS: coverage-iOS
	awk '/ SF2Lib / { print $$4 }' coverage/coverage_iOS.txt > coverage/percentage_iOS.txt
	echo "iOS Coverage Pct:"
	cat coverage/percentage_iOS.txt

percentage-macOS: coverage-macOS
	awk '/ SF2Lib / { print $$4 }' coverage/coverage_macOS.txt > coverage/percentage_macOS.txt
	echo "macOS Coverage Pct:"
	cat coverage/percentage_macOS.txt

coverage-iOS: test-iOS
	-mkdir coverage
	cp -r $(PWD)/.DerivedData-iOS/Logs/Test/*.xcresult coverage/iOS.xcresult
	$(XCCOV) $(PWD)/.DerivedData-iOS/Logs/Test/*.xcresult > coverage/coverage_iOS.txt
	echo "iOS Coverage:"
	cat coverage/coverage_iOS.txt

coverage-macOS: test-macOS
	-mkdir coverage
	cp -r $(PWD)/.DerivedData-macOS/Logs/Test/*.xcresult coverage/macOS.xcresult
	$(XCCOV) $(PWD)/.DerivedData-macOS/Logs/Test/*.xcresult > coverage/coverage_macOS.txt
	echo "macOS Coverage:"
	cat coverage/coverage_macOS.txt

test-iOS:
	rm -rf "$(PWD)/.DerivedData-iOS"
	xcodebuild -list
	set -o pipefail && xcodebuild test \
		$(BUILD_FLAGS) \
		-derivedDataPath "$(PWD)/.DerivedData-iOS" \
		-destination platform="$(PLATFORM_IOS)" \
		$(XCB)

test-macOS:
	rm -rf "$(PWD)/.DerivedData-macOS"
	set -o pipefail && xcodebuild test \
		$(BUILD_FLAGS) \
		-derivedDataPath "$(PWD)/.DerivedData-macOS" \
		-destination platform="$(PLATFORM_MACOS)" \
		$(XCB)

# libFuzzer target for SF2 parsing (Fuzz/SF2FileFuzzer.mm). Apple clang ships without the libFuzzer runtime, so this
# uses Homebrew LLVM (`brew install llvm`). Run `make fuzz FUZZ_TIME=600` for a longer session. Crashing inputs are
# written to .fuzz/.
FUZZ_LLVM ?= /opt/homebrew/opt/llvm
FUZZ_CXX = $(FUZZ_LLVM)/bin/clang++
FUZZ_TIME ?= 60
FUZZ_OUT = $(PWD)/.fuzz
FUZZ_SDK = $(shell xcrun --show-sdk-path)
FUZZ_DSPHEADERS = $(PWD)/.build/checkouts/DSPHeaders/Sources/DSPHeaders
FUZZ_SOURCES = $(shell find Sources/SF2File Sources/SF2Util Sources/SF2Lib -name '*.mm' -not -path '*/.~/*') \
	$(wildcard $(FUZZ_DSPHEADERS)/*.mm)
FUZZ_FLAGS = -std=c++2b -g -O1 -isysroot $(FUZZ_SDK) -fobjc-arc \
	-ISources/SF2File/include -ISources/SF2Util/include -ISources/SF2Lib/include -I$(FUZZ_DSPHEADERS)/include \
	-DCHECKED_VECTOR_INDEXING=0 -DPLAY_AUDIO=0 -DUSE_ACCELERATE=1
FUZZ_LDFLAGS = -L$(FUZZ_LLVM)/lib/c++ -Wl,-rpath,$(FUZZ_LLVM)/lib/c++ \
	-framework Foundation -framework Accelerate -framework AudioToolbox -framework AVFoundation

fuzz-build:
	swift package resolve
	mkdir -p $(FUZZ_OUT)/corpus
	$(FUZZ_CXX) -std=c++2b -isysroot $(FUZZ_SDK) -ISources/TestUtils Fuzz/MakeSeeds.cpp $(FUZZ_LDFLAGS) \
		-o $(FUZZ_OUT)/make-seeds
	$(FUZZ_OUT)/make-seeds $(FUZZ_OUT)/corpus
	$(FUZZ_CXX) $(FUZZ_FLAGS) -fsanitize=fuzzer,address,undefined Fuzz/SF2FileFuzzer.mm $(FUZZ_SOURCES) \
		$(FUZZ_LDFLAGS) -o $(FUZZ_OUT)/sf2-file-fuzzer

fuzz: fuzz-build
	$(FUZZ_OUT)/sf2-file-fuzzer -max_total_time=$(FUZZ_TIME) -max_len=65536 -artifact_prefix=$(FUZZ_OUT)/ \
		$(FUZZ_OUT)/corpus

# DocC documentation for the C++ API (see Docs/build-docs.sh). Output goes to .docs/ and is published to GitHub Pages
# by .github/workflows/Docs.yml.
docs:
	Docs/build-docs.sh

.PHONY: report test-iOS test-macOS coverage-iOS coverage-macOS coverage-iOS percentage-macOS percentage-iOS fuzz fuzz-build \
	docs

clean:
	-rm -rf $(PWD)/.DerivedData-macOS $(PWD)/.DerivedData-iOS coverage*.txt percentage*.txt
