// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — IOFramebuffer.
//
// Étape 3a (implémentée) : « passthrough GOP ». Le firmware UEFI (GOP de la
// carte) a déjà configuré un mode et un framebuffer linéaire dans la VRAM,
// accessible via BAR1. On récupère sa description (PE_Video, publique dans
// pexpert.h) et on l'expose tel quel à WindowServer : un seul mode, celui du
// boot, 32 bpp, AUCUNE accélération.
//
// Étape 3b (TODO) : modeset réel via GSP/NVDisplay (changement de résolution,
// hotplug, EDID, curseur matériel). Dépend d'un GSP démarré.
//
// Activation : boot-arg -snvgfb. Sans lui, probe() refuse et le framebuffer
// générique de macOS (s'il y en a un) garde l'écran.
#pragma once

#include <IOKit/graphics/IOFramebuffer.h>

class SimpleNvGpu;

class SimpleNvFramebuffer : public IOFramebuffer {
    OSDeclareDefaultStructors(SimpleNvFramebuffer);

public:
    IOService *probe(IOService *provider, SInt32 *score) override;
    bool       start(IOService *provider) override;
    void       stop(IOService *provider) override;
    void       free() override;

    // --- IOFramebuffer ---
    IOReturn        enableController() override;
    IODeviceMemory *getApertureRange(IOPixelAperture aperture) override;
    IODeviceMemory *getVRAMRange() override;
    const char     *getPixelFormats() override;
    IOItemCount     getDisplayModeCount() override;
    IOReturn        getDisplayModes(IODisplayModeID *allDisplayModes) override;
    IOReturn        getInformationForDisplayMode(IODisplayModeID mode, IODisplayModeInformation *info) override;
    UInt64          getPixelFormatsForDisplayMode(IODisplayModeID mode, IOIndex depth) override;
    IOReturn        getPixelInformation(IODisplayModeID mode, IOIndex depth, IOPixelAperture aperture,
                                        IOPixelInformation *pixelInfo) override;
    IOReturn        getCurrentDisplayMode(IODisplayModeID *mode, IOIndex *depth) override;
    IOReturn        setDisplayMode(IODisplayModeID mode, IOIndex depth) override;
    IOReturn        getStartupDisplayMode(IODisplayModeID *mode, IOIndex *depth) override;
    bool            isConsoleDevice() override;
    IOItemCount     getConnectionCount() override;
    IOReturn        getAttributeForConnection(IOIndex connectIndex, IOSelect attribute, uintptr_t *value) override;

private:
    static constexpr IODisplayModeID kModeId = 1;

    SimpleNvGpu    *gpu_      = nullptr;
    IODeviceMemory *aperture_ = nullptr;  // sous-plage du BAR qui contient le framebuffer GOP
    IODeviceMemory *vram_     = nullptr;  // BAR entier (ouverture VRAM)
    uint32_t width_ = 0, height_ = 0, rowBytes_ = 0, depth_ = 0;
};
