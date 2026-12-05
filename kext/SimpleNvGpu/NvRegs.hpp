// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — registres MMIO (BAR0).
//
// Niveau de confiance de chaque définition :
//   [SRC] confirmé dans une source publique (fichier cité). Aucun pour l'instant :
//         ce fichier a été écrit sans accès aux sources.
//   [MEM] de mémoire, d'après open-gpu-kernel-modules et nouveau. À VÉRIFIER avant toute ÉCRITURE.
//   [UNK] inconnu pour Blackwell : aucune valeur n'est donnée et le code ne l'utilise pas.
//
// Règle : seuls les registres [MEM] en LECTURE sont utilisés par défaut.
// Toute écriture passe par NvMmio::wr32(), bloqué tant que -snvgwrite est absent.

#pragma once
#include <stdint.h>

namespace nvreg {

// --- Identification -----------------------------------------------------------
// [MEM] open-gpu-kernel-modules : src/common/inc/swref/published/*/dev_boot.h ;
//       nouveau : nvkm/engine/device/base.c (lecture de 0x000000 et 0x000a00).
constexpr uint32_t PMC_BOOT_0  = 0x00000000;
constexpr uint32_t PMC_BOOT_42 = 0x00000A00;

// [MEM] nouveau : chipset = (boot42 >> 20) & 0x1ff ; GB203 attendu = 0x1b3.
inline uint32_t boot42Chipset(uint32_t boot42) { return (boot42 >> 20) & 0x1FF; }
inline uint32_t chipsetArch(uint32_t chipset)  { return chipset >> 4; }
inline uint32_t chipsetImpl(uint32_t chipset)  { return chipset & 0xF; }
constexpr uint32_t ARCH_BLACKWELL_GB20X = 0x1B;  // [MEM]
constexpr uint32_t CHIPSET_GB203        = 0x1B3; // [MEM]

// --- Falcons (micro-contrôleurs) -----------------------------------------------
// [MEM] bases nouveau pour Turing..Ada. Pour Blackwell : TODO(vérifier) dans
//       dev_falcon_v4.h / dev_gsp.h / dev_sec_pri.h de la branche blackwell.
constexpr uint32_t FALCON_GSP_BASE  = 0x00110000;
constexpr uint32_t FALCON_SEC2_BASE = 0x00840000;

// [MEM] offsets relatifs à une base falcon (dev_falcon_v4.h).
constexpr uint32_t FALCON_MAILBOX0 = 0x040;
constexpr uint32_t FALCON_MAILBOX1 = 0x044;
constexpr uint32_t FALCON_HWCFG2   = 0x0F4; // TODO(vérifier)
constexpr uint32_t FALCON_CPUCTL   = 0x100; // TODO(vérifier)

// --- FSP (Hopper/Blackwell) ----------------------------------------------------
// [UNK] base FSP, registres EMEM et queue de messages COT : volontairement absents.

// --- Interruptions -------------------------------------------------------------
// [UNK] arbre d'interruptions CPU_INTR (dev_vm.h, Turing+) pour Blackwell :
//       offsets non définis ici. Sans eux, impossible d'acquitter une IRQ, donc
//       le filtre MSI ne fait que compter.

// --- Valeurs spéciales en lecture ----------------------------------------------
constexpr uint32_t READ_DEAD     = 0xFFFFFFFFu; // GPU absent, D3cold, lien PCIe tombé
constexpr uint32_t PRI_ERR_MASK  = 0xFFFF0000u; // [MEM] erreurs priv : 0xBADFxxxx
constexpr uint32_t PRI_ERR_VALUE = 0xBADF0000u;

inline bool isPriError(uint32_t v) { return (v & PRI_ERR_MASK) == PRI_ERR_VALUE; }

} // namespace nvreg
