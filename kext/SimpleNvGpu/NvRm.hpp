// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — couche « RM » : modèle objet du Resource Manager NVIDIA, piloté
// par RPC vers GSP-RM.
//
// Avec GSP, le kernel ne programme plus directement les moteurs : il demande à
// GSP-RM d'allouer des objets (client, device, subdevice, espace d'adressage,
// canal GPFIFO, objets de classe 3D/compute/copy) via les RPC GSP_RM_ALLOC,
// GSP_RM_CONTROL et GSP_RM_FREE [MEM : noms dans open-gpu-kernel-modules,
// src/nvidia/inc/kernel/gpu/gsp/ et src/nvidia/generated/g_rpc-structures.h].
//
// ÉTAT : interface complète, implémentation stub. Chaque fonction renvoie
// kIOReturnNotReady tant que GSP n'est pas démarré. NvGsp::boot() est lui-même
// un stub, donc ce code ne fait aujourd'hui que valider les arguments.
//
// Les numéros de classe sont ceux des headers publics NVIDIA (src/common/sdk/
// nvidia/inc/class/clXXXX.h). Seuls ceux dont je suis raisonnablement sûr ont
// une valeur ; les autres valent 0 et sont marqués [UNK].
#pragma once

#include <IOKit/IOTypes.h>
#include <IOKit/IOLocks.h>
#include <stdint.h>
#include "SimpleNvShared.h"

class NvGsp;

namespace nvclass {
constexpr uint32_t NV01_ROOT           = 0x00000000; // cl0000.h [MEM]
constexpr uint32_t NV01_DEVICE_0       = 0x00000080; // cl0080.h [MEM]
constexpr uint32_t NV20_SUBDEVICE_0    = 0x00002080; // cl2080.h [MEM]
constexpr uint32_t FERMI_VASPACE_A     = 0x000090F1; // cl90f1.h [MEM]
constexpr uint32_t VOLTA_USERMODE_A    = 0x0000C361; // clc361.h [MEM] doorbell usermode
// Classes Blackwell (3D, compute, copy, GPFIFO) : [UNK]. À relever dans
// src/common/sdk/nvidia/inc/class/ (fichiers clcXXX.h les plus récents) et dans
// la table des classes GB20x de nouveau ou de NVK (src/nouveau/headers/).
constexpr uint32_t BLACKWELL_CHANNEL_GPFIFO = 0; // [UNK]
constexpr uint32_t BLACKWELL_3D             = 0; // [UNK]
constexpr uint32_t BLACKWELL_COMPUTE        = 0; // [UNK]
constexpr uint32_t BLACKWELL_DMA_COPY       = 0; // [UNK]
} // namespace nvclass

class NvRm {
public:
    bool init(NvGsp *gsp);
    void destroy();

    bool ready() const;   // GSP en marche ET objets racine alloués

    // Objets racine (une fois par GPU) : root client -> device -> subdevice.
    IOReturn allocRootObjects();

    // Espace d'adressage GPU par client userspace (modèle VM_BIND).
    IOReturn vaspaceCreate(uint32_t *outHandle);
    IOReturn vaspaceDestroy(uint32_t handle);
    IOReturn vmMap(uint32_t vaspace, const uint64_t *pages, uint64_t pageCount,
                   uint64_t va, bool sysmem);
    IOReturn vmUnmap(uint32_t vaspace, uint64_t va, uint64_t range);

    // Canaux GPFIFO + objet de classe moteur.
    IOReturn channelCreate(uint32_t vaspace, SnvgEngine engine, uint32_t *outChannel, uint32_t *outClass);
    IOReturn channelDestroy(uint32_t channel);
    IOReturn submit(uint32_t channel, const SnvgPush *push, uint32_t count, uint64_t *outSeqno);
    IOReturn wait(uint32_t channel, uint64_t seqno, uint64_t timeoutNs);
    uint64_t completedSeqno(uint32_t channel) const;

private:
    NvGsp  *gsp_ = nullptr;
    IOLock *lock_ = nullptr;
    bool    rootAllocated_ = false;
};
