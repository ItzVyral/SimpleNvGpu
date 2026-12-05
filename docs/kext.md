# Le kext SimpleNvGpu (v0.3.0) : architecture, état réel, procédure de test

## Ce qui est implémenté, et ce qui ne l'est pas

| Composant | Fichier | État |
|---|---|---|
| Matching PCI, identification, inventaire des BAR | `SimpleNvGpu.cpp` | **implémenté**, lecture seule |
| Mapping BAR0, accès MMIO protégé | `NvMmio.hpp` | **implémenté** ; écritures bloquées sans `-snvgwrite` |
| Boot-args | `BootArgs.cpp` | **implémenté** |
| Interruptions MSI | `SimpleNvGpu.cpp` | **implémenté** (compteur uniquement), acquittement **TODO** (registres [UNK]) |
| DMA mémoire système | `NvMemory.cpp` (`NvDmaBuffer`) | **implémenté** |
| Allocateur VRAM | `NvMemory.cpp` (`NvVramHeap`) | **implémenté** mais inutilisé : la carte mémoire viendra de GSP |
| Réception des firmwares | `NvGsp.cpp` + IOUserClient | **implémenté** |
| Parsing ELF GSP-RM, copie DMA, table radix3 | `NvElf.cpp`, `NvGsp.cpp` | **implémenté** ; disposition radix3 [MEM] à vérifier |
| Lecture des mailboxes falcon | `NvGsp.cpp` | **implémenté** (lecture), bases [MEM] |
| VBIOS, WPR meta, libos, cmdq/statq, RPC | `NvGsp.cpp` | **stub** : formats à recopier depuis open-gpu-kernel-modules |
| Séquence de boot GSP (FSP ou booter) | `NvGsp::boot()` | **stub**, renvoie `kIOReturnUnsupported` |
| IOUserClient (info, upload, prepare, boot, rd) | `SimpleNvUserClient.cpp` | **implémenté** (IOUserClient2022, root requis) |
| BO mémoire système + mapping userspace | `SimpleNvUserClient.cpp` (`clientMemoryForType`) | **implémenté** |
| VM_BIND, canaux, exec, sync (uAPI, docs/uapi.md) | `SimpleNvUserClient.cpp` + `NvRm.cpp` | validation implémentée ; exécution **stub** (GSP requis) |
| IOFramebuffer passthrough GOP | `SimpleNvFramebuffer.cpp` | **implémenté** : affichage non accéléré, mode unique |
| Modeset réel, EDID, hotplug, 2D accélérée | — | **non commencé** (dépend de GSP) |
| Accélérateur / Metal | — | **non commencé** (interface Apple privée, voir macos26.md) |

## Arborescence IORegistry attendue

```
IOPCIDevice (GPU NVIDIA, fonction .0)
 └─ SimpleNvGpu                    IOMatchCategory "SimpleNvGpu"
     ├─ SimpleNvFramebuffer        seulement avec -snvgfb
     └─ SimpleNvUserClient         quand snvgctl est connecté
```

`IOMatchCategory` propre au contrôleur : SimpleNvGpu **ne vole pas** l'IOPCIDevice à un éventuel framebuffer générique. **TODO(vérifier)** : quel pilote macOS 26 attache aujourd'hui à la 5070 Ti (`ioreg -l -w0 -r -c IOPCIDevice` autour de la carte).

## Boot-args

| Boot-arg | Effet |
|---|---|
| `-snvgoff` | désactive tout |
| `-snvgdbg` | logs détaillés et `snvgctl rd` |
| `snvgphase=2` | bus-master, MSI, upload/prepare/boot GSP (défaut : 1, lecture seule) |
| `-snvgwrite` | autorise les écritures MMIO (aucune n'existe encore) |
| `-snvgfb` | active SimpleNvFramebuffer |

## Procédure de test, par étape

Avant tout : sauvegardez l'EFI, préparez une clé USB OpenCore de secours, et ajoutez `-v keepsyms=1 debug=0x100`.
Après chaque étape : `sh tools/snvg-status.sh > rapport.txt`, puis envoyez-moi le rapport.

### Étape A : lecture seule (défaut)
Boot-args : `-v keepsyms=1 debug=0x100 -snvgdbg`
- `kmutil showloaded --list-only | grep -i simplenvgpu` doit afficher la ligne du kext.
- Le log doit contenir les lignes PCI et BAR, `NV_PMC_BOOT_0`, `NV_PMC_BOOT_42` et le chipset.
- `sudo tools/snvgctl/snvgctl info`
- `sudo tools/snvgctl/snvgctl rd 0x0` doit afficher la même valeur que BOOT_0.

### Étape B : phase 2 (bus-master, MSI, GSP logiciel)
Boot-args : ajoutez `snvgphase=2`.
- Le log contient `MSI index N activé` et l'état des falcons GSP/SEC2.
- `sudo snvgctl upload gsp-rm /chemin/vers/gsp*.bin`, puis `sudo snvgctl prepare` : le log liste les sections ELF et la racine radix3.
- `sudo snvgctl boot` doit renvoyer « unsupported ». C'est **normal** : la séquence matérielle n'est pas écrite.

### Étape C : framebuffer passthrough
Prérequis : l'écran est branché sur la 5070 Ti, et OpenCore démarre en GOP sur cette carte.
Boot-args : ajoutez `-snvgfb`.
- `ioreg -r -c SimpleNvFramebuffer` montre une instance.
- Le log contient `passthrough GOP actif`.
- Si l'écran reste noir ou si WindowServer boucle, retirez `-snvgfb` et envoyez-moi le log.

## Risques connus à tester en premier

1. **IOUserClient2022** : si la compilation échoue sur ses symboles, je repasserai à `IOUserClient` classique.
2. **IOGraphicsFamily** : la version `1.0.0` d'OSBundleLibraries peut être refusée. Donnez-moi la sortie de `kmutil libraries -p build/SimpleNvGpu.kext`.
3. **Ordre des couleurs du GOP** : si les couleurs sont inversées (rouge ↔ bleu), corrigez `componentMasks`.
4. **boot-args** : s'ils sont ignorés (nœud `/options` absent au moment du matching), dites-le-moi et je passerai à `PE_parse_boot_argn`.
