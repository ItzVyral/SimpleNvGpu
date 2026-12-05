# RTX 5070 Ti : fiche matériel pour SimpleNvGpu

> Rédigé sans accès au web. Légende : **[PUB]** spécification publique de NVIDIA (mémoire, fiable) ; **[MEM]** souvenir des sources open-gpu-kernel-modules/nouveau, à vérifier ; **[UNK]** inconnu.

## Caractéristiques

| | Valeur | Source |
|---|---|---|
| Puce | GB203 (Blackwell grand public), partagée avec la RTX 5080 | [PUB] |
| CUDA cores | 8960 (70 SM × 128) | [PUB] |
| Mémoire | 16 Go GDDR7, bus 256 bits | [PUB] |
| Interface | PCIe 5.0 x16 | [PUB] |
| Sorties | DisplayPort 2.1b, HDMI 2.1b | [PUB] |
| TGP | ~300 W | [PUB] |
| Device ID PCI | `0x2C05` | [MEM] : confirmé par `snvgctl info` ou le log |
| Chipset (BOOT_42) | `0x1B3` (arch 0x1B, impl 3) | [MEM] |
| Fonction audio HDMI | même bus, fonction .1, classe 0x0403 | général NVIDIA ; ignorée par probe() |

## BAR PCI

| BAR | Registre config | Rôle | Taille attendue |
|---|---|---|---|
| BAR0 | 0x10 | registres MMIO | 16 Mio, peut-être 64 Mio sur Blackwell [UNK] |
| BAR1 | 0x14 (64 bits) | ouverture VRAM | 256 Mio sans ReBAR, jusqu'à 16 Gio avec ReBAR |
| BAR3 | 0x1C (64 bits) | instance memory / RAMIN | 32 Mio [MEM] |

Avec Resizable BAR actif dans le BIOS, macOS peut refuser une BAR énorme. OpenCore propose `Booter > Quirks > ResizeAppleGpuBars` (pensé pour AMD) : **TODO** tester l'effet sur NVIDIA. Le kext logue la taille réelle de BAR1.

## Registres utilisés par le kext

| Nom | Offset | Accès | Confiance |
|---|---|---|---|
| NV_PMC_BOOT_0 | 0x000000 | lecture | [MEM], très probable |
| NV_PMC_BOOT_42 | 0x000A00 | lecture | [MEM], très probable |
| Falcon GSP base | 0x110000 | lecture (MAILBOX0/1, CPUCTL) | [MEM] Turing..Ada, **à vérifier sur Blackwell** |
| Falcon SEC2 base | 0x840000 | lecture | idem |
| Arbre d'interruptions CPU_INTR | ? | — | [UNK], non utilisé |
| FSP (EMEM, queues) | ? | — | [UNK], non utilisé |

Le kext **n'écrit dans aucun registre GPU**. `NvMmio::wr32` existe mais n'est appelé nulle part et reste bloqué sans `-snvgwrite`.

## Firmware

- GSP-RM est obligatoire sur Blackwell (pas de mode sans GSP, contrairement à Turing et Ampere). [MEM]
- Il est distribué :
  - dans le paquet du pilote Linux NVIDIA (R570 ou plus récent pour la série 50), [MEM] ;
  - dans `linux-firmware` pour nouveau, sous `nvidia/gb203/…` ou équivalent. [MEM] **TODO** : nom exact et version.
- Format : ELF contenant une section image (`.fwimage` pour r535, [MEM]) et des signatures `.fwsignature_<famille>`. `snvgctl prepare` logue toutes les sections : envoyez-moi ce log.
- Séquence de boot : sur Turing..Ada, FWSEC-FRTS (tiré du VBIOS) puis *booter* sur SEC2. Hopper et Blackwell passeraient par le **FSP** avec un firmware FMC. **TODO(vérifier)** laquelle s'applique à GB203, dans `src/nvidia/src/kernel/gpu/gsp/arch/blackwell/` et `.../fsp/` d'open-gpu-kernel-modules.
- **Licence** : le firmware est redistribuable selon la licence NVIDIA de linux-firmware, mais SimpleNvGpu ne l'embarque pas. C'est l'utilisateur qui le pousse avec `snvgctl upload`.

## Points spécifiques Blackwell à surveiller

- Nouvelle génération d'affichage (NVDisplay) : le modeset passe par GSP-RM, donc pas de modeset natif tant que GSP ne tourne pas. [MEM]
- La GDDR7 et le PCIe 5.0 sont transparents pour la phase 1.
- Les registres priv peuvent répondre `0xBADFxxxx` si un domaine est éteint ou protégé : le kext le signale au lieu de planter.
