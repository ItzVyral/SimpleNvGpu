# uAPI du kext (IOUserClient) — version ABI 3

Source de vérité : `kext/SimpleNvGpu/SimpleNvShared.h`. Miroir Rust : `userspace/libsnvg/src/lib.rs`
(tests de taille `abi_sizes`). Toute modification incrémente `SNVG_ABI_VERSION`.

Ouverture : `IOServiceOpen(service "SimpleNvGpu", type 0)`. **Root requis** (pour l'instant).
Chaque connexion possède ses BO, son espace d'adressage GPU et ses canaux, tous libérés à la fermeture.

| # | Méthode | Entrée | Sortie | État |
|---|---|---|---|---|
| 0 | GetInfo | — | `SnvgInfo` | OK |
| 1 | UploadFirmware | scalar kind, struct = fichier | — | OK (phase ≥ 2) |
| 2 | GspPrepare | — | — | OK (logiciel) |
| 3 | GspBoot | — | — | stub → `kIOReturnUnsupported` |
| 4 | ReadReg | scalar offset | scalar valeur | OK (`-snvgdbg`) |
| 5 | BoCreate | `SnvgBoCreateIn` | `SnvgBoCreateOut` | OK pour sysmem, VRAM → Unsupported |
| 6 | BoDestroy | scalar handle | — | OK |
| 7 | VmBind | `SnvgVmBindIn` (≤ 16 ops) | — | validation OK, exécution → NotReady |
| 8 | ChannelCreate | `SnvgChannelCreateIn` | `SnvgChannelCreateOut` | → NotReady |
| 9 | ChannelDestroy | scalar canal | — | → NotReady |
| 10 | Exec | `SnvgExecIn` (≤ 32 push) | scalar seqno | validation OK, → NotReady |
| 11 | SyncWait | canal, seqno, timeout ns | — | → NotReady |

`NotReady` = `kIOReturnNotReady` (0xE00002D8) tant que GSP ne tourne pas.

## Mapping CPU des BO
`IOConnectMapMemory64(conn, memoryType = handle, mach_task_self(), &addr, &size, kIOMapAnywhere)`.
Le kext renvoie le descripteur du BO dans `clientMemoryForType`. Mémoire système cohérente :
aucun flush n'est nécessaire côté CPU sur x86.

## Sémantique (alignée sur nouveau)
- **VM_BIND** : userspace choisit les adresses virtuelles GPU (comme `DRM_NOUVEAU_VM_BIND`).
  Granularité 4 Kio. Grandes pages : TODO.
- **Exec** : liste d'entrées pushbuffer `{va, longueur}` (comme `DRM_NOUVEAU_EXEC`), plus une
  attente optionnelle sur le seqno d'un autre canal. Renvoie le seqno qui sera signalé.
- **Synchronisation** : un compteur monotone (seqno) par canal, l'équivalent d'un timeline
  semaphore. NVK utilise des syncobjs DRM ; le backend snvg les émule par des paires (canal, seqno).

## Différences connues avec nouveau (à traiter dans le backend NVK)
- Pas de syncobj partageable entre processus (pas de fd). Export/import : TODO (mach ports).
- Pas de GEM « name » ni de dma-buf.
- Une seule file matérielle par canal ; NVK crée un canal par `VkQueue`.
