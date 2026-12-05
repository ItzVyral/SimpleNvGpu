# Portage de NVK (Mesa) sur macOS

> NVK est le pilote Vulkan open source de Mesa pour les GPU NVIDIA. Ce document est un **plan**.
> Aucun code Mesa n'est dans ce dépôt, et les noms de fichiers Mesa cités sont **[MEM]** :
> à vérifier sur la version de Mesa choisie.

## Ce que NVK attend du système
1. **Interface noyau** : uAPI nouveau (GEM, VM_BIND, EXEC, syncobjs, GETPARAM).
   D'après mes connaissances, Mesa l'isole derrière une couche « nvkmd »
   (`src/nouveau/vulkan/nvkmd/`, avec une implémentation `nvkmd/nouveau/`). **[MEM]**
2. **Compilateur de shaders NAK** (Rust, dans Mesa) : NIR → code machine NVIDIA. Pas de
   dépendance noyau. **Le support Blackwell dépend de la version de Mesa : TODO(vérifier).**
3. **WSI** : présentation via X11/Wayland/DRM. Sous macOS : aucune, NVK sera « headless »
   (rendu hors écran). La présentation passe par la couche Metal (docs/metal-layer.md).
4. **Dépendances Linux** : libdrm, en-têtes `drm_fourcc.h`, `sync_file`, `memfd`, `udev`.

## Plan

### Étape 1 : compiler la partie indépendante du noyau
- Meson sur macOS : `-Dvulkan-drivers=nouveau -Dgallium-drivers= -Dplatforms=`.
- Fournir des en-têtes de compatibilité pour libdrm (types et ioctls inutilisés).
- Désactiver la WSI. NAK demande Rust et bindgen (disponibles sur macOS).

### Étape 2 : backend `nvkmd/snvg`
Implémenter l'interface nvkmd au-dessus de `libsnvg` (API C : `userspace/libsnvg/include/snvg.h`) :

| Concept nvkmd [MEM] | Implémentation snvg |
|---|---|
| ouverture du device, infos (chipset, classes) | `snvg_open`, `snvg_get_info` (+ classes retournées par ChannelCreate) |
| allocation mémoire (`nvkmd_mem`) | `snvg_bo_create` (sysmem ; VRAM plus tard) |
| mapping CPU | `snvg_bo_map` / `snvg_bo_unmap` |
| espace d'adressage (`nvkmd_va`) + bind | allocateur VA côté userspace + `snvg_vm_bind` |
| contexte d'exécution (`nvkmd_ctx`) | `snvg_channel_create` (un par VkQueue) |
| exec + sync | `snvg_exec` (renvoie un seqno), `snvg_sync_wait` |
| syncobjs / timeline | table userspace `VkSemaphore -> (canal, seqno)` |

### Étape 3 : ICD Vulkan
- Produire `libvulkan_nouveau.dylib` + `nouveau_icd.x86_64.json`.
- L'installer dans `/usr/local/share/vulkan/icd.d/` (chemin de recherche du loader Khronos).
- Valider avec `vulkaninfo`, puis les tests CTS de base (`dEQP-VK.api.*`).

## Risques
- **Classes matérielles Blackwell** dans NVK/NAK : dépendent de la version de Mesa.
- **Mémoire** : NVK suppose de la VRAM. Avec seulement des BO sysmem, les performances
  seront mauvaises mais fonctionnelles. VRAM via BAR1 : phase 5.
- **Licence** : Mesa est sous licence MIT ; compatible avec la licence de ce projet pour
  l'usage, mais les mentions de copyright de Mesa doivent être conservées (README § Crédits).
