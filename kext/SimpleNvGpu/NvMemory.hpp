// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — gestion mémoire.
//
//  - NvDmaBuffer : mémoire système visible par le GPU (IOBufferMemoryDescriptor
//    + IODMACommand). Les API IOKit utilisées sont publiques.
//  - NvVramHeap  : allocateur de plages pour la VRAM. Purement logiciel : il ne
//    sait rien de la VRAM réellement libre tant que GSP n'a pas fourni sa carte
//    mémoire (TODO phase 2).
#pragma once

#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IODMACommand.h>
#include <IOKit/IOLocks.h>
#include <stdint.h>

// Largeur d'adressage DMA du GPU vers la mémoire système.
// TODO(vérifier) : valeur exacte pour Blackwell (open-gpu : gpuGetPhysAddrWidth_HAL).
// 47 bits est une valeur prudente : la mémoire allouée reste sous 128 To.
constexpr unsigned kNvDmaAddressBits = 47;
constexpr uint64_t kNvPageSize       = 4096;

struct NvDmaBuffer {
    IOBufferMemoryDescriptor *bmd = nullptr;
    IODMACommand             *dma = nullptr;
    void                     *cpu = nullptr;  // adresse kernel
    uint64_t                  size = 0;
    uint64_t                  iova = 0;       // adresse vue par le GPU (si contiguë)
    bool                      contiguous = false;

    // Alloue et prépare pour le DMA. contiguous=true -> un seul segment.
    IOReturn alloc(uint64_t bytes, bool physicallyContiguous);
    void     free();

    // Remplit out[] avec l'adresse DMA de chaque page de 4 Kio (dans l'ordre).
    // *count reçoit le nombre de pages écrites. Échoue si maxPages est trop petit.
    IOReturn pageList(uint64_t *out, uint64_t maxPages, uint64_t *count) const;

    uint64_t pageCount() const { return (size + kNvPageSize - 1) / kNvPageSize; }
};

class NvVramHeap {
public:
    bool init(uint64_t base, uint64_t size);
    void destroy();

    // Alloue `size` octets alignés sur `align` (puissance de 2). Renvoie false si plein.
    bool allocate(uint64_t size, uint64_t align, uint64_t *outOffset);
    void release(uint64_t offset, uint64_t size);

    uint64_t freeBytes() const;

private:
    struct Range { uint64_t start; uint64_t size; };
    static constexpr unsigned kMaxRanges = 256;

    IOLock  *lock_ = nullptr;
    Range    free_[kMaxRanges];
    unsigned count_ = 0;

    void insertSorted(Range r);
    void coalesce();
};
