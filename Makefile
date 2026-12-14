.PHONY: build test run install clean

build:
	./scripts/build.sh

test:
	./scripts/test.sh

run:
	open "dist/MacPick.app"

install:
	./scripts/install.sh

clean:
	rm -rf .build dist
