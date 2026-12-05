// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
#include "NvElf.hpp"

namespace nvelf {
namespace {

// Disposition standard ELF64 (System V ABI).
struct Elf64Ehdr {
    uint8_t  e_ident[16];
    uint16_t e_type;
    uint16_t e_machine;
    uint32_t e_version;
    uint64_t e_entry;
    uint64_t e_phoff;
    uint64_t e_shoff;
    uint32_t e_flags;
    uint16_t e_ehsize;
    uint16_t e_phentsize;
    uint16_t e_phnum;
    uint16_t e_shentsize;
    uint16_t e_shnum;
    uint16_t e_shstrndx;
} __attribute__((packed));

struct Elf64Shdr {
    uint32_t sh_name;
    uint32_t sh_type;
    uint64_t sh_flags;
    uint64_t sh_addr;
    uint64_t sh_offset;
    uint64_t sh_size;
    uint32_t sh_link;
    uint32_t sh_info;
    uint64_t sh_addralign;
    uint64_t sh_entsize;
} __attribute__((packed));

static_assert(sizeof(Elf64Ehdr) == 64, "Elf64Ehdr");
static_assert(sizeof(Elf64Shdr) == 64, "Elf64Shdr");

constexpr uint32_t SHT_NOBITS = 8;

bool inBounds(uint64_t off, uint64_t size, uint64_t total) {
    return off <= total && size <= total - off;
}

bool streq(const char *a, const char *b, uint64_t maxA) {
    uint64_t i = 0;
    for (; i < maxA && a[i] && b[i]; i++) if (a[i] != b[i]) return false;
    return i < maxA ? a[i] == b[i] : b[i] == 0;
}

} // namespace

bool Reader::open(const uint8_t *image, uint64_t length) {
    img_ = nullptr;
    if (!image || length < sizeof(Elf64Ehdr)) return false;
    const Elf64Ehdr *eh = reinterpret_cast<const Elf64Ehdr *>(image);
    if (eh->e_ident[0] != 0x7F || eh->e_ident[1] != 'E' ||
        eh->e_ident[2] != 'L'  || eh->e_ident[3] != 'F') return false;
    if (eh->e_ident[4] != 2 /* ELFCLASS64 */ || eh->e_ident[5] != 1 /* LSB */) return false;
    if (eh->e_shentsize != sizeof(Elf64Shdr) || eh->e_shnum == 0) return false;
    if (!inBounds(eh->e_shoff, (uint64_t)eh->e_shnum * eh->e_shentsize, length)) return false;
    if (eh->e_shstrndx >= eh->e_shnum) return false;

    img_ = image;
    len_ = length;
    shoff_ = eh->e_shoff;
    shentsize_ = eh->e_shentsize;
    shnum_ = eh->e_shnum;

    const Elf64Shdr *strh = reinterpret_cast<const Elf64Shdr *>(img_ + shoff_ + (uint64_t)eh->e_shstrndx * shentsize_);
    if (!inBounds(strh->sh_offset, strh->sh_size, len_)) { img_ = nullptr; return false; }
    shstr_ = reinterpret_cast<const char *>(img_ + strh->sh_offset);
    shstrSize_ = strh->sh_size;
    return true;
}

bool Reader::sectionAt(uint32_t index, Section *out) const {
    if (!img_ || index >= shnum_ || !out) return false;
    const Elf64Shdr *sh = reinterpret_cast<const Elf64Shdr *>(img_ + shoff_ + (uint64_t)index * shentsize_);
    if (sh->sh_name >= shstrSize_) return false;
    out->name = shstr_ + sh->sh_name;
    if (sh->sh_type == SHT_NOBITS) {
        out->data = nullptr;
        out->size = sh->sh_size;
        return true;
    }
    if (!inBounds(sh->sh_offset, sh->sh_size, len_)) return false;
    out->data = img_ + sh->sh_offset;
    out->size = sh->sh_size;
    return true;
}

bool Reader::find(const char *name, Section *out) const {
    for (uint32_t i = 0; i < shnum_; i++) {
        Section s;
        if (!sectionAt(i, &s)) continue;
        if (streq(s.name, name, shstrSize_ - (uint64_t)(s.name - shstr_))) {
            *out = s;
            return true;
        }
    }
    return false;
}

} // namespace nvelf
