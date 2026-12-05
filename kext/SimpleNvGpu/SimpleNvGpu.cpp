// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — contrôleur principal.
#include "SimpleNvGpu.hpp"
#include "BootArgs.hpp"
#include "NvRegs.hpp"

#include <string.h>

OSDefineMetaClassAndStructors(SimpleNvGpu, IOService);

namespace {

constexpr uint16_t kNvidiaVendorId = 0x10DE;

// TODO(vérifier) : device ID RTX 5070 Ti. Le kext n'en dépend pas, c'est informatif.
struct KnownDevice { uint16_t id; const char *name; };
const KnownDevice kKnownDevices[] = {
    { 0x2C05, "GeForce RTX 5070 Ti (GB203) [MEM, à confirmer]" },
};

const char *knownName(uint16_t id) {
    for (auto &d : kKnownDevices) if (d.id == id) return d.name;
    return nullptr;
}

} // namespace

// ---------------------------------------------------------------------------
// Cycle de vie
// ---------------------------------------------------------------------------

IOService *SimpleNvGpu::probe(IOService *provider, SInt32 *score) {
    if (snvg::bootFlag("-snvgoff")) {
        SNVG_LOG("désactivé par -snvgoff");
        return nullptr;
    }
    IOPCIDevice *pci = OSDynamicCast(IOPCIDevice, provider);
    if (!pci) return nullptr;
    if (pci->configRead16(kIOPCIConfigVendorID) != kNvidiaVendorId) return nullptr;

    // Classe matérielle réelle (pas la propriété "class-code", modifiable par
    // WhateverGreen -wegnoegpu). 0x03 = display : exclut l'audio HDMI (0x04).
    uint32_t classRev = pci->configRead32(kIOPCIConfigRevisionID);
    if ((classRev >> 24) != 0x03) return nullptr;

    return IOService::probe(provider, score);
}

bool SimpleNvGpu::start(IOService *provider) {
    if (!IOService::start(provider)) return false;

    pci_ = OSDynamicCast(IOPCIDevice, provider);
    if (!pci_) return false;
    pci_->retain();

    verbose_ = snvg::bootFlag("-snvgdbg");
    uint32_t ph = 1;
    if (snvg::bootValue("snvgphase", &ph) && ph >= 1 && ph <= 2) phase_ = ph;
    const bool writes = snvg::bootFlag("-snvgwrite");

    gpuLock_ = IOLockAlloc();
    workLoop_ = IOWorkLoop::workLoop();
    if (!gpuLock_ || !workLoop_) {
        SNVG_LOG("allocation lock/workloop échouée");
        return false;
    }

    SNVG_LOG("start — version 0.3.0, phase %u%s%s", phase_,
             writes ? ", écritures MMIO AUTORISÉES" : "", verbose_ ? ", debug" : "");
    setProperty("SNG-Phase", phase_, 32);

    readPciIdentity();
    logBars();

    if (!mapBar0()) {
        SNVG_LOG("échec du mapping BAR0 — le service reste publié sans MMIO");
        setProperty("SNG-Status", "bar0-map-failed");
        registerService();
        return true;
    }
    mmio_.attach(reinterpret_cast<volatile uint32_t *>(bar0Map_->getVirtualAddress()),
                 bar0Map_->getLength(), writes);

    bool identityOk = readChipIdentity();
    setProperty("SNG-Status", identityOk ? "identity-ok" : "identity-unreadable");

    gsp_.init(&mmio_, chipset_, verbose_);
    rm_.init(&gsp_);

    // VRAM : on ne connaît que l'ouverture BAR1. La vraie taille et les zones
    // réservées viendront de GSP (TODO phase 2). Le tas n'est donc pas utilisé.
    vram_.init(0, 0);

    if (phase_ >= 2 && identityOk) {
        SNVG_LOG("phase 2 : activation bus-master + MSI");
        pci_->setBusMasterEnable(true);
        if (!setupInterrupts()) SNVG_LOG("pas d'interruption MSI (non bloquant)");
        gsp_.logFalconState();
    }

    registerService();   // publie le nub : SimpleNvFramebuffer et les clients userspace peuvent matcher
    SNVG_LOG("start terminé");
    return true;
}

void SimpleNvGpu::stop(IOService *provider) {
    SNVG_LOG("stop");
    teardownInterrupts();
    if (gpuLock_) IOLockLock(gpuLock_);
    rm_.destroy();
    gsp_.destroy();
    vram_.destroy();
    if (gpuLock_) IOLockUnlock(gpuLock_);
    if (phase_ >= 2 && pci_) pci_->setBusMasterEnable(false);
    mmio_.detach();
    OSSafeReleaseNULL(bar0Map_);
    IOService::stop(provider);
}

void SimpleNvGpu::free() {
    OSSafeReleaseNULL(irq_);
    OSSafeReleaseNULL(workLoop_);
    OSSafeReleaseNULL(bar0Map_);
    OSSafeReleaseNULL(pci_);
    if (gpuLock_) { IOLockFree(gpuLock_); gpuLock_ = nullptr; }
    IOService::free();
}

// ---------------------------------------------------------------------------
// Phase 1 : identification
// ---------------------------------------------------------------------------

void SimpleNvGpu::readPciIdentity() {
    vendor_   = pci_->configRead16(kIOPCIConfigVendorID);
    device_   = pci_->configRead16(kIOPCIConfigDeviceID);
    svendor_  = pci_->configRead16(kIOPCIConfigSubSystemVendorID);
    sdevice_  = pci_->configRead16(kIOPCIConfigSubSystemID);
    classRev_ = pci_->configRead32(kIOPCIConfigRevisionID);
    uint16_t cmd = pci_->configRead16(kIOPCIConfigCommand);

    SNVG_LOG("PCI %04x:%04x subsys %04x:%04x class %06x rev %02x cmd %04x @ %u:%u.%u",
             vendor_, device_, svendor_, sdevice_, classRev_ >> 8, classRev_ & 0xFF, cmd,
             pci_->getBusNumber(), pci_->getDeviceNumber(), pci_->getFunctionNumber());

    const char *name = knownName(device_);
    SNVG_LOG("modèle : %s", name ? name : "inconnu de la table (non bloquant)");

    setProperty("SNG-VendorID", vendor_, 16);
    setProperty("SNG-DeviceID", device_, 16);
    setProperty("SNG-SubsysVendorID", svendor_, 16);
    setProperty("SNG-SubsysID", sdevice_, 16);
    setProperty("SNG-ClassRev", classRev_, 32);
}

void SimpleNvGpu::logBars() {
    for (uint8_t reg = kIOPCIConfigBaseAddress0; reg <= kIOPCIConfigBaseAddress5; reg += 4) {
        IODeviceMemory *mem = pci_->getDeviceMemoryWithRegister(reg);
        if (!mem) continue;
        uint64_t phys = mem->getPhysicalSegment(0, nullptr, kIOMemoryMapperNone);
        uint64_t len  = mem->getLength();
        SNVG_LOG("BAR reg 0x%02x : phys 0x%llx taille 0x%llx (%llu MiB)", reg,
                 (unsigned long long)phys, (unsigned long long)len, (unsigned long long)(len >> 20));
        // [MEM] Sur les GPU NVIDIA récents : BAR0 = registres, BAR1 (reg 0x14, 64 bits)
        // = ouverture VRAM, BAR3 (reg 0x1C) = instance memory. TODO(vérifier) sur Blackwell.
        if (reg == kIOPCIConfigBaseAddress1) { bar1Size_ = len; bar1Phys_ = phys; }
    }
    setProperty("SNG-BAR1-Size", bar1Size_, 64);
    if (bar1Size_ && bar1Size_ < (256ULL << 20)) {
        SNVG_LOG("BAR1 < 256 MiB : Resizable BAR probablement désactivé (BIOS / OpenCore ResizeAppleGpuBars)");
    }
}

bool SimpleNvGpu::mapBar0() {
    uint16_t cmd = pci_->configRead16(kIOPCIConfigCommand);
    if (!(cmd & kIOPCICommandMemorySpace)) {
        SNVG_LOG("Memory Space désactivé (cmd=%04x) — activation", cmd);
        pci_->setMemoryEnable(true);
    }
    bar0Map_ = pci_->mapDeviceMemoryWithRegister(kIOPCIConfigBaseAddress0, kIOMapInhibitCache);
    if (!bar0Map_) return false;
    SNVG_LOG("BAR0 mappé : %llu MiB", (unsigned long long)(bar0Map_->getLength() >> 20));
    setProperty("SNG-BAR0-Size", (unsigned long long)bar0Map_->getLength(), 64);
    return true;
}

bool SimpleNvGpu::readChipIdentity() {
    boot0_ = mmio_.rd32(nvreg::PMC_BOOT_0);
    SNVG_LOG("NV_PMC_BOOT_0  = 0x%08x", boot0_);
    setProperty("SNG-PMC_BOOT_0", boot0_, 32);

    if (boot0_ == nvreg::READ_DEAD) {
        SNVG_LOG("BOOT_0 = 0xFFFFFFFF : GPU muet (D3cold, _OFF ACPI, disable-gpu, lien PCIe ?)");
        return false;
    }
    if (nvreg::isPriError(boot0_)) SNVG_LOG("BOOT_0 ressemble à une erreur priv (0xBADFxxxx)");

    boot42_ = mmio_.rd32(nvreg::PMC_BOOT_42);
    SNVG_LOG("NV_PMC_BOOT_42 = 0x%08x", boot42_);
    setProperty("SNG-PMC_BOOT_42", boot42_, 32);

    if (boot42_ != nvreg::READ_DEAD && boot42_ != 0) {
        chipset_ = nvreg::boot42Chipset(boot42_);
        SNVG_LOG("chipset (décodage [MEM]) : 0x%03x arch 0x%02x impl 0x%x%s", chipset_,
                 nvreg::chipsetArch(chipset_), nvreg::chipsetImpl(chipset_),
                 chipset_ == nvreg::CHIPSET_GB203 ? " -> GB203 (RTX 5070 Ti / 5080)" :
                 nvreg::chipsetArch(chipset_) == nvreg::ARCH_BLACKWELL_GB20X ? " -> Blackwell GB20x" :
                 " -> pas Blackwell GB20x ?");
        setProperty("SNG-Chipset", chipset_, 32);
    }
    return true;
}

// ---------------------------------------------------------------------------
// Interruptions (phase 2)
// ---------------------------------------------------------------------------

bool SimpleNvGpu::setupInterrupts() {
    // Cherche une source MSI. IOPCIFamily expose les vecteurs MSI comme
    // sources de type kIOInterruptTypePCIMessaged.
    int msiIndex = -1;
    for (int i = 0; ; i++) {
        int type = 0;
        if (pci_->getInterruptType(i, &type) != kIOReturnSuccess) break;
        if (type & kIOInterruptTypePCIMessaged) { msiIndex = i; break; }
    }
    if (msiIndex < 0) {
        // On refuse volontairement l'INTx : sans acquittement GPU (registres [UNK]),
        // une IRQ par niveau tournerait en boucle.
        SNVG_LOG("aucune source MSI ; INTx refusé (impossible d'acquitter)");
        return false;
    }

    irq_ = IOFilterInterruptEventSource::filterInterruptEventSource(
        this,
        OSMemberFunctionCast(IOInterruptEventAction, this, &SimpleNvGpu::handleInterrupt),
        OSMemberFunctionCast(IOFilterInterruptAction, this, &SimpleNvGpu::filterInterrupt),
        pci_, msiIndex);
    if (!irq_) return false;
    if (workLoop_->addEventSource(irq_) != kIOReturnSuccess) {
        OSSafeReleaseNULL(irq_);
        return false;
    }
    irq_->enable();
    SNVG_LOG("MSI index %d activé", msiIndex);
    return true;
}

void SimpleNvGpu::teardownInterrupts() {
    if (irq_) {
        irq_->disable();
        if (workLoop_) workLoop_->removeEventSource(irq_);
        OSSafeReleaseNULL(irq_);
    }
}

// Contexte d'interruption primaire : ni lock, ni allocation, ni log.
bool SimpleNvGpu::filterInterrupt(IOFilterInterruptEventSource *) {
    OSIncrementAtomic(&irqCount_);
    // TODO : lire et acquitter l'arbre CPU_INTR (registres [UNK] pour Blackwell).
    // MSI est déclenché sur front, donc ne pas acquitter ne provoque pas de tempête.
    return false; // pas de travail différé tant que rien n'est décodé
}

void SimpleNvGpu::handleInterrupt(IOInterruptEventSource *, int) {
    // Réservé : traitement des événements GSP (statq) une fois GSP démarré.
}

// ---------------------------------------------------------------------------
// API userspace
// ---------------------------------------------------------------------------

void SimpleNvGpu::fillInfo(SnvgInfo *o) {
    bzero(o, sizeof(*o));
    o->abiVersion     = SNVG_ABI_VERSION;
    o->phase          = phase_;
    o->vendorId       = vendor_;
    o->deviceId       = device_;
    o->subsysVendorId = svendor_;
    o->subsysId       = sdevice_;
    o->classRev       = classRev_;
    o->pmcBoot0       = boot0_;
    o->pmcBoot42      = boot42_;
    o->chipset        = chipset_;
    o->bar0Size       = mmio_.length();
    o->bar1Size       = bar1Size_;
    o->bar1Phys       = bar1Phys_;
    IOLockLock(gpuLock_);
    o->gspState       = gsp_.state();
    o->fwLoadedMask   = gsp_.loadedMask();
    IOLockUnlock(gpuLock_);
    o->irqCount       = (uint32_t)irqCount_;
    o->fbState        = fbActive_ ? 1 : 0;
}

IOReturn SimpleNvGpu::uploadFirmware(uint32_t kind, IOMemoryDescriptor *src, uint64_t length) {
    if (phase_ < 2) return kIOReturnNotPermitted;
    IOLockLock(gpuLock_);
    IOReturn r = gsp_.setFirmware(kind, src, length);
    IOLockUnlock(gpuLock_);
    return r;
}

IOReturn SimpleNvGpu::gspPrepare() {
    if (phase_ < 2) return kIOReturnNotPermitted;
    IOLockLock(gpuLock_);
    IOReturn r = gsp_.prepare();
    IOLockUnlock(gpuLock_);
    return r;
}

IOReturn SimpleNvGpu::gspBoot() {
    if (phase_ < 2) return kIOReturnNotPermitted;
    IOLockLock(gpuLock_);
    IOReturn r = gsp_.boot();
    IOLockUnlock(gpuLock_);
    return r;
}

IOReturn SimpleNvGpu::readRegister(uint32_t offset, uint32_t *value) {
    if (!verbose_) return kIOReturnNotPermitted;   // -snvgdbg requis
    if (!mmio_.inRange(offset)) return kIOReturnBadArgument;
    *value = mmio_.rd32(offset);
    return kIOReturnSuccess;
}

IODeviceMemory *SimpleNvGpu::barContaining(uint64_t phys, uint64_t len, uint64_t *offsetInBar) const {
    if (!pci_) return nullptr;
    for (uint8_t reg = kIOPCIConfigBaseAddress0; reg <= kIOPCIConfigBaseAddress5; reg += 4) {
        IODeviceMemory *mem = pci_->getDeviceMemoryWithRegister(reg);
        if (!mem) continue;
        uint64_t base = mem->getPhysicalSegment(0, nullptr, kIOMemoryMapperNone);
        uint64_t size = mem->getLength();
        if (phys >= base && len <= size && phys - base <= size - len) {
            if (offsetInBar) *offsetInBar = phys - base;
            return mem;
        }
    }
    return nullptr;
}
