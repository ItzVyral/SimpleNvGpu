# SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
# SimpleNvGpu — build du kext sans projet Xcode (Xcode ou Command Line Tools requis).
# À lancer sur macOS 26 (le Hackintosh lui-même convient) : `make`, puis `make check`.
#
# Les headers Kernel.framework viennent du SDK macOS d'Xcode. Le KDK ne sert
# qu'au débogage symbolique des panics.
#
# Écrit sous Windows, jamais exécuté : en cas d'échec d'édition de liens, voir
# docs/macos26.md § « Build avec Xcode ».

NAME      := SimpleNvGpu
SRC_DIR   := $(NAME)
BUILD     := build
KEXT      := $(BUILD)/$(NAME).kext

SDK       ?= $(shell xcrun --sdk macosx --show-sdk-path)
KHEADERS  := $(SDK)/System/Library/Frameworks/Kernel.framework/Headers
CXX       := $(shell xcrun --find clang++)
CC        := $(shell xcrun --find clang)
# Priorité macOS 26 Tahoe (Darwin 25). Le code ne dépend d'aucune API propre à
# la 26 ; MINOS peut être abaissé à 15.0 si besoin.
MINOS     ?= 26.0

COMMON  := -arch x86_64 -isysroot $(SDK) -mmacosx-version-min=$(MINOS) \
           -mkernel -nostdinc -I$(KHEADERS) -I$(SRC_DIR) \
           -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE -DAPPLE -DNeXT \
           -fno-builtin -fno-common -O2 -g -Wall -Wextra -Wno-unused-parameter \
           -Wno-deprecated-declarations -Wno-inconsistent-missing-override
CXXFLAGS := $(COMMON) -std=c++17 -fapple-kext -fno-exceptions -fno-rtti
CFLAGS   := $(COMMON)
LDFLAGS  := -arch x86_64 -isysroot $(SDK) -mmacosx-version-min=$(MINOS) \
            -nostdlib -Xlinker -kext -lkmodc++ -lkmod -lcc_kext

CPP_SRCS := SimpleNvGpu.cpp SimpleNvUserClient.cpp SimpleNvFramebuffer.cpp \
            NvGsp.cpp NvRm.cpp NvMemory.cpp NvElf.cpp BootArgs.cpp
OBJS     := $(addprefix $(BUILD)/,$(CPP_SRCS:.cpp=.o)) $(BUILD)/kmod_info.o
HEADERS  := $(wildcard $(SRC_DIR)/*.hpp) $(SRC_DIR)/SimpleNvShared.h

.PHONY: all clean check

all: $(KEXT)

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/%.o: $(SRC_DIR)/%.cpp $(HEADERS) | $(BUILD)
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(BUILD)/kmod_info.o: $(SRC_DIR)/kmod_info.c | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@

$(KEXT): $(OBJS) $(SRC_DIR)/Info.plist
	rm -rf $(KEXT)
	mkdir -p $(KEXT)/Contents/MacOS
	$(CXX) $(LDFLAGS) $(OBJS) -o $(KEXT)/Contents/MacOS/$(NAME)
	cp $(SRC_DIR)/Info.plist $(KEXT)/Contents/Info.plist
	plutil -lint $(KEXT)/Contents/Info.plist
	@echo "OK -> $(KEXT)"

# Vérifie la structure et la résolution des symboles (ne charge pas le kext).
check: $(KEXT)
	file $(KEXT)/Contents/MacOS/$(NAME)
	nm -m $(KEXT)/Contents/MacOS/$(NAME) | grep -E 'kmod_info|MetaClass' | head -20
	kmutil libraries -p $(KEXT) --undef-symbols || true

clean:
	rm -rf $(BUILD)
