// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — accès MMIO BAR0 avec garde-fous.
#pragma once

#include <IOKit/IOLib.h>
#include <stdint.h>
#include "NvRegs.hpp"

class NvMmio {
public:
    void attach(volatile uint32_t *base, uint64_t length, bool writesAllowed) {
        base_ = base;
        len_ = length;
        writes_ = writesAllowed;
    }
    void detach() { base_ = nullptr; len_ = 0; writes_ = false; }

    bool     valid() const { return base_ != nullptr; }
    uint64_t length() const { return len_; }
    bool     inRange(uint32_t off) const { return base_ && !(off & 3) && (uint64_t)off + 4 <= len_; }

    uint32_t rd32(uint32_t off) const {
        if (!inRange(off)) return nvreg::READ_DEAD;
        return base_[off / 4]; // x86_64 et GPU en little-endian.
    }

    // Toute écriture est refusée sans -snvgwrite, et chaque écriture est loguée.
    bool wr32(uint32_t off, uint32_t val) {
        if (!writes_) {
            IOLog("SimpleNvGpu: wr32(0x%06x, 0x%08x) REFUSÉ (pas de -snvgwrite)\n", off, val);
            return false;
        }
        if (!inRange(off)) return false;
        IOLog("SimpleNvGpu: wr32(0x%06x) <- 0x%08x\n", off, val);
        base_[off / 4] = val;
        return true;
    }

    // Attend (cond(rd32(off)) == true) avec timeout. Pas de sommeil : appel
    // depuis un contexte non-interruption uniquement.
    template <typename Cond>
    bool poll(uint32_t off, Cond cond, uint32_t timeoutUs, uint32_t *last = nullptr) const {
        uint32_t v = 0;
        for (uint32_t t = 0; t <= timeoutUs; t += 10) {
            v = rd32(off);
            if (cond(v)) { if (last) *last = v; return true; }
            IODelay(10);
        }
        if (last) *last = v;
        return false;
    }

private:
    volatile uint32_t *base_ = nullptr;
    uint64_t len_ = 0;
    bool writes_ = false;
};
