DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export DEVELOPER_DIR

.PHONY: test build install app-store package clean

test:
	swift test --package-path app

build:
	./app/build.sh

install:
	./app/build.sh --install

app-store:
	./app/build.sh --app-store

package:
	./scripts/package.sh

clean:
	rm -rf app/.build app/build dist .tear-failures
