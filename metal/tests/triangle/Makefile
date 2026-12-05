# SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
# Test triangle : référence Apple Metal vs SimpleNvMetal.
# Prérequis : Xcode + composant Metal Toolchain (xcrun metal), glslangValidator (Vulkan SDK).

VULKAN_SDK ?= /usr/local
GLSLANG    ?= $(VULKAN_SDK)/bin/glslangValidator
DYLIB      := ../../build/libSimpleNvMetal.dylib
ARCH       ?= -arch x86_64

.PHONY: all run run-apple run-snm clean

all: triangle build/triangle.metallib build/spirv/vertex_main.spv build/spirv/fragment_main.spv

triangle: main.m
	xcrun clang $(ARCH) -fobjc-arc -O1 -o $@ $< -framework Foundation -framework Metal

build:
	mkdir -p build/spirv

build/triangle.metallib: shaders/triangle.metal | build
	xcrun -sdk macosx metal -c $< -o build/triangle.air
	xcrun -sdk macosx metallib build/triangle.air -o $@

# SPIR-V + réflexion écrits à la main (en attendant air2spirv).
build/spirv/vertex_main.spv: shaders/triangle.vert | build
	$(GLSLANG) -V --target-env vulkan1.3 $< -o $@
	echo '{"name":"vertex_main","stage":"vertex","entry":"main","bindings":[{"kind":"buffer","index":0,"set":0,"binding":0}]}' > build/spirv/vertex_main.json

build/spirv/fragment_main.spv: shaders/triangle.frag | build
	$(GLSLANG) -V --target-env vulkan1.3 $< -o $@
	echo '{"name":"fragment_main","stage":"fragment","entry":"main","bindings":[]}' > build/spirv/fragment_main.json

run-apple: all
	./triangle

# SNM_ANY_DEVICE=1 : accepte MoltenVK (Mac sans RTX). À retirer sur la RTX + NVK.
run-snm: all
	DYLD_INSERT_LIBRARIES=$(DYLIB) SNM_SPIRV_DIR=build/spirv SNM_ANY_DEVICE=1 ./triangle

run: run-apple run-snm

clean:
	rm -rf build triangle
