// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — contrôleur principal (IOService sur IOPCIDevice).
//
// Responsabilités :
//   - matching PCI, identification (phase 1, lecture seule) ;
//   - mapping BAR0 (MMIO), inventaire des BAR ;
//   - phase >= 2 : bus-master, interruption MSI, GSP (préparation logicielle) ;
//   - point d'entrée de l'IOUserClient (SimpleNvUserClient) ;
//   - nub pour SimpleNvFramebuffer, qui matche sur la classe SimpleNvGpu.
#pragma once

#include <IOKit/IOService.h>
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOWorkLoop.h>
#include <IOKit/IOFilterInterruptEventSource.h>
#include <IOKit/pci/IOPCIDevice.h>

#include "NvMmio.hpp"
#include "NvGsp.hpp"
#include "NvMemory.hpp"
#include "NvRm.hpp"
#include "SimpleNvShared.h"

#define SNVG_LOG(fmt, ...) IOLog("SimpleNvGpu: " fmt "\n", ##__VA_ARGS__)
#define SNVG_DBG(fmt, ...) do { if (verbose_) IOLog("SimpleNvGpu[dbg]: " fmt "\n", ##__VA_ARGS__); } while (0)

class SimpleNvGpu : public IOService {
    OSDeclareDefaultStructors(SimpleNvGpu);

public:
    IOService  *probe(IOService *provider, SInt32 *score) override;
    bool        start(IOService *provider) override;
    void        stop(IOService *provider) override;
    void        free() override;
    IOWorkLoop *getWorkLoop() const override { return workLoop_; }

    // --- API pour SimpleNvUserClient (sérialisée par gpuLock_) ---
    void     fillInfo(SnvgInfo *out);
    IOReturn uploadFirmware(uint32_t kind, IOMemoryDescriptor *src, uint64_t length);
    IOReturn gspPrepare();
    IOReturn gspBoot();
    IOReturn readRegister(uint32_t offset, uint32_t *value);
    NvRm    *rm() { return &rm_; }          // appels sous lockGpu()
    void     lockGpu()   { IOLockLock(gpuLock_); }
    void     unlockGpu() { IOLockUnlock(gpuLock_); }
    uint32_t phase() const { return phase_; }

    // --- API pour SimpleNvFramebuffer ---
    IOPCIDevice    *pciDevice() const { return pci_; }
    // Renvoie le BAR (IODeviceMemory, non retenu) contenant [phys, phys+len), ou nullptr.
    IODeviceMemory *barContaining(uint64_t phys, uint64_t len, uint64_t *offsetInBar) const;
    void            setFramebufferActive(bool active) { fbActive_ = active; }

    bool verbose() const { return verbose_; }

private:
    IOPCIDevice  *pci_      = nullptr;
    IOMemoryMap  *bar0Map_  = nullptr;
    NvMmio        mmio_;
    IOLock       *gpuLock_  = nullptr;

    IOWorkLoop                   *workLoop_ = nullptr;
    IOFilterInterruptEventSource *irq_      = nullptr;
    volatile SInt32               irqCount_ = 0;

    NvGsp      gsp_;
    NvRm       rm_;
    NvVramHeap vram_;

    uint32_t phase_   = 1;
    bool     verbose_ = false;
    bool     fbActive_ = false;

    // Identité (remplie en phase 1)
    uint16_t vendor_ = 0, device_ = 0, svendor_ = 0, sdevice_ = 0;
    uint32_t classRev_ = 0, boot0_ = 0, boot42_ = 0, chipset_ = 0;
    uint64_t bar1Size_ = 0, bar1Phys_ = 0;

    void readPciIdentity();
    void logBars();
    bool mapBar0();
    bool readChipIdentity();
    bool setupInterrupts();
    void teardownInterrupts();

    bool filterInterrupt(IOFilterInterruptEventSource *src);
    void handleInterrupt(IOInterruptEventSource *src, int count);
};
