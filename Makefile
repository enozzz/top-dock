# Commandes de Top Dock : générer le projet Xcode, compiler, lancer, installer, tester.
# Outils : Xcode 26 ou plus et XcodeGen ; SwiftLint et SwiftFormat pour `make lint` et `make format`
# (brew install xcodegen swiftlint swiftformat).
# Les builds vont dans un dossier .noindex : Spotlight ne les montre pas à côté de la copie installée.
DERIVED = build/DerivedData.noindex
APP = $(DERIVED)/Build/Products/Debug/TopDock.app
APP_RELEASE = $(DERIVED)/Build/Products/Release/TopDock.app
# Une seule destination : l'architecture de ce Mac.
DESTINATION = platform=macOS,arch=$(shell uname -m)
XCODEBUILD = xcodebuild -project TopDock.xcodeproj -scheme TopDock -destination '$(DESTINATION)' \
	-derivedDataPath $(DERIVED) -quiet

# Emplacement fixe : macOS y rattache les autorisations (Accessibilité, Enregistrement de l'écran).
INSTALL = $(HOME)/Applications/TopDock.app

# Top Dock ne tourne qu'en un exemplaire : avant d'en lancer une copie, celles de ce dossier et celle de
# ~/Applications sont fermées, et attendues 5 s au plus. Elles sont visées par le chemin exact de leur
# exécutable, jamais par le seul nom.
COPIES = $(abspath $(APP)) $(abspath $(APP_RELEASE)) $(INSTALL)
MOTIF_COPIES = ^($(subst $(eval) ,|,$(strip $(COPIES))))/Contents/MacOS/TopDock( |$$)
ARRETER = -pkill -f '$(MOTIF_COPIES)'
ATTENDRE_FIN = for i in $$(seq 50); do pgrep -f '$(MOTIF_COPIES)' >/dev/null || break; sleep 0.1; done; \
	if pgrep -f '$(MOTIF_COPIES)' >/dev/null; then echo "Top Dock tourne encore : abandon." >&2; exit 1; fi

.PHONY: generate build build-release run install test lint format clean

generate:
	xcodegen generate

build: generate
	$(XCODEBUILD) -configuration Debug build

build-release: generate
	$(XCODEBUILD) -configuration Release build

run: build
	$(ARRETER)
	@$(ATTENDRE_FIN)
	open $(APP)

install: build-release
	$(ARRETER)
	@$(ATTENDRE_FIN)
	mkdir -p $(HOME)/Applications
	rm -rf $(INSTALL)
	ditto $(APP_RELEASE) $(INSTALL)
	open $(INSTALL)

test: generate
	@# Tests en français, quelle que soit la langue du Mac : ils comparent des textes de l'interface.
	$(XCODEBUILD) -testLanguage fr -testRegion FR test

# --config : seule la configuration de ce dossier compte, même dans un dossier qui en a une autre.
lint:
	swiftlint lint --strict
	swiftformat --lint . --config .swiftformat

format:
	swiftformat . --config .swiftformat

clean:
	rm -rf build TopDock.xcodeproj
