// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
#include "NvGsp.hpp"
#include "NvElf.hpp"

#include <IOKit/IOLib.h>
#include <string.h>

#define GSP_LOG(fmt, ...) IOLog("SimpleNvGpu[gsp]: " fmt "\n", ##__VA_ARGS__)

namespace {

// Nom de la section contenant l'image GSP-RM dans l'ELF.
// [MEM] nouveau r535 : ".fwimage". TODO(vérifier) pour les firmwares r570+ et Blackwell.
const char *const kImageSectionNames[] = { ".fwimage" };

bool startsWith(const char *s, const char *prefix) {
    while (*prefix) if (*s++ != *prefix++) return false;
    return true;
}

const char *fwKindName(uint32_t k) {
    switch (k) {
        case kSnvgFwGspRm:        return "gsp-rm";
        case kSnvgFwBooterLoad:   return "booter-load";
        case kSnvgFwBooterUnload: return "booter-unload";
        case kSnvgFwFmc:          return "fmc";
        case kSnvgFwVbios:        return "vbios";
        default:                  return "?";
    }
}

constexpr uint64_t kEntriesPerPage = kNvPageSize / sizeof(uint64_t); // 512

} // namespace

bool NvGsp::init(NvMmio *mmio, uint32_t chipset, bool verbose) {
    mmio_ = mmio;
    chipset_ = chipset;
    verbose_ = verbose;
    state_ = kSnvgGspNone;
    return true;
}

void NvGsp::destroy() {
    releasePrepared();
    for (uint32_t k = 0; k < kSnvgFwKindCount; k++) {
        if (fw_[k]) { fw_[k]->release(); fw_[k] = nullptr; }
        fwLen_[k] = 0;
    }
    state_ = kSnvgGspNone;
}

uint32_t NvGsp::loadedMask() const {
    uint32_t m = 0;
    for (uint32_t k = 0; k < kSnvgFwKindCount; k++) if (fw_[k]) m |= 1u << k;
    return m;
}

IOReturn NvGsp::setFirmware(uint32_t kind, IOMemoryDescriptor *src, uint64_t length) {
    if (kind >= kSnvgFwKindCount || !src) return kIOReturnBadArgument;
    if (length == 0 || length > kMaxFirmwareBytes) return kIOReturnBadArgument;
    if (state_ >= kSnvgGspBooting) return kIOReturnBusy;

    IOBufferMemoryDescriptor *buf =
        IOBufferMemoryDescriptor::inTaskWithOptions(kernel_task, kIODirectionInOut, length, kNvPageSize);
    if (!buf) return kIOReturnNoMemory;

    IOByteCount copied = src->readBytes(0, buf->getBytesNoCopy(), length);
    if (copied != length) {
        buf->release();
        GSP_LOG("firmware %s : copie incomplète (%llu/%llu)", fwKindName(kind),
                (unsigned long long)copied, (unsigned long long)length);
        return kIOReturnIOError;
    }

    if (fw_[kind]) fw_[kind]->release();
    fw_[kind] = buf;
    fwLen_[kind] = length;
    releasePrepared();                       // tout prepare() antérieur est invalidé
    state_ = fw_[kSnvgFwGspRm] ? kSnvgGspFwLoaded : kSnvgGspNone;

    GSP_LOG("firmware %s reçu : %llu octets", fwKindName(kind), (unsigned long long)length);
    return kIOReturnSuccess;
}

void NvGsp::releasePrepared() {
    fwImage_.free();
    radix3_.free();
    radix3Root_ = 0;
    if (state_ == kSnvgGspPrepared) state_ = kSnvgGspFwLoaded;
}

IOReturn NvGsp::prepare() {
    if (!fw_[kSnvgFwGspRm]) {
        GSP_LOG("prepare : aucun firmware GSP-RM chargé (snvgctl upload gsp-rm <fichier>)");
        return kIOReturnNotReady;
    }
    if (state_ >= kSnvgGspBooting) return kIOReturnBusy;
    releasePrepared();

    const uint8_t *img = static_cast<const uint8_t *>(fw_[kSnvgFwGspRm]->getBytesNoCopy());
    nvelf::Reader elf;
    if (!elf.open(img, fwLen_[kSnvgFwGspRm])) {
        GSP_LOG("prepare : le fichier GSP-RM n'est pas un ELF64 little-endian valide");
        state_ = kSnvgGspFailed;
        return kIOReturnUnsupported;
    }

    // Liste toutes les sections : indispensable pour corriger les noms TODO.
    GSP_LOG("ELF GSP-RM : %u sections", elf.sectionCount());
    for (uint32_t i = 0; i < elf.sectionCount(); i++) {
        nvelf::Section s;
        if (elf.sectionAt(i, &s) && s.name[0]) {
            GSP_LOG("  [%2u] %-32s %llu octets%s", i, s.name, (unsigned long long)s.size,
                    startsWith(s.name, ".fwsignature_") ? "  (signature)" : "");
        }
    }

    nvelf::Section image = {};
    bool found = false;
    for (const char *name : kImageSectionNames) {
        if (elf.find(name, &image) && image.data && image.size) { found = true; break; }
    }
    if (!found) {
        GSP_LOG("prepare : section image introuvable (TODO : adapter kImageSectionNames)");
        state_ = kSnvgGspFailed;
        return kIOReturnNotFound;
    }

    IOReturn ret = fwImage_.alloc(image.size, false);
    if (ret != kIOReturnSuccess) {
        GSP_LOG("prepare : allocation DMA de %llu octets échouée (0x%x)",
                (unsigned long long)image.size, ret);
        state_ = kSnvgGspFailed;
        return ret;
    }
    memcpy(fwImage_.cpu, image.data, image.size);

    ret = buildRadix3();
    if (ret != kIOReturnSuccess) {
        releasePrepared();
        state_ = kSnvgGspFailed;
        return ret;
    }

    state_ = kSnvgGspPrepared;
    GSP_LOG("prepare OK : image %llu octets (%llu pages), racine radix3 @ 0x%llx",
            (unsigned long long)image.size, (unsigned long long)fwImage_.pageCount(),
            (unsigned long long)radix3Root_);
    GSP_LOG("TODO : WPR meta, libos args, cmdq/statq : non implémentés (formats à recopier "
            "depuis open-gpu-kernel-modules)");
    return kIOReturnSuccess;
}

// Table radix3 [MEM, nouveau r535 nvkm_gsp_radix3_sg] :
//   niveau 0 : 1 page, entrées = adresses DMA des pages du niveau 1
//   niveau 1 : entrées = adresses DMA des pages du niveau 2
//   niveau 2 : entrées = adresses DMA des pages de données
// Chaque page de 4 Kio contient 512 entrées de 64 bits.
// TODO(vérifier) : disposition exacte et contenu des entrées inutilisées.
IOReturn NvGsp::buildRadix3() {
    const uint64_t dataPages = fwImage_.pageCount();
    const uint64_t lvl2Pages = (dataPages + kEntriesPerPage - 1) / kEntriesPerPage;
    const uint64_t lvl1Pages = (lvl2Pages + kEntriesPerPage - 1) / kEntriesPerPage;
    if (lvl1Pages > kEntriesPerPage) return kIOReturnNoSpace;
    const uint64_t tablePages = 1 + lvl1Pages + lvl2Pages;

    IOReturn ret = radix3_.alloc(tablePages * kNvPageSize, false);
    if (ret != kIOReturnSuccess) return ret;

    const uint64_t listBytes = (dataPages + tablePages) * sizeof(uint64_t);
    uint64_t *lists = static_cast<uint64_t *>(IOMalloc(listBytes));
    if (!lists) return kIOReturnNoMemory;
    uint64_t *dataAddr  = lists;
    uint64_t *tableAddr = lists + dataPages;

    uint64_t n = 0;
    ret = fwImage_.pageList(dataAddr, dataPages, &n);
    if (ret == kIOReturnSuccess) ret = radix3_.pageList(tableAddr, tablePages, &n);
    if (ret != kIOReturnSuccess) { IOFree(lists, listBytes); return ret; }

    uint64_t *table = static_cast<uint64_t *>(radix3_.cpu);
    uint64_t *lvl0 = table;
    uint64_t *lvl1 = table + kEntriesPerPage;
    uint64_t *lvl2 = table + kEntriesPerPage * (1 + lvl1Pages);

    for (uint64_t i = 0; i < lvl1Pages; i++) lvl0[i] = tableAddr[1 + i];
    for (uint64_t i = 0; i < lvl2Pages; i++) lvl1[i] = tableAddr[1 + lvl1Pages + i];
    for (uint64_t i = 0; i < dataPages; i++) lvl2[i] = dataAddr[i];

    radix3Root_ = tableAddr[0];
    IOFree(lists, listBytes);

    if (verbose_) {
        GSP_LOG("radix3 : %llu pages données, %llu pages niv2, %llu pages niv1",
                (unsigned long long)dataPages, (unsigned long long)lvl2Pages,
                (unsigned long long)lvl1Pages);
    }
    return kIOReturnSuccess;
}

IOReturn NvGsp::boot() {
    if (state_ != kSnvgGspPrepared) {
        GSP_LOG("boot : état %d, prepare() requis d'abord", state_);
        return kIOReturnNotReady;
    }
    // Plan (à implémenter UNIQUEMENT à partir du code source NVIDIA) :
    //  1. Lire le VBIOS (PROM ou fichier poussé) et localiser l'ucode FWSEC.
    //  2. Turing..Ada : FWSEC-FRTS -> WPR2, puis booter-load sur SEC2 qui charge GSP-RM.
    //     Hopper/Blackwell : chaîne FSP + FMC (messages COT via EMEM). Laquelle s'applique
    //     à GB203 : TODO(vérifier) dans kernel_gsp_gb*.c et kern_fsp_gb*.c.
    //  3. Remplir GspFwWprMeta, LibosMemoryRegionInitArgument, GSP_ARGUMENTS_CACHED.
    //  4. Initialiser cmdq/statq, attendre l'événement INIT_DONE.
    //  5. RPC GSP_SET_SYSTEM_INFO puis SET_REGISTRY.
    GSP_LOG("boot : séquence matérielle NON IMPLÉMENTÉE (aucune écriture effectuée). "
            "chipset=0x%03x", chipset_);
    return kIOReturnUnsupported;
}

void NvGsp::logFalconState() const {
    if (!mmio_ || !mmio_->valid()) return;
    struct { const char *name; uint32_t base; } falcons[] = {
        { "GSP",  nvreg::FALCON_GSP_BASE },
        { "SEC2", nvreg::FALCON_SEC2_BASE },
    };
    for (auto &f : falcons) {
        uint32_t mb0 = mmio_->rd32(f.base + nvreg::FALCON_MAILBOX0);
        uint32_t mb1 = mmio_->rd32(f.base + nvreg::FALCON_MAILBOX1);
        uint32_t cpu = mmio_->rd32(f.base + nvreg::FALCON_CPUCTL);
        GSP_LOG("falcon %-4s @0x%06x : MAILBOX0=0x%08x MAILBOX1=0x%08x CPUCTL=0x%08x%s",
                f.name, f.base, mb0, mb1, cpu,
                (nvreg::isPriError(mb0) || nvreg::isPriError(cpu)) ? "  (erreur priv : base [MEM] fausse ?)" : "");
    }
}
