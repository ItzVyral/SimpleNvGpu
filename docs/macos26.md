# macOS 26 Tahoe : ce qui concerne SimpleNvGpu

> Rédigé sans accès au web. **TODO(vérifier)** = à confirmer sur la machine ou dans le SDK.

## Faits de contexte

- macOS 26 Tahoe = **Darwin 25**. Apple l'a annoncé comme **dernière version de macOS pour Intel**. Le projet n'aura donc pas de suite après 26.x.
- Aucun pilote NVIDIA n'existe pour les macOS récents : les Web Drivers se sont arrêtés à High Sierra 10.13, et le support Kepler intégré a été retiré avec Monterey 12. Sur Intel, macOS 26 n'embarque des pilotes Metal que pour AMD (et Intel iGPU).
- Un pilote d'affichage ou d'accélération GPU doit être un **kext IOKit**. DriverKit (PCIDriverKit) ne permet ni `IOFramebuffer` ni accélérateur graphique.

## Chargement du kext sur Tahoe

| Méthode | Fonctionne ? | Notes |
|---|---|---|
| **Injection OpenCore** (`Kernel > Add`) | **oui, méthode retenue** | OpenCore injecte dans la Boot Kernel Collection. Aucune signature requise, SIP inchangé. |
| `kmutil load` / Auxiliary KC | possible | Kext signé Developer ID ou SIP assoupli, approbation utilisateur et redémarrage. Sans intérêt ici. |
| `kextload` | déprécié | Ne pas utiliser. |

Conséquence : **chaque changement de code impose un redémarrage.** Gardez une clé USB OpenCore de secours avec `Enabled=false` pour SimpleNvGpu.

## APIs kernel utilisées et leur statut

| API | Utilisation | Statut |
|---|---|---|
| `IOPCIDevice` (configRead*, mapDeviceMemoryWithRegister, getDeviceMemoryWithRegister, setBusMasterEnable) | contrôleur | public, stable |
| `IOFilterInterruptEventSource` + type `kIOInterruptTypePCIMessaged` | MSI | public |
| `IOBufferMemoryDescriptor::inTaskWithPhysicalMask`, `IODMACommand` | DMA | public |
| `IOUserClient2022` + `dispatchExternalMethod` | IOUserClient | public dans les SDK récents. **TODO(vérifier)** signatures et clés `kIOUserClient*Key` dans le SDK 26 |
| `IOFramebuffer` (IOGraphicsFamily) | framebuffer | public mais ancien. **TODO(vérifier)** que `Kernel.framework/Headers/IOKit/graphics/IOFramebuffer.h` est toujours dans le SDK 26 |
| `IOPlatformExpert::getConsoleInfo(PE_Video*)` | framebuffer GOP | public (`pexpert.h`) |
| `IODeviceTree:/options` (boot-args) | BootArgs.cpp | public, utilisé par `nvram` |

**N'est PAS utilisé, car privé :** IOAccelerator / IOGPU (familles d'accélération), et l'interface des bundles pilotes Metal. Voir plus bas.

## Build avec Xcode (si le Makefile échoue)

1. Xcode > New Project > macOS > **Generic Kernel Extension**, nom `SimpleNvGpu`, identifiant `com.simplenvgpu.SimpleNvGpu`.
2. Supprimez le `.c` généré. Ajoutez tous les `.cpp`, `.hpp` et `SimpleNvShared.h` de `kext/SimpleNvGpu/`, **sauf `kmod_info.c`** (Xcode le génère).
3. Remplacez l'Info.plist par celui du dépôt, en gardant `MODULE_NAME`/`MODULE_VERSION` dans les Build Settings (identifiant et 0.2.0).
4. Build Settings : Architectures = `x86_64`, macOS Deployment Target = 26.0, C++ Language Dialect = C++17.

## Logs, debug, panics sur Tahoe

```sh
kmutil showloaded --list-only | grep -i simplenvgpu
log show --last boot --style compact --predicate 'eventMessage CONTAINS "SimpleNvGpu"'
log stream --predicate 'eventMessage CONTAINS "SimpleNvGpu"'     # en direct
ioreg -l -w0 -r -c SimpleNvGpu
ioreg -l -w0 -r -c SimpleNvFramebuffer
ls -lt /Library/Logs/DiagnosticReports/ | grep -i panic
```

Boot-args de développement : `-v keepsyms=1 debug=0x100`.
Symboliser un panic : installer le **KDK du build exact** (`sw_vers -buildVersion`) puis
`lldb /Library/Developer/KDKs/<KDK>/System/Library/Kernels/kernel` et `image lookup -a <adresse>`.
Adresses du kext : `kmutil showloaded --list-only` donne l'adresse de chargement, à soustraire de l'adresse du backtrace.

## Le mur Metal (phases 4 à 6)

- Sur Intel, `Metal.framework` trouve le pilote d'un GPU grâce à des propriétés de son nœud accélérateur dans l'IORegistry. Sur une machine AMD, on voit des clés comme `MetalPluginName` / `MetalPluginClassName` : **TODO(vérifier)** avec `ioreg -l | grep -i Metal` sur une Radeon sous Tahoe.
- Le bundle pilote, par exemple `AMDMTLBronzeDriver.bundle`, se trouve dans `/System/Library/Extensions`, sur le **volume système scellé**. Pour y ajouter un bundle, il faut des root patches à la manière d'OCLP : `csr-active-config` assoupli, `authenticated-root` désactivé, AMFI relâché. **TODO(vérifier)** la procédure Tahoe et la compatibilité d'OCLP.
- Les classes de base dont hérite un bundle pilote Metal, et le protocole noyau IOAccelerator/IOGPU, **ne sont ni documentés ni open source**. Toute implémentation passera par l'observation des binaires système (`nm -m`, `otool -ov`, class-dump), et chaque symbole utilisé sera sourcé de cette façon. Rien n'est écrit ici pour l'instant, car ce serait de l'invention.
- Le camouflage ne peut **pas** passer par le device-id PCI : se faire passer pour une Radeon chargerait AMDRadeonX*.kext sur du matériel NVIDIA, d'où un panic. Il passera par *notre* nœud accélérateur et *notre* bundle.
