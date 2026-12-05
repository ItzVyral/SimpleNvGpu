// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
#include "NvMemory.hpp"

#include <IOKit/IOLib.h>
#include <string.h>

// ---------------------------------------------------------------------------
// NvDmaBuffer
// ---------------------------------------------------------------------------

IOReturn NvDmaBuffer::alloc(uint64_t bytes, bool physicallyContiguous) {
    if (bmd) return kIOReturnBusy;
    if (bytes == 0) return kIOReturnBadArgument;

    size = (bytes + kNvPageSize - 1) & ~(kNvPageSize - 1);
    contiguous = physicallyContiguous;

    // Masque : bits d'adresse autorisés ET alignement page (bits bas à 0).
    mach_vm_address_t mask = ((1ULL << kNvDmaAddressBits) - 1) & ~(kNvPageSize - 1);
    IOOptionBits opts = kIODirectionInOut;
    if (physicallyContiguous) opts |= kIOMemoryPhysicallyContiguous;

    bmd = IOBufferMemoryDescriptor::inTaskWithPhysicalMask(kernel_task, opts, size, mask);
    if (!bmd) { size = 0; return kIOReturnNoMemory; }

    IOReturn ret = bmd->prepare();
    if (ret != kIOReturnSuccess) { bmd->release(); bmd = nullptr; size = 0; return ret; }

    cpu = bmd->getBytesNoCopy();
    bzero(cpu, size);

    dma = IODMACommand::withSpecification(kIODMACommandOutputHost64,
                                          kNvDmaAddressBits,
                                          0,                      // pas de taille max de segment
                                          IODMACommand::kMapped,  // passe par l'IOMMU s'il existe
                                          0,                      // pas de taille max de transfert
                                          1);                     // alignement
    if (!dma) { free(); return kIOReturnNoMemory; }

    ret = dma->setMemoryDescriptor(bmd, true /* autoPrepare */);
    if (ret != kIOReturnSuccess) { free(); return ret; }

    // Adresse du premier segment (utile pour les buffers contigus).
    UInt64 offset = 0;
    IODMACommand::Segment64 seg;
    UInt32 n = 1;
    ret = dma->gen64IOVMSegments(&offset, &seg, &n);
    if (ret != kIOReturnSuccess || n == 0) { free(); return ret ? ret : kIOReturnError; }
    iova = seg.fIOVMAddr;
    if (physicallyContiguous && seg.fLength < size) {
        IOLog("SimpleNvGpu: buffer contigu fragmenté (%llu < %llu)\n",
              (unsigned long long)seg.fLength, (unsigned long long)size);
        free();
        return kIOReturnNoResources;
    }
    return kIOReturnSuccess;
}

void NvDmaBuffer::free() {
    if (dma) {
        dma->clearMemoryDescriptor(true /* autoComplete */);
        dma->release();
        dma = nullptr;
    }
    if (bmd) {
        bmd->complete();
        bmd->release();
        bmd = nullptr;
    }
    cpu = nullptr;
    size = 0;
    iova = 0;
}

IOReturn NvDmaBuffer::pageList(uint64_t *out, uint64_t maxPages, uint64_t *count) const {
    if (!dma || !out || !count) return kIOReturnNotReady;
    if (pageCount() > maxPages) return kIOReturnOverrun;

    uint64_t pages = 0;
    UInt64 offset = 0;
    while (offset < size) {
        IODMACommand::Segment64 segs[32];
        UInt32 n = 32;
        IOReturn ret = dma->gen64IOVMSegments(&offset, segs, &n);
        if (ret != kIOReturnSuccess) return ret;
        if (n == 0) break;
        for (UInt32 i = 0; i < n; i++) {
            for (uint64_t p = 0; p < segs[i].fLength; p += kNvPageSize) {
                if (pages >= maxPages) return kIOReturnOverrun;
                out[pages++] = segs[i].fIOVMAddr + p;
            }
        }
    }
    *count = pages;
    return pages == pageCount() ? kIOReturnSuccess : kIOReturnUnderrun;
}

// ---------------------------------------------------------------------------
// NvVramHeap : liste de plages libres triées, first-fit.
// ---------------------------------------------------------------------------

bool NvVramHeap::init(uint64_t base, uint64_t size) {
    lock_ = IOLockAlloc();
    if (!lock_) return false;
    count_ = 0;
    if (size) free_[count_++] = {base, size};
    return true;
}

void NvVramHeap::destroy() {
    if (lock_) { IOLockFree(lock_); lock_ = nullptr; }
    count_ = 0;
}

bool NvVramHeap::allocate(uint64_t size, uint64_t align, uint64_t *outOffset) {
    if (!lock_ || size == 0 || (align & (align - 1))) return false;
    if (align == 0) align = 1;
    IOLockLock(lock_);
    for (unsigned i = 0; i < count_; i++) {
        Range &r = free_[i];
        uint64_t start = (r.start + align - 1) & ~(align - 1);
        uint64_t pad = start - r.start;
        if (pad > r.size || r.size - pad < size) continue;

        Range tail = {start + size, r.size - pad - size};
        if (pad) {
            r.size = pad;                       // la tête reste libre
            if (tail.size) {
                if (count_ >= kMaxRanges) { r.size = pad + size + tail.size; continue; }
                insertSorted(tail);
            }
        } else {
            r = tail;
            if (r.size == 0) {
                memmove(&free_[i], &free_[i + 1], (count_ - i - 1) * sizeof(Range));
                count_--;
            }
        }
        *outOffset = start;
        IOLockUnlock(lock_);
        return true;
    }
    IOLockUnlock(lock_);
    return false;
}

void NvVramHeap::release(uint64_t offset, uint64_t size) {
    if (!lock_ || size == 0) return;
    IOLockLock(lock_);
    if (count_ < kMaxRanges) {
        insertSorted({offset, size});
        coalesce();
    } else {
        IOLog("SimpleNvGpu: NvVramHeap plein, fuite de 0x%llx octets\n", (unsigned long long)size);
    }
    IOLockUnlock(lock_);
}

uint64_t NvVramHeap::freeBytes() const {
    uint64_t total = 0;
    for (unsigned i = 0; i < count_; i++) total += free_[i].size;
    return total;
}

void NvVramHeap::insertSorted(Range r) {
    unsigned i = 0;
    while (i < count_ && free_[i].start < r.start) i++;
    memmove(&free_[i + 1], &free_[i], (count_ - i) * sizeof(Range));
    free_[i] = r;
    count_++;
}

void NvVramHeap::coalesce() {
    unsigned w = 0;
    for (unsigned i = 0; i < count_; i++) {
        if (w > 0 && free_[w - 1].start + free_[w - 1].size == free_[i].start) {
            free_[w - 1].size += free_[i].size;
        } else {
            free_[w++] = free_[i];
        }
    }
    count_ = w;
}
