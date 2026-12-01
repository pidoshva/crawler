.PHONY: build test run app release install uninstall media clean

build:
	swift build

test:
	swift test

run: build
	CRAWLER_DEBUG=1 .build/debug/crawlerd

app:
	scripts/bundle.sh build

release:
	scripts/release.sh

install:
	./install.sh

unrelease:
	scripts/release.sh

install:
	./uninstall.sh

media: app
	build/Crawler.app/Contents/MacOS/crawlerd --render docs/hero.gif --width 760 --height 420 --scale 1 \
	  --frames 90 --seconds 3 --set:design wire --set:palette classic --set:count 1
	build/Crawler.app/Contents/MacOS/crawlerd --render docs/pet.gif --width 600 --height 330 --scale 1 \
	  --frames 150 --seconds 6.5 --seed 8 --still-cursor --no-burst --set:mode follow --set:ghosts on
	scripts/designs-gallery.sh

clean:
	rm -rf .build build
