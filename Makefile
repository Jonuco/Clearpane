.PHONY: build run test universal debug verify clean
export IMAGE
build:
	./scripts/build.sh
universal:
	./scripts/build.sh --universal
debug:
	CONFIG=debug ./scripts/build.sh
run:
	./scripts/run.sh
test:
	./scripts/test.sh
verify:
	./scripts/verify-bundle.sh dist/Binoculars.app
clean:
	rm -rf .build .build-arm64 .build-x86_64 dist
