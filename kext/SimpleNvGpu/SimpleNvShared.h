// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — interface partagée kext <-> userspace (C pur, inclus des deux côtés).
#pragma once

#include <stdint.h>

#define SNVG_SERVICE_CLASS   "SimpleNvGpu"
#define SNVG_ABI_VERSION     3u

// Sélecteurs IOUserClient (IOConnectCall*Method).
// Spécification complète : docs/uapi.md
enum {
    kSnvgMethodGetInfo        = 0,  // out : struct SnvgInfo
    kSnvgMethodUploadFirmware = 1,  // in  : scalar[0] = SnvgFwKind, struct = octets du fichier
    kSnvgMethodGspPrepare     = 2,  // préparation GSP en mémoire système (aucune écriture GPU)
    kSnvgMethodGspBoot        = 3,  // séquence matérielle (TODO : renvoie kIOReturnUnsupported)
    kSnvgMethodReadReg        = 4,  // in : scalar[0] = offset BAR0 ; out : scalar[0] = valeur
    // --- Interface « façon nouveau » pour le pilote Vulkan (NVK) ---
    kSnvgMethodBoCreate       = 5,  // in : SnvgBoCreateIn ; out : SnvgBoCreateOut
    kSnvgMethodBoDestroy      = 6,  // in : scalar[0] = handle
    kSnvgMethodVmBind         = 7,  // in : SnvgVmBindIn
    kSnvgMethodChannelCreate  = 8,  // in : SnvgChannelCreateIn ; out : SnvgChannelCreateOut
    kSnvgMethodChannelDestroy = 9,  // in : scalar[0] = id canal
    kSnvgMethodExec           = 10, // in : SnvgExecIn ; out : scalar[0] = seqno signalé
    kSnvgMethodSyncWait       = 11, // in : scalar[0] = canal, [1] = seqno, [2] = timeout ns
    kSnvgMethodCount
};

// Mapping CPU d'un BO : IOConnectMapMemory64(conn, memoryType = handle, ...)
// (côté kext : clientMemoryForType). Seuls les BO en mémoire système sont mappables
// tant que l'ouverture BAR1 n'est pas gérée (TODO).

typedef enum {
    kSnvgBoDomainSysmem = 1, // mémoire système, cohérente CPU (implémenté)
    kSnvgBoDomainVram   = 2, // VRAM (TODO : nécessite GSP + gestion BAR1)
} SnvgBoDomain;

typedef struct SnvgBoCreateIn {
    uint64_t size;           // octets, arrondi à 4 Kio
    uint32_t domain;         // SnvgBoDomain
    uint32_t flags;          // réservé (0)
} SnvgBoCreateIn;

typedef struct SnvgBoCreateOut {
    uint32_t handle;         // 1..N, aussi le memoryType de IOConnectMapMemory64
    uint32_t reserved;
    uint64_t size;           // taille réelle
    uint64_t dmaAddr;        // adresse DMA du premier segment (debug ; pas une VA GPU)
} SnvgBoCreateOut;

typedef enum { kSnvgVmMap = 1, kSnvgVmUnmap = 2 } SnvgVmOp;

#define SNVG_VM_BIND_MAX_OPS 16
typedef struct SnvgVmBindOp {
    uint32_t op;             // SnvgVmOp
    uint32_t handle;         // BO (ignoré pour unmap)
    uint64_t boOffset;
    uint64_t va;             // adresse virtuelle GPU choisie par userspace (modèle VM_BIND nouveau)
    uint64_t range;
} SnvgVmBindOp;

typedef struct SnvgVmBindIn {
    uint32_t     count;
    uint32_t     reserved;
    SnvgVmBindOp ops[SNVG_VM_BIND_MAX_OPS];
} SnvgVmBindIn;

typedef enum {
    kSnvgEngineGraphics = 1, // 3D + compute
    kSnvgEngineCompute  = 2,
    kSnvgEngineCopy     = 3,
} SnvgEngine;

typedef struct SnvgChannelCreateIn  { uint32_t engine; uint32_t reserved; } SnvgChannelCreateIn;
typedef struct SnvgChannelCreateOut { uint32_t channel; uint32_t hwClass; } SnvgChannelCreateOut;

#define SNVG_EXEC_MAX_PUSH 32
typedef struct SnvgPush { uint64_t va; uint32_t length; uint32_t flags; } SnvgPush; // length en octets

typedef struct SnvgExecIn {
    uint32_t channel;
    uint32_t pushCount;
    uint32_t waitChannel;    // 0 = aucune attente
    uint32_t reserved;
    uint64_t waitSeqno;      // attendre que waitChannel ait atteint ce seqno
    SnvgPush push[SNVG_EXEC_MAX_PUSH];
} SnvgExecIn;

// Fichiers firmware que userspace peut pousser vers le kext.
// Les noms exacts des fichiers pour GB20x sont TODO(vérifier) : voir docs/rtx5070ti.md.
typedef enum {
    kSnvgFwGspRm        = 0, // image GSP-RM (ELF, ex. gsp-<ver>.bin / gsp_*.bin)
    kSnvgFwBooterLoad   = 1, // ucode "booter load" (Turing..Ada ; Blackwell : TODO)
    kSnvgFwBooterUnload = 2, // ucode "booter unload"
    kSnvgFwFmc          = 3, // firmware FMC (chaîne FSP, Hopper/Blackwell : TODO)
    kSnvgFwVbios        = 4, // dump VBIOS (si la lecture PROM n'est pas implémentée)
    kSnvgFwKindCount
} SnvgFwKind;

// États GSP (côté kext).
typedef enum {
    kSnvgGspNone       = 0, // rien de chargé
    kSnvgGspFwLoaded   = 1, // au moins l'image GSP-RM est en mémoire kernel
    kSnvgGspPrepared   = 2, // ELF analysé, image copiée en DMA, radix3 construit
    kSnvgGspBooting    = 3,
    kSnvgGspRunning    = 4,
    kSnvgGspFailed     = 5,
} SnvgGspState;

typedef struct SnvgInfo {
    uint32_t abiVersion;
    uint32_t phase;           // valeur effective de snvgphase=
    uint16_t vendorId;
    uint16_t deviceId;
    uint16_t subsysVendorId;
    uint16_t subsysId;
    uint32_t classRev;
    uint32_t pmcBoot0;
    uint32_t pmcBoot42;
    uint32_t chipset;         // décodage provisoire de BOOT_42
    uint64_t bar0Size;
    uint64_t bar1Size;        // ouverture VRAM (dépend de ReBAR)
    uint64_t bar1Phys;
    uint32_t gspState;        // SnvgGspState
    uint32_t fwLoadedMask;    // bit n = SnvgFwKind n présent
    uint32_t irqCount;        // interruptions MSI reçues
    uint32_t fbState;         // 0 = framebuffer inactif, 1 = passthrough GOP actif
    uint32_t reserved[8];
} SnvgInfo;
