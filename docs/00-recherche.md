# Étape 0 : recherche et analyse de faisabilité

> Ce document a été rédigé **sans accès au web**. Il repose sur des connaissances antérieures. Tout ce qui est marqué **TODO(vérifier)** doit être confirmé à la source avant de servir au code.

## 1. Projet NullMoth

**Je ne connais pas ce projet et n'ai pas pu le consulter.** Je n'invente donc ni son architecture ni son état d'avancement.
**TODO** : fournir l'URL du dépôt (ou une copie locale dans `third_party/`). Je l'étudierai alors avant la phase 2, avec la consigne de ne pas réécrire ce qui existe. Le kext de phase 1 est volontairement minimal pour pouvoir être remplacé ou fusionné avec le sien.

Questions à poser à ce dépôt :
- Comment charge-t-il GSP ? Code RM d'open-gpu-kernel-modules porté ou réimplémentation ?
- Expose-t-il un vrai `MTLDevice` ou autre chose (Vulkan, CPU) ?
- Comment s'intègre-t-il à IOAccelerator/IOGPU (voir §4) ?
- Qu'est-ce qui fonctionne réellement sur RTX 50 aujourd'hui ?

## 2. RTX 5070 Ti : connu et inconnu

| Élément | Valeur | Statut |
|---|---|---|
| Puce | GB203 (Blackwell grand public) | connu |
| Device ID PCI | `0x2C05` | **TODO(vérifier)** avec le log de phase 1 |
| Chipset (BOOT_42) | `0x1B3` | **TODO(vérifier)** |
| Registres d'identification | `NV_PMC_BOOT_0` 0x0, `NV_PMC_BOOT_42` 0xA00 | source : open-gpu-kernel-modules / nouveau |
| Firmware GSP | fourni avec le pilote NVIDIA (R570+) et/ou `linux-firmware` (nouveau) | **TODO(vérifier)** : nom exact du fichier pour GB20x et version r5xx |
| Séquence de boot GSP Blackwell | Hopper/Blackwell passeraient par le FSP plutôt que par le *booter* falcon Turing/Ampere/Ada | **TODO(vérifier)** dans le code `kernel_gsp_*gb*` d'open-gpu-kernel-modules |
| Support Blackwell dans nouveau/NVK | ajouté en 2025 d'après mes connaissances | **TODO(vérifier)** les versions noyau et Mesa minimales |

## 3. Problème d'architecture majeur dans la chaîne demandée

Chaîne demandée : `NVK → modules open-gpu-kernel-modules portés en kext`.

**Ces deux briques ne parlent pas la même interface.**
- **NVK** (Mesa) est le pilote Vulkan de **nouveau**. Il utilise l'uAPI DRM de nouveau (ioctls `DRM_NOUVEAU_*`, `VM_BIND`, `EXEC`, syncobj…).
- **open-gpu-kernel-modules** (licence MIT/GPLv2) est le noyau du pilote **propriétaire** NVIDIA. Son interface userspace est l'API RM (`NV_ESC_RM_ALLOC`, `RM_CONTROL`…), utilisée par `libnvidia-*`, qui est fermé. NVK ne sait pas utiliser cette API.

Options pour la phase 2 (à trancher, recommandation en gras) :
1. **Porter la logique GSP d'open-gpu-kernel-modules (MIT) dans le kext et exposer via IOUserClient une interface « façon nouveau » (BO, VM_BIND, EXEC, syncobj) que l'on câble dans NVK.** C'est la licence la plus propre et le seul code officiellement à jour pour Blackwell, mais il faut écrire une couche d'adaptation.
2. Porter le pilote nouveau (GPLv2, Linux DRM) en kext. L'uAPI est déjà celle de NVK, mais il faut porter DRM/TTM et des dépendances Linux massives, et la licence GPL d'un kext pose problème en cas de distribution.
3. Suivre **Nova** (pilote Rust pour GPU GSP, en cours dans Linux). Pas assez mature d'après mes connaissances. **TODO(vérifier)**.

## 4. Les murs côté macOS (honnêteté)

1. **L'interface pilote Metal est privée.** Sur Intel, Metal.framework charge un bundle pilote (ex. `AMDMTLBronzeDriver.bundle`) désigné par des propriétés IORegistry de l'accélérateur (`MetalPluginName`, `MetalPluginClassName` : **TODO(vérifier)** sur une machine AMD réelle). Les classes de base qu'un tel bundle étend, et l'interface noyau IOAccelerator/IOGPU qu'il utilise, ne sont **ni documentées ni open source**. Tout le travail des phases 4 à 6 relève donc de la rétro-ingénierie. Aucune API ne sera inventée : chaque symbole utilisé devra être observé dans les binaires du système (`nm`, `otool`, class-dump) et sourcé.
2. **Volume système scellé.** Un bundle pilote Metal doit probablement résider dans `/System/Library/Extensions`. Il faut donc des root patches (comme OCLP) : SIP partiellement désactivé (`csr-active-config`), `authenticated-root` désactivé, souvent AMFI relâché (`amfi=0x80` ou AMFIPass). **TODO(vérifier)** la procédure exacte sur Tahoe.
3. **Le camouflage ne peut pas se faire par device-id PCI.** Faire passer la 5070 Ti pour une Radeon chargerait les kexts AMD sur du matériel NVIDIA, d'où un panic immédiat. Il doit se faire au niveau de *notre* accélérateur IOKit : propriétés, nom et famille du `MTLDevice` annoncés par *notre* plugin.
4. **AIR → SPIR-V : aucun traducteur connu.** AIR est du bitcode LLVM avec des intrinsèques `air.*`. Une piste réaliste consiste à abaisser les intrinsèques AIR vers celles de SPIR-V, puis à passer par **SPIRV-LLVM-Translator** (Khronos). C'est un sous-projet de recherche à part entière. MoltenVK va dans le sens inverse (SPIR-V → MSL) : il est utile comme référence de correspondance des concepts, pas comme code.
5. **macOS 26 Tahoe est la dernière version Intel** annoncée par Apple. Le projet n'aura pas de suite au-delà de 26.x.
6. **Affichage (phase 3)** : `IOFramebuffer` (IOGraphicsFamily) existe toujours sur x86, et ses headers ont été publiés. C'est la partie la plus « documentée » du projet, mais il faut un modeset GSP/DCB fonctionnel, donc la phase 2 doit être terminée.

## 5. Références à étudier (dans l'ordre)

1. NullMoth : **en attente du lien**.
2. `NVIDIA/open-gpu-kernel-modules` : `src/nvidia/src/kernel/gpu/gsp/`, `src/common/inc/swref/published/blackwell/`, la table des PCI IDs supportés et les fichiers `*_gb*`.
3. Mesa `src/nouveau/vulkan` (NVK) et `src/nouveau/winsys` : c'est la couche à remplacer par IOUserClient.
4. Linux `drivers/gpu/drm/nouveau/nvkm/subdev/gsp/` : séquence de boot GSP lisible.
5. MoltenVK : correspondance Metal ↔ Vulkan des objets et des formats.
6. Apple IOGraphics (open source, versions anciennes) : `IOFramebuffer`.
7. Acidanthera Lilu et WhateverGreen : patterns de kexts Hackintosh et propriétés GPU.

## 6. Statut honnête

Voir le tableau détaillé dans `docs/kext.md`. En bref : le kext 0.2.0 est écrit mais n'a été ni compilé ni testé. Le boot GSP matériel, NVK, AIR → SPIR-V et Metal ne sont pas commencés.
