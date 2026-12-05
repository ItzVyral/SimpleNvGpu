# SimpleNvMetal : couche Metal → Vulkan

## Niveau 1 (implémenté) : protocoles publics + injection dyld

`libSimpleNvMetal.dylib` implémente les protocoles **publics** de Metal.framework et
intercepte `MTLCreateSystemDefaultDevice` / `MTLCopyAllDevices` via la section
`__DATA,__interpose` de dyld.

```sh
DYLD_INSERT_LIBRARIES=/usr/local/lib/libSimpleNvMetal.dylib ./MonApp
```

### Ce qui est implémenté
| Protocole | Couverture |
|---|---|
| MTLDevice | identité, capacités, buffers, textures, samplers, depth-stencil, libs, pipelines render/compute |
| MTLCommandQueue | commandBuffer (+ unretained, + descriptor) |
| MTLCommandBuffer | encodeurs, commit, enqueue, handlers scheduled/completed, waitUntilCompleted, status, erreurs |
| MTLRenderCommandEncoder | pipeline, buffers/bytes/textures/samplers (vertex+fragment), viewport, scissor, cull, winding, depth, stencil ref, blend color, draws (indexés ou non, instanciés) |
| MTLComputeCommandEncoder | pipeline, buffers/bytes/textures/samplers, dispatchThreadgroups, dispatchThreads, barrières |
| MTLBlitCommandEncoder | buffer↔buffer, buffer↔texture, texture↔texture, fillBuffer |
| MTLBuffer | contents, length, gpuAddress (Metal 3), modes de stockage |
| MTLTexture | 1D/2D/3D/cube/array/MSAA, replaceRegion, getBytes |

Toute autre méthode des protocoles passe par `SNMObject` : un log
`NON IMPLÉMENTÉ : -[Classe sélecteur]` (une fois par sélecteur), puis la valeur 0/nil.
L'app ne plante pas sur un « unrecognized selector », mais peut mal se comporter ensuite.

### Correspondances principales
| Metal | Vulkan |
|---|---|
| MTLBuffer Shared/Managed | VkBuffer + mémoire HOST_VISIBLE|COHERENT (DEVICE_LOCAL si ReBAR), mappée en permanence |
| MTLBuffer Private | mémoire DEVICE_LOCAL |
| MTLTexture | VkImage OPTIMAL, **toujours en layout GENERAL** |
| Render pass | `vkCmdBeginRendering` (dynamic rendering, Vulkan 1.3) |
| Pipeline de rendu | VkPipeline + `VkPipelineRenderingCreateInfo`, viewport/scissor/cull/front/topologie/depth en états dynamiques |
| `[[buffer(n)]]` | storage buffer, set 0, binding n (+64 pour l'étage fragment) |
| `[[texture(n)]]` / `[[sampler(n)]]` | binding 32+n / 48+n (+64 pour l'étage fragment) |
| Liaison de ressources | **push descriptors** (`VK_KHR_push_descriptor`), aucun pool à gérer |
| setVertexBytes / setBytes | anneau d'upload host-visible par command buffer |
| Taille de threadgroup | constantes de spécialisation 0/1/2, une variante de pipeline par taille |
| Y de l'espace NDC (haut) | viewport à hauteur négative |

### Synchronisation (version simple)
Metal suit automatiquement les dépendances entre ressources. Ici :
- une barrière mémoire globale en tête de chaque command buffer et entre deux encodeurs ;
- une seule `VkQueue`, avec soumission dans l'ordre des commits.

C'est correct mais sous-optimal. Optimisation (phase 5) : suivre les accès par ressource.

### Camouflage
| Variable | Effet |
|---|---|
| `SNM_DEVICE_NAME` | nom du MTLDevice (défaut « NVIDIA GeForce RTX 5070 Ti ») |
| `SNM_CLAIM_METAL3=1` | annonce `MTLGPUFamilyMetal3`/`Common3` et argument buffers tier 2 |
| `SNM_ANY_DEVICE=1` | accepte un GPU Vulkan non NVIDIA (MoltenVK, pour les tests) |
| `SNM_FALLBACK=1` | si l'init échoue, renvoie le device Apple |
| `SNM_KEEP_SYSTEM_DEVICES=1` | `MTLCopyAllDevices` liste aussi les devices Apple |
| `SNM_DISABLE=1` | désactive l'interception |

**Par défaut, seul ce qui est implémenté est annoncé** (Common1/2, Mac2). Annoncer Metal 3
fait prendre aux applications des chemins (argument buffers, mesh shaders...) qui ne
sont pas tous implémentés : à utiliser en connaissance de cause.

Hors Metal (« À propos de ce Mac », Informations système) : le nom affiché vient de la
propriété `model` du périphérique PCI, réglable par OpenCore (`docs/opencore.md`).

### Injection : limites
- Les binaires protégés par SIP (apps système) ignorent `DYLD_INSERT_LIBRARIES`.
- Les apps avec « hardened runtime » l'ignorent aussi, sauf si elles ont l'entitlement
  `com.apple.security.cs.allow-dyld-environment-variables`.
- La library validation peut refuser une dylib signée ad hoc. Le contournement global
  (`amfi=0x80` en boot-arg, [MEM]) affaiblit fortement la sécurité. Réservez-le à une
  machine de test.

### Présentation à l'écran (TODO)
`CAMetalLayer` exige un MTLDevice Apple. Piste prévue : un `SNMDrawable` dont la texture est
recopiée (GPU → buffer host-visible → `IOSurface`) puis affichée en `CALayer.contents`.
C'est lent mais n'utilise que des API publiques. Prérequis : NVK fonctionnel.

## Niveau 2 (non commencé) : intégration système
Objectif : que **toutes** les applications et WindowServer voient la RTX sans injection.
Il faut :
1. une classe accélérateur côté kext (familles IOAccelerator/IOGPU, **privées**) ;
2. un bundle pilote Metal dans `/System/Library/Extensions` (volume scellé : root patch
   façon OCLP), chargé par Metal.framework d'après des propriétés IORegistry ;
3. l'implémentation de l'interface privée entre Metal.framework et le bundle.

Méthode : observation des bundles AMD existants sur macOS 26 (`nm -m`, `otool -ov`,
class-dump, `ioreg -l` sur une machine AMD). Chaque symbole utilisé doit être sourcé
par une observation documentée dans `docs/re-notes/` (à créer). **Rien n'est écrit tant
que ce n'est pas observé.**

## Tester sans la RTX
```sh
cd metal && make VULKAN_SDK=/chemin/VulkanSDK/macOS ARCH="-arch arm64"   # ou x86_64
make -C tests/triangle run    # référence Apple, puis SimpleNvMetal via MoltenVK
```

## Diagnostic du test triangle
- `TRIANGLE ÉCHEC` en passe 0, avec la base et la pointe inversées : la convention du
  viewport est fausse (voir `setViewport` dans SNMCommands.mm).
- Ligne « orientation » différente entre Apple et SimpleNvMetal : inverser `kSNMSwapWinding`
  dans SNMFormats.mm.
- `NON IMPLÉMENTÉ` dans les logs : méthode de protocole appelée et absente. À ajouter.
