.PHONY: generate test build clean notifier-test notifier-build notifier-image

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

notifier-test:
	cd notifier && go test ./...

notifier-build:
	cd notifier && go build ./...

notifier-image:
	docker build -t refrigate-notifier notifier
