# SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
snvgctl: snvgctl.c ../../kext/SimpleNvGpu/SimpleNvShared.h
	xcrun clang -arch x86_64 -mmacosx-version-min=15.0 -O2 -Wall -o $@ snvgctl.c -framework IOKit -framework CoreFoundation

clean:
	rm -f snvgctl
