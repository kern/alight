APP := build/Alight.app
SOURCES := $(wildcard Sources/*.swift)

.PHONY: build test install uninstall clean
build: $(APP)

$(APP): $(SOURCES) Resources/Info.plist build/Alight.icns Makefile
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	swiftc -O -swift-version 5 -parse-as-library -target $(shell uname -m)-apple-macos14.0 \
		$(SOURCES) -o $(APP)/Contents/MacOS/Alight
	cp Resources/Info.plist $(APP)/Contents/
	cp build/Alight.icns $(APP)/Contents/Resources/
	codesign --force --sign - $(APP)

build/Alight.icns: Sources/LightIcon.swift scripts/make-icon/main.swift
	mkdir -p build
	swiftc $^ -o build/make-icon
	build/make-icon build/Alight.iconset
	iconutil -c icns build/Alight.iconset -o $@

test:
	mkdir -p build
	swiftc -swift-version 5 $(addprefix Sources/,Policy.swift Discovery.swift Light.swift) $(wildcard Tests/*.swift) -o build/tests
	build/tests

install: build
	-pkill -x Alight && sleep 1
	rm -rf /Applications/Alight.app
	cp -R $(APP) /Applications/
	open /Applications/Alight.app

# Removes the app. Turn off "Open at login" first.
uninstall:
	-pkill -x Alight && sleep 1
	rm -rf /Applications/Alight.app

clean:
	rm -rf build
