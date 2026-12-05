// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.
// SimpleNvGpu — IOUserClient (snvgctl, snvgd, et le backend NVK « snvg »).
//
// macOS 26 : IOUserClient2022 (dispatch table avec vérification des tailles,
// verrouillage par défaut, donc les appels d'un même client sont sérialisés).
// TODO(vérifier) : signatures exactes dans Kernel.framework/Headers/IOKit/IOUserClient.h
// du SDK 26. Repli : hériter d'IOUserClient avec l'ancien externalMethod à 5 arguments.
//
// Chaque client possède ses BO (buffer objects), son espace d'adressage GPU et ses
// canaux. Tout est libéré à la fermeture du client (ou si le processus meurt).
#pragma once

#include <IOKit/IOUserClient.h>
#include "NvMemory.hpp"
#include "SimpleNvShared.h"

class SimpleNvGpu;

class SimpleNvUserClient : public IOUserClient2022 {
    OSDeclareDefaultStructors(SimpleNvUserClient);

public:
    bool     initWithTask(task_t owningTask, void *securityID, UInt32 type,
                          OSDictionary *properties) override;
    bool     start(IOService *provider) override;
    void     stop(IOService *provider) override;
    void     free() override;
    IOReturn clientClose() override;
    IOReturn externalMethod(uint32_t selector, IOExternalMethodArgumentsOpaque *args) override;
    IOReturn clientMemoryForType(UInt32 type, IOOptionBits *options, IOMemoryDescriptor **memory) override;

private:
    static constexpr uint32_t kMaxBos      = 4096;
    static constexpr uint32_t kMaxChannels = 16;
    static constexpr uint64_t kMaxClientBytes = 4ULL << 30;   // 4 Gio de mémoire système par client

    struct BoSlot {
        NvDmaBuffer buf;
        uint32_t    domain = 0;
        bool        used = false;
    };

    SimpleNvGpu *gpu_       = nullptr;
    BoSlot      *bos_       = nullptr;   // index = handle - 1
    uint64_t     bytesUsed_ = 0;
    uint32_t     vaspace_   = 0;         // 0 = pas encore créé
    uint32_t     channels_[kMaxChannels] = {};

    void     releaseAll();
    BoSlot  *slotFor(uint32_t handle);
    bool     ownsChannel(uint32_t ch) const;

    IOReturn boCreate(const SnvgBoCreateIn *in, SnvgBoCreateOut *out);
    IOReturn boDestroy(uint32_t handle);
    IOReturn vmBind(const SnvgVmBindIn *in);
    IOReturn channelCreate(const SnvgChannelCreateIn *in, SnvgChannelCreateOut *out);
    IOReturn channelDestroy(uint32_t ch);
    IOReturn exec(const SnvgExecIn *in, uint64_t *seqno);
    IOReturn syncWait(uint32_t ch, uint64_t seqno, uint64_t timeoutNs);

    static IOReturn sGetInfo(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sUploadFirmware(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sGspPrepare(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sGspBoot(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sReadReg(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sBoCreate(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sBoDestroy(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sVmBind(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sChannelCreate(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sChannelDestroy(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sExec(OSObject *, void *, IOExternalMethodArguments *);
    static IOReturn sSyncWait(OSObject *, void *, IOExternalMethodArguments *);

    static const IOExternalMethodDispatch2022 sMethods[kSnvgMethodCount];
};
