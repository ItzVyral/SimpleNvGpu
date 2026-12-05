# SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
# SimpleNvMetal — couche Metal -> Vulkan (dylib injectable).
#
# Prérequis : Xcode (SDK macOS 26) et un loader Vulkan + headers :
#   - pour tester SANS la RTX : Vulkan SDK LunarG (loader + MoltenVK), SNM_ANY_DEVICE=1 ;
#   - sur la RTX : loader + ICD NVK porté (docs/nvk-port.md).
# VULKAN_SDK doit pointer vers .../macOS du Vulkan SDK (include/ et lib/).

VULKAN_SDK ?= /usr/local
MINOS      ?= 26.0
CXX        := xcrun clang++
ARCH       ?= -arch x86_64

CXXFLAGS := $(ARCH) -mmacosx-version-min=$(MINOS) -std=c++17 -fobjc-arc -O2 -g \
            -Wall -Wno-protocol -Wno-objc-protocol-property-synthesis -Wno-nullability-completeness \
            -I$(VULKAN_SDK)/include
LDFLAGS  := $(ARCH) -mmacosx-version-min=$(MINOS) -dynamiclib \
            -framework Foundation -framework Metal -framework IOKit \
            -L$(VULKAN_SDK)/lib -lvulkan -Wl,-rpath,$(VULKAN_SDK)/lib \
            -install_name @rpath/libSimpleNvMetal.dylib

SRCS := $(wildcard src/*.mm)
OBJS := $(patsubst src/%.mm,build/%.o,$(SRCS))

.PHONY: all clean test

all: build/libSimpleNvMetal.dylib

build:
	mkdir -p build

build/%.o: src/%.mm src/SNMCommon.h | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/libSimpleNvMetal.dylib: $(OBJS)
	$(CXX) $(LDFLAGS) $(OBJS) -o $@
	codesign -s - -f $@

test: all
	$(MAKE) -C tests/triangle run

clean:
	rm -rf build
	$(MAKE) -C tests/triangle clean
