# Phases du projet : objectifs, livrables, critères de sortie

Chaque phase est **testée avant la suivante**. Commandes de debug communes : `docs/macos26.md`.

## Phase 1 : le kext se charge, détecte, lit, logue
- **Code** : `kext/` (SimpleNvGpu.cpp, NvMmio, NvRegs, BootArgs).
- **Test** : `docs/kext.md`, étape A.
- **Sortie** : device ID et chipset confirmés ; BAR0/BAR1 connus ; aucun panic sur 10 boots.
- **État** : écrit, non testé.

## Phase 2 : firmware GSP et initialisation
- **Code** : NvGsp (prepare : écrit ; boot : stub), NvRm (stub), MSI, snvgd.
- **À écrire** (depuis open-gpu-kernel-modules, en citant chaque fichier) : lecture du
  VBIOS, séquence FSP/booter Blackwell, WPR meta, libos, files cmdq/statq, RPC
  `GSP_SET_SYSTEM_INFO`/`SET_REGISTRY`, attente `INIT_DONE`.
- **Test** : `snvgctl upload` + `prepare` + `boot`, puis lecture des mailboxes falcon.
- **Sortie** : GSP répond à une RPC ; objets RM racine alloués.
- **État** : partie logicielle écrite ; partie matérielle non commencée.

## Phase 3 : affichage
- **3a (écrit)** : IOFramebuffer passthrough GOP (`-snvgfb`).
- **3b** : modeset via les RPC d'affichage GSP (NVDisplay), EDID, hotplug.
- **3c** : 2D accélérée : remplissages et copies via le moteur de copie (canal copy).
- **Sortie** : bureau macOS affiché par SimpleNvFramebuffer ; changement de résolution.

## Phase 4 : Metal minimal, un triangle
- **Code** : `metal/` (écrit), backend NVK snvg (plan, docs/nvk-port.md).
- **Test** : `metal/tests/triangle` : **validé en CI via MoltenVK** (forme, orientation et culling identiques à Metal d'Apple) ; reste à valider via NVK sur la RTX.
- **Sortie** : `TRIANGLE OK` avec une orientation identique à Apple, sur la RTX.

## Phase 5 : compute, textures, performances, stabilité
- Traducteur air2spirv (au moins : math, textures, compute).
- Suivi des dépendances par ressource (fin des barrières globales).
- BO en VRAM + BAR1 ; présentation à l'écran (IOSurface).
- Récupération après un GPU hang (reset du canal par GSP).
- **Sortie** : app de démo Metal compute + texture, une heure sans fuite ni hang.

## Phase 6 : Metal 3
- Argument buffers tier 2 (descriptor indexing + `gpuAddress` via buffer device address : base posée).
- Familles annoncées (`SNM_CLAIM_METAL3`) conformes au comportement réel.
- Mesh shaders (`VK_EXT_mesh_shader`), resource heaps, fences et événements Metal.
- Niveau 2 (intégration système, docs/metal-layer.md) : sous-projet de rétro-ingénierie.
