# Configuration OpenCore pour SimpleNvGpu (macOS 26 Tahoe)

> Les extraits sont dans `opencore/`. Ils complètent une configuration OpenCore **déjà
> fonctionnelle** pour votre carte mère : ce projet ne fournit pas de config complète.

## 1. Kexts (`Kernel > Add`)
Ordre : Lilu → (WhateverGreen si présent) → **SimpleNvGpu**. Entrée : `opencore/kernel-add-snippet.plist`.
SimpleNvGpu ne dépend pas de Lilu.

## 2. boot-args
| Phase | boot-args |
|---|---|
| Développement (toujours) | `-v keepsyms=1 debug=0x100` |
| Phase 1 (lecture seule) | `-snvgdbg` |
| Phase 2 (GSP) | `-snvgdbg snvgphase=2` |
| Framebuffer | `+ -snvgfb` |
| Couche Metal sur apps tierces protégées | `amfi=0x80` [MEM] : affaiblit la sécurité, machine de test uniquement |
| Secours | `-snvgoff` |

## 3. SIP (`csr-active-config`)
- **Kext seul** : SIP peut rester **activé**, car OpenCore injecte le kext.
- **Couche Metal par injection** : SIP activé, mais seulement pour vos propres apps non protégées.
- **Niveau 2 (bundle système, futur)** : `03080000` (0x803 = untrusted kexts + unrestricted
  FS + unauthenticated root) et root patch façon OCLP. **Non nécessaire aujourd'hui.**

## 4. Quirks utiles
| Quirk | Valeur | Pourquoi |
|---|---|---|
| `Kernel > Quirks > DisableIoMapper` | `true` (si VT-d activé dans le BIOS) | DMA sans IOMMU, plus simple à déboguer |
| `Kernel > Quirks > PanicNoKextDump` | `true` | panics lisibles |
| `Misc > Debug > AppleDebug` | `true` | logs de boot |
| `Booter > Quirks > ResizeAppleGpuBars` | `-1` au début | ne pas toucher au ReBAR tant que la phase 1 n'a pas logué BAR1 |

## 5. Nom affiché dans macOS (`DeviceProperties`)
`opencore/deviceproperties-snippet.plist` : propriété `model` = « NVIDIA GeForce RTX 5070 Ti ».
Le chemin PCI (`PciRoot(0x0)/Pci(0x1,0x0)/Pci(0x0,0x0)` dans l'exemple) **doit** être
remplacé par celui de votre carte :
```sh
# sous macOS : outil gfxutil (acidanthera)
gfxutil -f display
```
Ne mettez **pas** de `device-id` d'une autre carte (AMD/NVIDIA supportée) : les pilotes
Apple se chargeraient sur la RTX et provoqueraient un panic.

## 6. Affichage pendant les tests
macOS n'a aucune accélération pour la RTX. Branchez l'écran sur un **iGPU** si possible
(Intel UHD avec WhateverGreen) et gardez la RTX en secondaire. Si la RTX est la seule
carte : framebuffer GOP non accéléré, lent ; `-snvgfb` tente un IOFramebuffer passthrough.

## 7. Secours
- Clé USB OpenCore avec `SimpleNvGpu.kext` en `Enabled=false`.
- Ou, au picker OpenCore, éditez les boot-args (barre d'espace / `Cmd+Entrée` selon le thème)
  et ajoutez `-snvgoff`.
