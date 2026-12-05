// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.
#include "SimpleNvUserClient.hpp"
#include "SimpleNvGpu.hpp"

#define UC_LOG(fmt, ...) IOLog("SimpleNvGpu[uc]: " fmt "\n", ##__VA_ARGS__)

OSDefineMetaClassAndStructors(SimpleNvUserClient, IOUserClient);

// Champs : function, checkScalarInputCount, checkStructureInputSize,
//          checkScalarOutputCount, checkStructureOutputSize
const IOExternalMethodDispatch SimpleNvUserClient::sMethods[kSnvgMethodCount] = {
    /* 0  GetInfo        */ { &sGetInfo,        0, 0,                           0, sizeof(SnvgInfo) },
    /* 1  UploadFirmware */ { &sUploadFirmware, 1, kIOUCVariableStructureSize,  0, 0 },
    /* 2  GspPrepare     */ { &sGspPrepare,     0, 0,                           0, 0 },
    /* 3  GspBoot        */ { &sGspBoot,        0, 0,                           0, 0 },
    /* 4  ReadReg        */ { &sReadReg,        1, 0,                           1, 0 },
    /* 5  BoCreate       */ { &sBoCreate,       0, sizeof(SnvgBoCreateIn),      0, sizeof(SnvgBoCreateOut) },
    /* 6  BoDestroy      */ { &sBoDestroy,      1, 0,                           0, 0 },
    /* 7  VmBind         */ { &sVmBind,         0, sizeof(SnvgVmBindIn),        0, 0 },
    /* 8  ChannelCreate  */ { &sChannelCreate,  0, sizeof(SnvgChannelCreateIn), 0, sizeof(SnvgChannelCreateOut) },
    /* 9  ChannelDestroy */ { &sChannelDestroy, 1, 0,                           0, 0 },
    /* 10 Exec           */ { &sExec,           0, sizeof(SnvgExecIn),          1, 0 },
    /* 11 SyncWait       */ { &sSyncWait,       3, 0,                           0, 0 },
};

// ---------------------------------------------------------------------------
// Cycle de vie
// ---------------------------------------------------------------------------

bool SimpleNvUserClient::initWithTask(task_t owningTask, void *securityID, UInt32 type,
                                      OSDictionary *properties) {
    // Root uniquement. TODO(phase 4+) : un client non-root restreint (BO + exec)
    // pour que les applications Metal n'aient pas à tourner en root.
    if (clientHasPrivilege(securityID, kIOClientPrivilegeAdministrator) != kIOReturnSuccess) {
        UC_LOG("client refusé (root requis)");
        return false;
    }
    if (!IOUserClient::initWithTask(owningTask, securityID, type, properties)) return false;

    lock_ = IOLockAlloc();
    bos_ = new BoSlot[kMaxBos];
    return lock_ != nullptr && bos_ != nullptr;
}

bool SimpleNvUserClient::start(IOService *provider) {
    gpu_ = OSDynamicCast(SimpleNvGpu, provider);
    if (!gpu_) return false;
    return IOUserClient::start(provider);
}

void SimpleNvUserClient::stop(IOService *provider) {
    if (lock_) IOLockLock(lock_);
    releaseAll();
    gpu_ = nullptr;
    if (lock_) IOLockUnlock(lock_);
    IOUserClient::stop(provider);
}

void SimpleNvUserClient::free() {
    releaseAll();
    if (bos_) { delete[] bos_; bos_ = nullptr; }
    if (lock_) { IOLockFree(lock_); lock_ = nullptr; }
    IOUserClient::free();
}

IOReturn SimpleNvUserClient::clientClose() {
    IOLockLock(lock_);
    releaseAll();
    IOLockUnlock(lock_);
    terminate();
    return kIOReturnSuccess;
}

void SimpleNvUserClient::releaseAll() {
    if (gpu_) {
        gpu_->lockGpu();
        for (uint32_t i = 0; i < kMaxChannels; i++) {
            if (channels_[i]) { gpu_->rm()->channelDestroy(channels_[i]); channels_[i] = 0; }
        }
        if (vaspace_) { gpu_->rm()->vaspaceDestroy(vaspace_); vaspace_ = 0; }
        gpu_->unlockGpu();
    }
    if (bos_) {
        for (uint32_t i = 0; i < kMaxBos; i++) {
            if (bos_[i].used) { bos_[i].buf.free(); bos_[i].used = false; }
        }
    }
    bytesUsed_ = 0;
}

IOReturn SimpleNvUserClient::externalMethod(uint32_t selector, IOExternalMethodArguments *args,
                                           IOExternalMethodDispatch *, OSObject *, void *) {
    if (selector >= kSnvgMethodCount) return kIOReturnUnsupported;
    // IOUserClient::externalMethod vérifie les tailles déclarées dans sMethods
    // puis appelle la fonction avec target = this.
    IOLockLock(lock_);
    IOReturn r = IOUserClient::externalMethod(selector, args,
                                              const_cast<IOExternalMethodDispatch *>(&sMethods[selector]),
                                              this, nullptr);
    IOLockUnlock(lock_);
    return r;
}

// Mapping d'un BO dans le processus : memoryType = handle.
IOReturn SimpleNvUserClient::clientMemoryForType(UInt32 type, IOOptionBits *options, IOMemoryDescriptor **memory) {
    if (!memory) return kIOReturnBadArgument;
    IOLockLock(lock_);
    IOReturn r = kIOReturnSuccess;
    BoSlot *s = slotFor(type);
    if (!s) {
        r = kIOReturnBadArgument;
    } else if (s->domain != kSnvgBoDomainSysmem) {
        r = kIOReturnUnsupported;
    } else {
        s->buf.bmd->retain();   // l'appelant (IOUserClient::mapClientMemory64) libère
        *memory = s->buf.bmd;
    }
    IOLockUnlock(lock_);
    (void)options;              // cache par défaut : mémoire système cohérente sur x86
    return r;
}

// ---------------------------------------------------------------------------
// BO, VM, canaux
// ---------------------------------------------------------------------------

SimpleNvUserClient::BoSlot *SimpleNvUserClient::slotFor(uint32_t handle) {
    if (!bos_ || handle == 0 || handle > kMaxBos) return nullptr;
    BoSlot *s = &bos_[handle - 1];
    return s->used ? s : nullptr;
}

bool SimpleNvUserClient::ownsChannel(uint32_t ch) const {
    if (!ch) return false;
    for (uint32_t i = 0; i < kMaxChannels; i++) if (channels_[i] == ch) return true;
    return false;
}

IOReturn SimpleNvUserClient::boCreate(const SnvgBoCreateIn *in, SnvgBoCreateOut *out) {
    if (!in->size || in->flags) return kIOReturnBadArgument;
    if (in->domain == kSnvgBoDomainVram) return kIOReturnUnsupported;   // TODO : VRAM via GSP + BAR1
    if (in->domain != kSnvgBoDomainSysmem) return kIOReturnBadArgument;

    uint64_t size = (in->size + kNvPageSize - 1) & ~(kNvPageSize - 1);
    if (size > kMaxClientBytes - bytesUsed_) return kIOReturnNoResources;

    for (uint32_t i = 0; i < kMaxBos; i++) {
        if (bos_[i].used) continue;
        IOReturn r = bos_[i].buf.alloc(size, false);
        if (r != kIOReturnSuccess) return r;
        bos_[i].used = true;
        bos_[i].domain = in->domain;
        bytesUsed_ += size;
        out->handle = i + 1;
        out->reserved = 0;
        out->size = size;
        out->dmaAddr = bos_[i].buf.iova;
        return kIOReturnSuccess;
    }
    return kIOReturnNoSpace;
}

IOReturn SimpleNvUserClient::boDestroy(uint32_t handle) {
    BoSlot *s = slotFor(handle);
    if (!s) return kIOReturnBadArgument;
    // TODO : refuser (ou différer) si le BO est encore mappé dans la VM GPU ou
    // référencé par un exec non terminé. Aujourd'hui aucun exec n'aboutit.
    bytesUsed_ -= s->buf.size;
    s->buf.free();
    s->used = false;
    return kIOReturnSuccess;
}

IOReturn SimpleNvUserClient::vmBind(const SnvgVmBindIn *in) {
    if (in->count == 0 || in->count > SNVG_VM_BIND_MAX_OPS) return kIOReturnBadArgument;
    gpu_->lockGpu();
    IOReturn r = kIOReturnSuccess;
    if (!vaspace_) r = gpu_->rm()->vaspaceCreate(&vaspace_);
    for (uint32_t i = 0; r == kIOReturnSuccess && i < in->count; i++) {
        const SnvgVmBindOp &op = in->ops[i];
        if (op.op == kSnvgVmUnmap) {
            r = gpu_->rm()->vmUnmap(vaspace_, op.va, op.range);
            continue;
        }
        if (op.op != kSnvgVmMap) { r = kIOReturnBadArgument; break; }
        BoSlot *s = slotFor(op.handle);
        if (!s || (op.boOffset & 0xFFF) || (op.range & 0xFFF) || !op.range ||
            op.boOffset > s->buf.size || op.range > s->buf.size - op.boOffset) {
            r = kIOReturnBadArgument;
            break;
        }
        uint64_t n = s->buf.pageCount();
        uint64_t *pages = static_cast<uint64_t *>(IOMalloc(n * sizeof(uint64_t)));
        if (!pages) { r = kIOReturnNoMemory; break; }
        uint64_t got = 0;
        r = s->buf.pageList(pages, n, &got);
        if (r == kIOReturnSuccess) {
            r = gpu_->rm()->vmMap(vaspace_, pages + op.boOffset / kNvPageSize,
                                  op.range / kNvPageSize, op.va, s->domain == kSnvgBoDomainSysmem);
        }
        IOFree(pages, n * sizeof(uint64_t));
    }
    gpu_->unlockGpu();
    return r;
}

IOReturn SimpleNvUserClient::channelCreate(const SnvgChannelCreateIn *in, SnvgChannelCreateOut *out) {
    uint32_t slot = kMaxChannels;
    for (uint32_t i = 0; i < kMaxChannels; i++) if (!channels_[i]) { slot = i; break; }
    if (slot == kMaxChannels) return kIOReturnNoSpace;

    gpu_->lockGpu();
    IOReturn r = kIOReturnSuccess;
    if (!vaspace_) r = gpu_->rm()->vaspaceCreate(&vaspace_);
    if (r == kIOReturnSuccess)
        r = gpu_->rm()->channelCreate(vaspace_, (SnvgEngine)in->engine, &out->channel, &out->hwClass);
    gpu_->unlockGpu();
    if (r == kIOReturnSuccess) channels_[slot] = out->channel;
    return r;
}

IOReturn SimpleNvUserClient::channelDestroy(uint32_t ch) {
    if (!ownsChannel(ch)) return kIOReturnBadArgument;
    gpu_->lockGpu();
    IOReturn r = gpu_->rm()->channelDestroy(ch);
    gpu_->unlockGpu();
    for (uint32_t i = 0; i < kMaxChannels; i++) if (channels_[i] == ch) channels_[i] = 0;
    return r;
}

IOReturn SimpleNvUserClient::exec(const SnvgExecIn *in, uint64_t *seqno) {
    if (!ownsChannel(in->channel)) return kIOReturnBadArgument;
    if (in->waitChannel && !ownsChannel(in->waitChannel)) return kIOReturnBadArgument;
    gpu_->lockGpu();
    IOReturn r = kIOReturnSuccess;
    // Attente CPU simple. TODO : attente GPU (semaphore acquire dans le pushbuffer).
    if (in->waitChannel && gpu_->rm()->completedSeqno(in->waitChannel) < in->waitSeqno) {
        gpu_->unlockGpu();
        r = syncWait(in->waitChannel, in->waitSeqno, 5ULL * 1000 * 1000 * 1000);
        gpu_->lockGpu();
    }
    if (r == kIOReturnSuccess) r = gpu_->rm()->submit(in->channel, in->push, in->pushCount, seqno);
    gpu_->unlockGpu();
    return r;
}

IOReturn SimpleNvUserClient::syncWait(uint32_t ch, uint64_t seqno, uint64_t timeoutNs) {
    if (!ownsChannel(ch)) return kIOReturnBadArgument;
    // TODO : NvRm::wait doit dormir hors du lock GPU (réveil par IRQ).
    return gpu_->rm()->wait(ch, seqno, timeoutNs);
}

// ---------------------------------------------------------------------------
// Trampolines
// ---------------------------------------------------------------------------

#define SELF(t) auto *self = static_cast<SimpleNvUserClient *>(t); \
                if (!self->gpu_) return kIOReturnNotAttached

IOReturn SimpleNvUserClient::sGetInfo(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    if (!a->structureOutput || a->structureOutputSize < sizeof(SnvgInfo)) return kIOReturnBadArgument;
    self->gpu_->fillInfo(static_cast<SnvgInfo *>(a->structureOutput));
    return kIOReturnSuccess;
}

IOReturn SimpleNvUserClient::sUploadFirmware(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    uint32_t kind = (uint32_t)a->scalarInput[0];
    // > 4 Kio : IOKit fournit un descripteur (structureInputDescriptor) ; sinon en ligne.
    if (IOMemoryDescriptor *md = a->structureInputDescriptor) {
        IOReturn r = md->prepare(kIODirectionOut);
        if (r != kIOReturnSuccess) return r;
        r = self->gpu_->uploadFirmware(kind, md, md->getLength());
        md->complete(kIODirectionOut);
        return r;
    }
    if (!a->structureInput || !a->structureInputSize) return kIOReturnBadArgument;
    IOMemoryDescriptor *inl = IOMemoryDescriptor::withAddress(
        const_cast<void *>(a->structureInput), a->structureInputSize, kIODirectionOut);
    if (!inl) return kIOReturnNoMemory;
    IOReturn r = self->gpu_->uploadFirmware(kind, inl, a->structureInputSize);
    inl->release();
    return r;
}

IOReturn SimpleNvUserClient::sGspPrepare(OSObject *t, void *, IOExternalMethodArguments *) {
    SELF(t);
    return self->gpu_->gspPrepare();
}

IOReturn SimpleNvUserClient::sGspBoot(OSObject *t, void *, IOExternalMethodArguments *) {
    SELF(t);
    return self->gpu_->gspBoot();
}

IOReturn SimpleNvUserClient::sReadReg(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    uint32_t v = 0;
    IOReturn r = self->gpu_->readRegister((uint32_t)a->scalarInput[0], &v);
    if (r == kIOReturnSuccess) a->scalarOutput[0] = v;
    return r;
}

IOReturn SimpleNvUserClient::sBoCreate(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    return self->boCreate(static_cast<const SnvgBoCreateIn *>(a->structureInput),
                          static_cast<SnvgBoCreateOut *>(a->structureOutput));
}

IOReturn SimpleNvUserClient::sBoDestroy(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    return self->boDestroy((uint32_t)a->scalarInput[0]);
}

IOReturn SimpleNvUserClient::sVmBind(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    return self->vmBind(static_cast<const SnvgVmBindIn *>(a->structureInput));
}

IOReturn SimpleNvUserClient::sChannelCreate(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    return self->channelCreate(static_cast<const SnvgChannelCreateIn *>(a->structureInput),
                               static_cast<SnvgChannelCreateOut *>(a->structureOutput));
}

IOReturn SimpleNvUserClient::sChannelDestroy(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    return self->channelDestroy((uint32_t)a->scalarInput[0]);
}

IOReturn SimpleNvUserClient::sExec(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    uint64_t seq = 0;
    IOReturn r = self->exec(static_cast<const SnvgExecIn *>(a->structureInput), &seq);
    if (r == kIOReturnSuccess) a->scalarOutput[0] = seq;
    return r;
}

IOReturn SimpleNvUserClient::sSyncWait(OSObject *t, void *, IOExternalMethodArguments *a) {
    SELF(t);
    return self->syncWait((uint32_t)a->scalarInput[0], a->scalarInput[1], a->scalarInput[2]);
}
