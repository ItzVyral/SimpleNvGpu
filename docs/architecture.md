# Architecture de SimpleNvGpu

## Vue d'ensemble

```
┌───────────────────────────── Processus de l'application ─────────────────────────────┐
│  App Metal ──MTLCreateSystemDefaultDevice()──► (dyld interposing)                     │
│                                                 │                                     │
│  libSimpleNvMetal.dylib  (Objective-C++, metal/)                                      │
│    SNMDevice <MTLDevice>, SNMCommandQueue, SNMBuffer, SNMTexture, encodeurs...        │
│    shaders : .metallib/.air ──air2spirv──► SPIR-V + réflexion JSON                    │
│                                                 │ API Vulkan 1.3                      │
│  libvulkan (loader Khronos) ──► ICD NVK porté (Mesa, docs/nvk-port.md)                │
│                                                 │ backend nvkmd « snvg »              │
│  libsnvg (Rust, userspace/libsnvg) ── IOConnectCallMethod / IOConnectMapMemory64 ──┐  │
└────────────────────────────────────────────────────────────────────────────────────┼──┘
                                                                                     │
┌──────────────────────────────── Noyau (kext IOKit, kext/) ─────────────────────────┼──┐
│  SimpleNvUserClient : BO, VM_BIND, canaux, exec, sync  ◄───────────────────────────┘  │
│  SimpleNvGpu : PCI, BAR0, MSI, verrou GPU                                             │
│  NvRm : objets RM (client/device/subdevice/vaspace/canaux) ──RPC──► GSP-RM            │
│  NvGsp : firmware, ELF, radix3, boot (FSP/booter)                                     │
│  SimpleNvFramebuffer : IOFramebuffer (passthrough GOP)                                │
└───────────────────────────────────────────────────────────────────────────────────────┘
                                   │ PCIe
                         RTX 5070 Ti (GB203) + firmware GSP NVIDIA
```

Au démarrage, `snvgd` (Rust, launchd) pousse les firmwares au kext et lance GSP.

## Décisions structurantes

### D1. Interface noyau propre, inspirée de nouveau (et non l'API RM)
NVK parle à nouveau (`DRM_NOUVEAU_GEM_NEW`, `VM_BIND`, `EXEC`, syncobjs).
L'API RM d'open-gpu-kernel-modules est conçue pour la pile userspace propriétaire de NVIDIA.
**Choix** : le kext expose une petite uAPI de même sémantique que nouveau
(BO / VM_BIND / canal / exec / seqno, voir `docs/uapi.md`), et parle RM à GSP en interne.
Côté userspace, NVK n'a besoin que d'un nouveau backend `nvkmd`.

### D2. Couche Metal par protocoles publics + injection dyld
L'intégration système (bundle pilote Metal chargé par Metal.framework, accélérateur
IOAccelerator/IOGPU) repose sur des interfaces Apple **privées**.
**Choix** : implémenter les protocoles **publics** `MTLDevice`, `MTLBuffer`... dans une
dylib injectée par `DYLD_INSERT_LIBRARIES`. Ça marche pour les applications de test et
les applications tierces non protégées, pas pour WindowServer ni les apps système.
L'intégration système reste un sous-projet de rétro-ingénierie (`docs/metal-layer.md` § Niveau 2).

### D3. Vulkan comme interface pivot
La couche Metal cible Vulkan 1.3 et non NVK directement. Elle se teste donc **sans la RTX** :
il suffit de MoltenVK sur n'importe quel Mac (`SNM_ANY_DEVICE=1`). Bugs de traduction Metal
et bugs du pilote sont ainsi séparés.

### D4. Shaders : AIR → SPIR-V hors processus
`air2spirv` (Rust) est un outil séparé, appelé par la dylib, que l'on peut tester seul.
En attendant le traducteur, `SNM_SPIRV_DIR` permet de fournir du SPIR-V écrit à la main
(GLSL compilé par glslang) avec la même convention de liaison.

### D5. Sécurité par défaut
Le kext est en lecture seule par défaut. Chaque capacité supplémentaire (phase 2, écritures
MMIO, framebuffer) est derrière un boot-arg. `-snvgoff` désactive tout.

## État par composant

| Composant | Code | Fonctionnel ? |
|---|---|---|
| Kext : détection, BAR, registres d'ID, logs | complet | à tester |
| Kext : MSI, DMA, BO mémoire système, mapping userspace | complet | à tester |
| Kext : GSP logiciel (ELF, radix3) | complet | à tester |
| Kext : boot GSP matériel, RPC RM, VM, canaux, exec | **stub** | non : formats NVIDIA à recopier |
| Kext : framebuffer passthrough GOP | complet | à tester |
| libsnvg / snvgd / snvgctl | complet | à tester (compile) |
| NVK backend snvg | **plan** (docs/nvk-port.md) | non |
| air2spirv : découverte (airdump) | complet | à tester |
| air2spirv : traduction | **stub** | non |
| SimpleNvMetal : device, ressources, pipelines, encodeurs | complet (sous-ensemble) | testable via MoltenVK |
| SimpleNvMetal : présentation à l'écran | **non** (TODO) | non |
| Intégration système Metal (niveau 2) | **non** | rétro-ingénierie requise |

## Chemin critique

1. Kext phase 1 testé sur la machine : identification confirmée.
2. Séquence de boot GSP Blackwell recopiée depuis open-gpu-kernel-modules, puis GSP en marche.
3. RPC RM : objets racine, vaspace, canal GPFIFO, puis premier pushbuffer exécuté (NOP + semaphore).
4. Backend NVK snvg, puis `vulkaninfo` et `vkcube` hors écran.
5. SimpleNvMetal sur NVK : test triangle.
6. Traducteur air2spirv : shaders Metal réels.
