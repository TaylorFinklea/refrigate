.PHONY: generate test build clean

PROJECT := ios/Refrigate.xcodeproj
SCHEME  := Refrigate
DEST    := platform=iOS Simulator,name=Refrigate-Test

generate:
	cd ios && xcodegen generate

test: generate
	xcodebuild test -project $(PROJECT) -scheme $(SCHEME) -destination '$(DEST)' | xcbeautify

build: generate
	xcodebuild build -project $(PROJECT) -scheme $(SCHEME) -destination '$(DEST)' | xcbeautify

clean:
	rm -rf ios/Refrigate.xcodeproj
	rm -rf ~/Library/Developer/Xcode/DerivedData/Refrigate-*
