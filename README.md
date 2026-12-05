# SimpleNvGpu

[![build](https://github.com/ItzVyral/SimpleNvGpu/actions/workflows/build.yml/badge.svg)](https://github.com/ItzVyral/SimpleNvGpu/actions/workflows/build.yml)
![statut](https://img.shields.io/badge/statut-exp%C3%A9rimental-red)
![licence](https://img.shields.io/badge/licence-non%20commerciale-lightgrey)
![macOS](https://img.shields.io/badge/macOS-26%20Tahoe%20(x86__64)-blue)

**Pilote GPU expérimental pour NVIDIA GeForce RTX 5070 Ti (Blackwell) sur Hackintosh
OpenCore, macOS 26 Tahoe.** Objectif à long terme : exposer un `MTLDevice` compatible Metal 3.

> 🤖 **Codé par [Claude Code](https://claude.com/claude-code) (Anthropic) sous la direction de [ItzVyral](https://github.com/ItzVyral).**

> [!WARNING]
> **Projet de recherche expérimental, fourni tel quel, sans aucune garantie.**
> Il contient une extension du noyau (kext) qui accède directement au matériel : risque de
> kernel panic, d'instabilité, de perte de données ou de non-démarrage. **Aujourd'hui, rien
> n'est accéléré sur la RTX** : la partie matérielle du démarrage GSP n'est pas encore écrite
> (voir [État](#état-honnête)). Le code a été écrit à partir de la documentation et n'a **pas
> encore été testé sur le matériel**. N'utilisez pas ce projet sur une machine contenant des
> données importantes.

---

## Sommaire
- [Qu'est-ce que c'est ?](#quest-ce-que-cest-)
- [État honnête](#état-honnête)
- [Comment ça fonctionne](#comment-ça-fonctionne)
- [Stack technique](#stack-technique)
- [Installation](#installation)
- [Utilisation et débogage](#utilisation-et-débogage)
- [Arborescence](#arborescence)
- [Documentation](#documentation)
- [Bugs, contributions et support](#bugs-contributions-et-support)
- [Crédits](#crédits)
- [Licence](#licence)

## Qu'est-ce que c'est ?

Apple n'a jamais publié de pilote pour les GPU NVIDIA récents, et NVIDIA a arrêté ses pilotes
macOS après High Sierra (10.13). Sur un Hackintosh, une RTX 50 n'est donc ni accélérée ni
utilisable par Metal.

SimpleNvGpu tente de combler ce vide **sans pilote Apple natif**, avec une chaîne de traduction :

```
Application Metal
  → SimpleNvMetal (implémente MTLDevice, MTLCommandQueue, MTLBuffer, MTLTexture...)
  → shaders AIR traduits en SPIR-V (air2spirv)
  → Vulkan 1.3 → NVK (pilote Vulkan open source de Mesa, porté sur macOS)
  → libsnvg (Rust) → IOUserClient
  → kext SimpleNvGpu (IOKit) → GSP-RM (firmware officiel NVIDIA)
  → RTX 5070 Ti
```

## État honnête

| Composant | État |
|---|---|
| Kext : détection PCI, BAR, registres d'identification, logs | ✅ compile en CI · 🧪 non testé sur matériel |
| Kext : interruptions MSI, DMA, buffers mémoire système mappés en userspace | ✅ écrit · 🧪 non testé |
| Kext : préparation GSP (firmware, ELF, table radix3) | ✅ écrit · 🧪 non testé |
| Kext : **démarrage matériel de GSP, RPC RM, VM, canaux, exécution** | ⛔ **stub** : formats NVIDIA à recopier depuis open-gpu-kernel-modules |
| Kext : IOFramebuffer (réutilise le framebuffer GOP, non accéléré) | ✅ écrit · 🧪 non testé |
| `libsnvg`, `snvgd`, `snvgctl` (userspace) | ✅ écrit · compilé en CI |
| Couche Metal `SimpleNvMetal` (sous-ensemble de l'API) | ✅ **test triangle validé en CI** (via MoltenVK, résultat identique à Metal d'Apple) |
| Présentation à l'écran via Metal | ⛔ TODO |
| Portage de NVK (backend `nvkmd/snvg`) | 📝 plan ([docs/nvk-port.md](docs/nvk-port.md)) |
| Traducteur AIR → SPIR-V | 🔍 outil de découverte prêt, traduction ⛔ stub |
| Intégration Metal système (WindowServer, toutes les apps) | ⛔ rétro-ingénierie nécessaire |

Les valeurs matérielles incertaines sont marquées `[MEM]` (à vérifier) ou `[UNK]` (inconnues)
dans le code. **Aucun registre n'a été inventé.** Détails : [docs/architecture.md](docs/architecture.md).

## Comment ça fonctionne

1. **Le kext** (`kext/`, C++ IOKit) se rattache à la RTX, mappe ses registres (BAR0) et
   l'identifie. Par défaut, il est **en lecture seule**. Chaque capacité risquée est derrière
   un boot-arg (`snvgphase=2`, `-snvgfb`, `-snvgwrite`), et `-snvgoff` le désactive.
2. **Au démarrage**, le démon `snvgd` (Rust, launchd) envoie au kext le firmware GSP de NVIDIA
   (fourni par l'utilisateur, non inclus). Le kext le prépare en mémoire. Sur Blackwell, le GPU
   ne se pilote qu'à travers ce firmware (GSP-RM), interrogé par RPC.
3. **Le kext expose une uAPI** inspirée de nouveau (buffers, VM_BIND, canaux, exec), décrite
   dans [docs/uapi.md](docs/uapi.md), pour que **NVK** (Mesa) puisse être porté avec un seul
   backend supplémentaire.
4. **La couche Metal** (`metal/`, Objective-C++) est une dylib injectée dans les applications
   (`DYLD_INSERT_LIBRARIES`). Elle remplace `MTLCreateSystemDefaultDevice()` et implémente les
   protocoles Metal publics au-dessus de **Vulkan 1.3**. Elle se teste donc dès aujourd'hui sur
   n'importe quel Mac avec MoltenVK.
5. **Les shaders** Metal (AIR, du bitcode LLVM) sont traduits en SPIR-V par `air2spirv`
   (Rust). En attendant le traducteur, on peut fournir du SPIR-V à la main (`SNM_SPIRV_DIR`).
6. **Camouflage** : le `MTLDevice` se présente comme « NVIDIA GeForce RTX 5070 Ti » et peut
   annoncer Metal 3 (`SNM_CLAIM_METAL3=1`). OpenCore règle le nom affiché par macOS
   (propriété `model`). Le device-id n'est **jamais** usurpé (cela ferait paniquer le noyau).

## Stack technique

| Couche | Langage / technologie |
|---|---|
| Kext | C++17, IOKit (IOPCIDevice, IOFilterInterruptEventSource, IODMACommand, IOUserClient, IOFramebuffer) |
| Userspace | Rust 2021 (`libsnvg` + API C, `snvgd`, `air2spirv`/`airdump`), C (`snvgctl`) |
| Couche Metal | Objective-C++ (ARC), protocoles Metal publics, Vulkan 1.3 (dynamic rendering, synchronization2, push descriptors), dyld interposing |
| Shaders | AIR (LLVM bitcode) → SPIR-V ; GLSL + glslang pour les tests |
| Bootloader | OpenCore (injection du kext, DeviceProperties) |
| Build / CI | Make, Cargo, Xcode Command Line Tools, GitHub Actions (macOS) |
| Cible | macOS 26 Tahoe, x86_64 (Hackintosh) ; NVIDIA GB203 (RTX 5070 Ti) |

## Installation

> Prérequis : un Hackintosh OpenCore **déjà fonctionnel** sous macOS 26, de préférence avec un
> iGPU pour l'affichage, plus une clé USB OpenCore de secours.

### 1. Récupérer les binaires
- **Via la CI** : onglet *Actions* → dernier build réussi → artefacts `SimpleNvGpu-kext`,
  `SimpleNvGpu-userspace` et `SimpleNvMetal-*`.
- **Ou compiler** (sur macOS, avec Xcode et Rust) :
  ```sh
  git clone https://github.com/ItzVyral/SimpleNvGpu && cd SimpleNvGpu
  make -C kext && make -C kext check
  make -C tools/snvgctl
  (cd userspace && cargo build --release --target x86_64-apple-darwin)
  ```

### 2. Installer le kext via OpenCore
1. Copiez `SimpleNvGpu.kext` dans `EFI/OC/Kexts/`.
2. Ajoutez l'entrée de [`opencore/kernel-add-snippet.plist`](opencore/kernel-add-snippet.plist)
   dans `config.plist > Kernel > Add`.
3. Boot-args de départ : `-v keepsyms=1 debug=0x100 -snvgdbg`.
4. Facultatif : nom affiché, avec [`opencore/deviceproperties-snippet.plist`](opencore/deviceproperties-snippet.plist).
5. Redémarrez, puis vérifiez : `sh tools/snvg-status.sh`.

Guide complet (SIP, quirks, secours) : [docs/opencore.md](docs/opencore.md).
Procédure de test pas à pas : [docs/kext.md](docs/kext.md).

### 3. Démon et firmware (phase 2, boot-arg `snvgphase=2`)
```sh
sudo mkdir -p "/Library/Application Support/SimpleNvGpu/firmware"
# copier le firmware GSP NVIDIA (obtenu par vous-même) sous le nom gsp-rm.bin
sudo cp snvgd /usr/local/libexec/snvgd
sudo cp userspace/launchd/com.simplenvgpu.snvgd.plist /Library/LaunchDaemons/
sudo launchctl bootstrap system /Library/LaunchDaemons/com.simplenvgpu.snvgd.plist
```

### 4. Couche Metal (test, utilisable dès maintenant via MoltenVK)
```sh
brew install vulkan-headers vulkan-loader molten-vk glslang
make -C metal VULKAN_SDK=$(brew --prefix) ARCH="-arch $(uname -m)"
make -C metal/tests/triangle run VULKAN_SDK=$(brew --prefix) ARCH="-arch $(uname -m)"
```

## Utilisation et débogage

```sh
kmutil showloaded --list-only | grep -i simplenvgpu      # kext chargé ?
log show --last boot --predicate 'eventMessage CONTAINS "SimpleNvGpu"'
sudo tools/snvgctl/snvgctl info                           # état du GPU vu par le kext
ioreg -l -w0 -r -c SimpleNvGpu | grep SNG-                # valeurs publiées
ls -lt /Library/Logs/DiagnosticReports | grep -i panic    # panics
```

| Boot-arg | Effet |
|---|---|
| `-snvgoff` | désactive le kext |
| `-snvgdbg` | logs détaillés, lecture de registres via `snvgctl rd` |
| `snvgphase=2` | bus-master, MSI, firmware GSP |
| `-snvgfb` | framebuffer passthrough |
| `-snvgwrite` | autorise les écritures MMIO (aucune n'existe encore) |

## Arborescence

```
kext/                 Kext IOKit (C++) + Makefile
tools/                snvgctl (C) et snvg-status.sh
userspace/            Workspace Rust : libsnvg, snvgd, air2spirv
metal/                SimpleNvMetal (Objective-C++) + test triangle
opencore/             Extraits config.plist
docs/                 Documentation technique
.github/              CI, modèles d'Issue et de PR
```

## Documentation

| Document | Contenu |
|---|---|
| [architecture.md](docs/architecture.md) | vue d'ensemble, décisions, chemin critique |
| [phases.md](docs/phases.md) | phases 1 à 6 : livrables et critères |
| [kext.md](docs/kext.md) | kext : implémenté ou stub, procédure de test |
| [uapi.md](docs/uapi.md) | interface kext ↔ userspace |
| [nvk-port.md](docs/nvk-port.md) | plan de portage de NVK |
| [metal-layer.md](docs/metal-layer.md) | couche Metal, camouflage, injection |
| [air2spirv.md](docs/air2spirv.md) | traduction des shaders |
| [macos26.md](docs/macos26.md) | spécificités de Tahoe, debug, limites |
| [rtx5070ti.md](docs/rtx5070ti.md) | fiche matériel, registres, firmware |
| [opencore.md](docs/opencore.md) | configuration OpenCore |
| [00-recherche.md](docs/00-recherche.md) | étude de faisabilité initiale |

## Bugs, contributions et support

- 🐞 **Un bug ? Ouvrez une [Issue](https://github.com/ItzVyral/SimpleNvGpu/issues)** avec la
  sortie de `tools/snvg-status.sh` (modèle fourni).
- 🤝 **Les Pull Requests et les contributions sont les bienvenues** : voir [CONTRIBUTING.md](CONTRIBUTING.md).
- ⚠️ **Aucun support** si le kext ne fonctionne plus après la moindre modification du code par
  l'utilisateur. Seul le code officiel non modifié est pris en charge.

## Crédits

**Développement** : codé par **Claude Code** (Anthropic) sous la direction de **ItzVyral**.

**Aucune bibliothèque tierce n'est incluse dans ce dépôt.** Les projets suivants servent de
référence documentaire, de dépendances de compilation ou de cibles du portage, et restent
sous leurs propres licences :

| Projet | Rôle | Licence |
|---|---|---|
| [NVIDIA open-gpu-kernel-modules](https://github.com/NVIDIA/open-gpu-kernel-modules) | référence : registres, GSP, objets RM | MIT / GPLv2 |
| [Mesa / NVK](https://gitlab.freedesktop.org/mesa/mesa) | pilote Vulkan à porter (backend prévu) | MIT |
| [nouveau](https://nouveau.freedesktop.org/) (Linux DRM) | référence : boot GSP, uAPI VM_BIND/EXEC | MIT (code DRM) |
| [Vulkan-Headers / Vulkan-Loader](https://github.com/KhronosGroup) (Khronos) | dépendance de la couche Metal | Apache-2.0 |
| [MoltenVK](https://github.com/KhronosGroup/MoltenVK) | tests de la couche Metal sans RTX | Apache-2.0 |
| [glslang](https://github.com/KhronosGroup/glslang) | compilation des shaders de test | BSD-3-Clause et autres |
| [LLVM](https://llvm.org/) (`llvm-dis`) | lecture des modules AIR | Apache-2.0 avec exception LLVM |
| [OpenCore](https://github.com/acidanthera/OpenCorePkg), [Lilu/WhateverGreen](https://github.com/acidanthera), gfxutil (Acidanthera) | bootloader et outils Hackintosh | BSD-3-Clause |
| Apple IOKit / Metal SDK | API système utilisées | SDK Apple |
| Firmware GSP NVIDIA | **non inclus** : fourni par l'utilisateur | licence NVIDIA |

NVIDIA, GeForce, Apple, macOS et Metal sont des marques de leurs propriétaires respectifs.
Ce projet n'est ni affilié, ni approuvé, ni soutenu par eux.

## Licence

**Copyright (c) 2026 ItzVyral.** Licence **non commerciale** : voir [LICENSE.md](LICENSE.md).
En résumé : usage, modification et partage autorisés **hors de tout usage commercial**. Les
mentions « Copyright (c) 2026 ItzVyral » ne doivent **jamais** être retirées. Le logiciel est
expérimental et fourni tel quel, sans garantie.
