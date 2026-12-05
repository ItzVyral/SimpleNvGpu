// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — lecteur ELF64 minimal (format standard System V, rien de spécifique à NVIDIA).
// Sert à lire l'image GSP-RM, distribuée sous forme d'ELF avec des sections
// nommées. Les noms de section NVIDIA sont dans NvGsp.cpp, marqués TODO.
#pragma once
#include <stdint.h>
#include <stddef.h>

namespace nvelf {

struct Section {
    const char    *name;
    const uint8_t *data;
    uint64_t       size;
};

class Reader {
public:
    // Vérifie l'en-tête : ELF64 little-endian, table de sections dans les bornes.
    bool open(const uint8_t *image, uint64_t length);

    uint32_t sectionCount() const { return shnum_; }
    bool     sectionAt(uint32_t index, Section *out) const;
    bool     find(const char *name, Section *out) const;

private:
    const uint8_t *img_ = nullptr;
    uint64_t       len_ = 0;
    uint64_t       shoff_ = 0;
    uint16_t       shentsize_ = 0;
    uint16_t       shnum_ = 0;
    const char    *shstr_ = nullptr;
    uint64_t       shstrSize_ = 0;
};

} // namespace nvelf
