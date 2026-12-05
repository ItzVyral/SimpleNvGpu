// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
#include "NvRm.hpp"
#include "NvGsp.hpp"

#include <IOKit/IOLib.h>

#define RM_LOG(fmt, ...) IOLog("SimpleNvGpu[rm]: " fmt "\n", ##__VA_ARGS__)

// Plan d'implémentation (TOUT dépend de GSP en marche) :
//
// allocRootObjects :
//   RPC GSP_RM_ALLOC(NV01_ROOT) -> hClient
//   RPC GSP_RM_ALLOC(NV01_DEVICE_0, parent hClient) -> hDevice
//   RPC GSP_RM_ALLOC(NV20_SUBDEVICE_0, parent hDevice) -> hSubdevice
//   RPC GSP_RM_ALLOC(VOLTA_USERMODE_A) puis mapping BAR0 de la région usermode
//   (doorbell, [MEM] NV_USERMODE_NOTIFY_CHANNEL_PENDING).
//
// vaspaceCreate : GSP_RM_ALLOC(FERMI_VASPACE_A). Le kext gère les tables de pages
//   (format MMU « ver3 » sur Hopper+ ? [UNK] pour Blackwell) et les annonce à
//   GSP, comme le fait nouveau r535 (r535_mmu / vmm).
//
// channelCreate :
//   - USERD + ring GPFIFO + ring pushbuffer alloués en mémoire système (NvDmaBuffer),
//   - GSP_RM_ALLOC(BLACKWELL_CHANNEL_GPFIFO, params NV_CHANNEL_ALLOC_PARAMS [MEM]),
//   - GSP_RM_ALLOC(classe moteur) sur le canal,
//   - récupération du « work submit token » (control NVC36F_CTRL_CMD_GPFIFO_GET_WORK_SUBMIT_TOKEN [MEM]).
//
// submit : écrire les entrées GPFIFO (va, longueur) dans le ring, avancer GP_PUT dans
//   USERD, écrire le token dans le doorbell usermode. Fence : méthode semaphore
//   release en fin de pushbuffer vers un buffer « seqno » par canal, + interruption
//   non-stall (acquittement : registres [UNK]) ou polling.
//
// wait : comparer le seqno en mémoire ; IOLockSleepDeadline réveillé par l'IRQ.

bool NvRm::init(NvGsp *gsp) {
    gsp_ = gsp;
    lock_ = IOLockAlloc();
    return lock_ != nullptr;
}

void NvRm::destroy() {
    if (lock_) { IOLockFree(lock_); lock_ = nullptr; }
    rootAllocated_ = false;
}

bool NvRm::ready() const {
    return gsp_ && gsp_->state() == kSnvgGspRunning && rootAllocated_;
}

IOReturn NvRm::allocRootObjects() {
    if (!gsp_ || gsp_->state() != kSnvgGspRunning) return kIOReturnNotReady;
    RM_LOG("allocRootObjects : RPC GSP_RM_ALLOC non implémenté");
    return kIOReturnUnsupported;
}

IOReturn NvRm::vaspaceCreate(uint32_t *outHandle) {
    if (!outHandle) return kIOReturnBadArgument;
    if (!ready()) return kIOReturnNotReady;
    return kIOReturnUnsupported;
}

IOReturn NvRm::vaspaceDestroy(uint32_t) {
    if (!ready()) return kIOReturnNotReady;
    return kIOReturnUnsupported;
}

IOReturn NvRm::vmMap(uint32_t, const uint64_t *pages, uint64_t pageCount, uint64_t va, bool) {
    if (!pages || !pageCount || (va & 0xFFF)) return kIOReturnBadArgument;
    if (!ready()) return kIOReturnNotReady;
    return kIOReturnUnsupported;
}

IOReturn NvRm::vmUnmap(uint32_t, uint64_t va, uint64_t range) {
    if ((va & 0xFFF) || (range & 0xFFF) || !range) return kIOReturnBadArgument;
    if (!ready()) return kIOReturnNotReady;
    return kIOReturnUnsupported;
}

IOReturn NvRm::channelCreate(uint32_t, SnvgEngine engine, uint32_t *outChannel, uint32_t *outClass) {
    if (!outChannel || !outClass) return kIOReturnBadArgument;
    if (engine < kSnvgEngineGraphics || engine > kSnvgEngineCopy) return kIOReturnBadArgument;
    if (!ready()) return kIOReturnNotReady;
    return kIOReturnUnsupported;
}

IOReturn NvRm::channelDestroy(uint32_t) {
    if (!ready()) return kIOReturnNotReady;
    return kIOReturnUnsupported;
}

IOReturn NvRm::submit(uint32_t, const SnvgPush *push, uint32_t count, uint64_t *outSeqno) {
    if (!push || !count || count > SNVG_EXEC_MAX_PUSH || !outSeqno) return kIOReturnBadArgument;
    for (uint32_t i = 0; i < count; i++) {
        if (!push[i].length || (push[i].length & 3) || (push[i].va & 3)) return kIOReturnBadArgument;
    }
    if (!ready()) return kIOReturnNotReady;
    return kIOReturnUnsupported;
}

IOReturn NvRm::wait(uint32_t, uint64_t, uint64_t) {
    if (!ready()) return kIOReturnNotReady;
    return kIOReturnUnsupported;
}

uint64_t NvRm::completedSeqno(uint32_t) const {
    return 0;
}
