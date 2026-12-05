// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — GSP (GPU System Processor).
//
// Ce qui est IMPLÉMENTÉ (sans aucune écriture GPU) :
//   - réception des fichiers firmware poussés par userspace (snvgctl) ;
//   - analyse de l'ELF GSP-RM, liste des sections ;
//   - copie de la section image dans un buffer DMA ;
//   - construction de la table « radix3 » (3 niveaux de pages de 4 Kio, entrées 64 bits)
//     décrivant l'image pour GSP. Disposition reprise de nouveau r535 [MEM] : TODO(vérifier) ;
//   - lecture des mailboxes des falcons GSP et SEC2 (diagnostic).
//
// Ce qui est un STUB (renvoie kIOReturnUnsupported) :
//   - lecture/parsing du VBIOS (BIT, FWSEC) ;
//   - WPR meta, arguments libos, files de messages cmdq/statq ;
//   - séquence de boot Blackwell (FSP/FMC ou booter : à déterminer) ;
//   - RPC GSP (SET_SYSTEM_INFO, SET_REGISTRY, INIT_DONE).
// Toutes ces structures ont un format défini par NVIDIA dans open-gpu-kernel-modules.
// Elles ne seront écrites qu'une fois recopiées depuis la source, pas de mémoire.
#pragma once

#include <IOKit/IOBufferMemoryDescriptor.h>
#include "NvMemory.hpp"
#include "NvMmio.hpp"
#include "SimpleNvShared.h"

class NvGsp {
public:
    bool init(NvMmio *mmio, uint32_t chipset, bool verbose);
    void destroy();

    // Copie `length` octets depuis `src` (mémoire userspace, déjà préparée).
    IOReturn setFirmware(uint32_t kind, IOMemoryDescriptor *src, uint64_t length);
    uint32_t loadedMask() const;

    IOReturn prepare();          // logiciel uniquement
    IOReturn boot();             // TODO : séquence matérielle
    void     logFalconState() const;

    SnvgGspState state() const { return state_; }
    uint64_t     radix3Root() const { return radix3Root_; }

private:
    static constexpr uint64_t kMaxFirmwareBytes = 256ULL << 20;

    NvMmio      *mmio_ = nullptr;
    uint32_t     chipset_ = 0;
    bool         verbose_ = false;
    SnvgGspState state_ = kSnvgGspNone;

    IOBufferMemoryDescriptor *fw_[kSnvgFwKindCount] = {};
    uint64_t                  fwLen_[kSnvgFwKindCount] = {};

    NvDmaBuffer fwImage_;   // section image GSP-RM, visible par le GPU
    NvDmaBuffer radix3_;    // niveaux 0, 1 et 2 de la table
    uint64_t    radix3Root_ = 0;

    IOReturn buildRadix3();
    void     releasePrepared();
};
