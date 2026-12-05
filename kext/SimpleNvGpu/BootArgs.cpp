// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
#include "BootArgs.hpp"

#include <IOKit/IORegistryEntry.h>
#include <IOKit/IODeviceTreeSupport.h>   // gIODTPlane
#include <libkern/c++/OSString.h>
#include <libkern/c++/OSData.h>

namespace snvg {
namespace {

constexpr size_t kMaxArgs = 1024;

// Copie boot-args dans buf (terminé par NUL). Renvoie false si indisponible.
bool copyBootArgs(char *buf, size_t cap) {
    buf[0] = 0;
    IORegistryEntry *opts = IORegistryEntry::fromPath("/options", gIODTPlane);
    if (!opts) return false;

    bool ok = false;
    OSObject *obj = opts->copyProperty("boot-args");
    if (obj) {
        const char *src = nullptr;
        size_t len = 0;
        if (OSString *s = OSDynamicCast(OSString, obj)) {
            src = s->getCStringNoCopy();
            len = s->getLength();
        } else if (OSData *d = OSDynamicCast(OSData, obj)) {
            src = static_cast<const char *>(d->getBytesNoCopy());
            len = d->getLength();
        }
        if (src) {
            size_t n = 0;
            while (n < len && n + 1 < cap && src[n]) { buf[n] = src[n]; n++; }
            buf[n] = 0;
            ok = true;
        }
        obj->release();
    }
    opts->release();
    return ok;
}

size_t slen(const char *s) { size_t n = 0; while (s[n]) n++; return n; }

// Itère sur les mots séparés par des espaces ; appelle fn(word, len), arrête si true.
template <typename F>
bool forEachWord(const char *s, F fn) {
    size_t i = 0;
    while (s[i]) {
        while (s[i] == ' ') i++;
        size_t start = i;
        while (s[i] && s[i] != ' ') i++;
        if (i > start && fn(s + start, i - start)) return true;
    }
    return false;
}

} // namespace

bool bootFlag(const char *flag) {
    char buf[kMaxArgs];
    if (!copyBootArgs(buf, sizeof(buf))) return false;
    size_t fl = slen(flag);
    return forEachWord(buf, [&](const char *w, size_t wl) {
        if (wl != fl) return false;
        for (size_t k = 0; k < wl; k++) if (w[k] != flag[k]) return false;
        return true;
    });
}

bool bootValue(const char *key, uint32_t *outValue) {
    char buf[kMaxArgs];
    if (!copyBootArgs(buf, sizeof(buf))) return false;
    size_t kl = slen(key);
    uint32_t result = 0;
    bool found = forEachWord(buf, [&](const char *w, size_t wl) {
        if (wl <= kl + 1 || w[kl] != '=') return false;
        for (size_t k = 0; k < kl; k++) if (w[k] != key[k]) return false;
        // Décimal ou 0x hexadécimal.
        const char *p = w + kl + 1;
        size_t n = wl - kl - 1;
        uint32_t v = 0;
        if (n > 2 && p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) {
            for (size_t k = 2; k < n; k++) {
                char c = p[k];
                uint32_t d;
                if (c >= '0' && c <= '9') d = c - '0';
                else if (c >= 'a' && c <= 'f') d = c - 'a' + 10;
                else if (c >= 'A' && c <= 'F') d = c - 'A' + 10;
                else return false;
                v = v * 16 + d;
            }
        } else {
            for (size_t k = 0; k < n; k++) {
                if (p[k] < '0' || p[k] > '9') return false;
                v = v * 10 + (p[k] - '0');
            }
        }
        result = v;
        return true;
    });
    if (found && outValue) *outValue = result;
    return found;
}

} // namespace snvg
