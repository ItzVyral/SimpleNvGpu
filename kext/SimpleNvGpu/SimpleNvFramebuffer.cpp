// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
#include "SimpleNvFramebuffer.hpp"
#include "SimpleNvGpu.hpp"
#include "BootArgs.hpp"

#include <IOKit/IOPlatformExpert.h>
#include <string.h>

#define FB_LOG(fmt, ...) IOLog("SimpleNvGpu[fb]: " fmt "\n", ##__VA_ARGS__)

OSDefineMetaClassAndStructors(SimpleNvFramebuffer, IOFramebuffer);

IOService *SimpleNvFramebuffer::probe(IOService *provider, SInt32 *score) {
    if (!snvg::bootFlag("-snvgfb")) return nullptr;
    if (!OSDynamicCast(SimpleNvGpu, provider)) return nullptr;
    return IOFramebuffer::probe(provider, score);
}

bool SimpleNvFramebuffer::start(IOService *provider) {
    gpu_ = OSDynamicCast(SimpleNvGpu, provider);
    if (!gpu_) return false;

    // Description du framebuffer de boot (GOP), via l'API publique du platform expert.
    PE_Video video;
    bzero(&video, sizeof(video));
    IOPlatformExpert *pe = getPlatform();
    if (!pe || pe->getConsoleInfo(&video) != kIOReturnSuccess || video.v_baseAddr == 0) {
        FB_LOG("pas d'info console (PE_Video) — abandon");
        return false;
    }
    width_    = (uint32_t)video.v_width;
    height_   = (uint32_t)video.v_height;
    rowBytes_ = (uint32_t)video.v_rowBytes;
    depth_    = (uint32_t)video.v_depth;
    uint64_t phys = (uint64_t)video.v_baseAddr + (uint64_t)video.v_offset;
    uint64_t len  = (uint64_t)rowBytes_ * height_;

    FB_LOG("GOP : %ux%u %u bpp, rowBytes %u, phys 0x%llx (offset 0x%lx)", width_, height_, depth_,
           rowBytes_, (unsigned long long)phys, (unsigned long)video.v_offset);

    if (depth_ != 32) {
        FB_LOG("profondeur %u non gérée (32 bpp seulement)", depth_);
        return false;
    }

    // Le framebuffer de boot doit appartenir à CE GPU (sinon : iGPU ou autre carte).
    uint64_t off = 0;
    IODeviceMemory *bar = gpu_->barContaining(phys, len, &off);
    if (!bar) {
        FB_LOG("le framebuffer GOP n'est dans aucun BAR de la RTX — écran branché ailleurs ? abandon");
        return false;
    }
    aperture_ = IODeviceMemory::withSubRange(bar, off, len);
    vram_ = bar;
    vram_->retain();
    if (!aperture_) return false;

    if (!IOFramebuffer::start(provider)) return false;
    gpu_->setFramebufferActive(true);
    FB_LOG("passthrough GOP actif (aucune accélération)");
    return true;
}

void SimpleNvFramebuffer::stop(IOService *provider) {
    if (gpu_) gpu_->setFramebufferActive(false);
    IOFramebuffer::stop(provider);
}

void SimpleNvFramebuffer::free() {
    OSSafeReleaseNULL(aperture_);
    OSSafeReleaseNULL(vram_);
    IOFramebuffer::free();
}

// ---------------------------------------------------------------------------
// IOFramebuffer : un seul mode (celui du GOP), une seule profondeur (index 0 = 32 bpp).
// ---------------------------------------------------------------------------

IOReturn SimpleNvFramebuffer::enableController() {
    return kIOReturnSuccess; // le GOP a déjà allumé la sortie
}

IODeviceMemory *SimpleNvFramebuffer::getApertureRange(IOPixelAperture aperture) {
    if (aperture != kIOFBSystemAperture || !aperture_) return nullptr;
    aperture_->retain(); // l'appelant libère
    return aperture_;
}

IODeviceMemory *SimpleNvFramebuffer::getVRAMRange() {
    if (!vram_) return nullptr;
    vram_->retain();
    return vram_;
}

const char *SimpleNvFramebuffer::getPixelFormats() {
    static const char formats[] = IO32BitDirectPixels "\0\0";
    return formats;
}

IOItemCount SimpleNvFramebuffer::getDisplayModeCount() { return 1; }

IOReturn SimpleNvFramebuffer::getDisplayModes(IODisplayModeID *all) {
    if (!all) return kIOReturnBadArgument;
    all[0] = kModeId;
    return kIOReturnSuccess;
}

IOReturn SimpleNvFramebuffer::getInformationForDisplayMode(IODisplayModeID mode, IODisplayModeInformation *info) {
    if (mode != kModeId || !info) return kIOReturnBadArgument;
    bzero(info, sizeof(*info));
    info->nominalWidth  = width_;
    info->nominalHeight = height_;
    info->refreshRate   = 60 << 16;   // inconnu : le GOP ne l'expose pas. Valeur nominale.
    info->maxDepthIndex = 0;
    info->flags         = kDisplayModeValidFlag | kDisplayModeSafeFlag | kDisplayModeDefaultFlag;
    return kIOReturnSuccess;
}

UInt64 SimpleNvFramebuffer::getPixelFormatsForDisplayMode(IODisplayModeID, IOIndex) {
    return 0; // obsolète d'après IOFramebuffer.h ; getPixelFormats() suffit
}

IOReturn SimpleNvFramebuffer::getPixelInformation(IODisplayModeID mode, IOIndex depth,
                                                  IOPixelAperture aperture, IOPixelInformation *pi) {
    if (mode != kModeId || depth != 0 || aperture != kIOFBSystemAperture || !pi) return kIOReturnBadArgument;
    bzero(pi, sizeof(*pi));
    pi->bytesPerRow      = rowBytes_;
    pi->bytesPerPlane    = 0;
    pi->bitsPerPixel     = 32;
    pi->pixelType        = kIORGBDirectPixels;
    pi->componentCount   = 3;
    pi->bitsPerComponent = 8;
    // GOP en BGRX 8:8:8:8 (PixelBlueGreenRedReserved8BitPerColor) : cas le plus courant.
    // TODO(vérifier) le PixelFormat réel du GOP de la carte (OpenCore le logue).
    pi->componentMasks[0] = 0x00FF0000; // R
    pi->componentMasks[1] = 0x0000FF00; // G
    pi->componentMasks[2] = 0x000000FF; // B
    strlcpy(pi->pixelFormat, IO32BitDirectPixels, sizeof(pi->pixelFormat));
    pi->activeWidth  = width_;
    pi->activeHeight = height_;
    return kIOReturnSuccess;
}

IOReturn SimpleNvFramebuffer::getCurrentDisplayMode(IODisplayModeID *mode, IOIndex *depth) {
    if (mode)  *mode = kModeId;
    if (depth) *depth = 0;
    return kIOReturnSuccess;
}

IOReturn SimpleNvFramebuffer::setDisplayMode(IODisplayModeID mode, IOIndex depth) {
    // Pas de modeset possible sans GSP : on n'accepte que le mode courant.
    return (mode == kModeId && depth == 0) ? kIOReturnSuccess : kIOReturnUnsupported;
}

IOReturn SimpleNvFramebuffer::getStartupDisplayMode(IODisplayModeID *mode, IOIndex *depth) {
    return getCurrentDisplayMode(mode, depth);
}

bool SimpleNvFramebuffer::isConsoleDevice() { return true; }

IOItemCount SimpleNvFramebuffer::getConnectionCount() { return 1; }

IOReturn SimpleNvFramebuffer::getAttributeForConnection(IOIndex idx, IOSelect attribute, uintptr_t *value) {
    if (idx != 0 || !value) return kIOReturnBadArgument;
    switch (attribute) {
        case kConnectionEnable:
            *value = 1;                    // un écran est branché (le GOP l'a allumé)
            return kIOReturnSuccess;
        default:
            // Pas d'EDID, de hotplug ni de backlight sans GSP/NVDisplay.
            return IOFramebuffer::getAttributeForConnection(idx, attribute, value);
    }
}
