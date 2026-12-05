# air2spirv : shaders Metal (AIR) → SPIR-V

## Le problème
Les applications Metal livrent des shaders compilés en **.metallib** : un conteneur
(format non documenté par Apple) de modules **AIR**. Un module AIR est du **bitcode LLVM**
contenant des appels à des intrinsèques `air.*` et des métadonnées décrivant les points
d'entrée et leurs arguments. Ni ces intrinsèques ni ces métadonnées ne sont documentées.

Aucun traducteur AIR → SPIR-V n'existe à ma connaissance. MoltenVK et SPIRV-Cross font
le chemin inverse (SPIR-V → MSL) : ils servent de référence pour les correspondances
de concepts, pas de code réutilisable.

## Démarche (sans rien inventer)

### 1. Corpus et découverte : `airdump` (implémenté)
```sh
xcrun -sdk macosx metal -c corpus/math.metal -o build/math.air
LLVM_DIS=/opt/homebrew/opt/llvm/bin/llvm-dis airdump build/math.air > notes/math.txt
```
`airdump` liste le triple, les métadonnées nommées développées, les fonctions définies,
chaque intrinsèque `air.*` avec son nombre d'appels, et la couverture de `mapping.rs`.
On écrit un shader MSL par fonctionnalité (`tests/corpus/*.metal`, à créer) et on note
ce qui apparaît.

**Risque n°1** : `llvm-dis` upstream peut refuser le bitcode d'Apple (version de LLVM ou
enregistrements propres à Apple). À tester en premier. Plan B : un lecteur de bitcode
dédié (format de conteneur bitstream LLVM, documenté par LLVM).

### 2. Table de correspondance (`src/mapping.rs`, vide)
Chaque entrée = intrinsèque observée → construction SPIR-V, avec le shader source qui la
produit. Ordre : entrées/sorties d'étage, math (GLSL.std.450), textures, compute et
barrières, atomiques, SIMD-group, argument buffers.

### 3. Traduction (`src/translate.rs`, stub)
- **Stratégie A** : réécrire le module LLVM (intrinsèques AIR → conventions du backend
  SPIR-V de LLVM, triple `spirv-unknown-vulkan1.3`), puis `llc`. On profite de la
  structuration du CFG de LLVM. Ça dépend de la maturité de ce backend pour les étages
  graphiques : TODO(vérifier).
- **Stratégie B** : émetteur maison (crate `rspirv`) avec structuration du flot de
  contrôle (merge blocks obligatoires en SPIR-V Vulkan). Plus de travail, mais plus de
  contrôle.

### 4. Réflexion (implémentée : `src/reflect.rs`)
Contrat fixé avec la couche Metal :
```json
{"name":"vertex_main","stage":"vertex","entry":"main",
 "bindings":[{"kind":"buffer","index":0,"set":0,"binding":0}]}
```
`kind` : `buffer` | `texture` | `storage_texture` | `sampler`. Convention : un seul set (0),
car Vulkan n'autorise qu'un set « push descriptor » par pipeline layout ; binding = n, 32+n ou
48+n, plus 64 pour l'étage fragment.

### 5. Particularités à traiter
- `dispatchThreads` (grille non uniforme) : injecter un test de bornes sur
  `thread_position_in_grid`.
- `[[instance_id]]` Metal vs `gl_InstanceIndex` Vulkan (qui inclut `firstInstance`) :
  soustraire `BaseInstance`.
- Y de la position de sortie : déjà compensé par le viewport inversé, ne rien faire
  dans le shader.
- Conteneur `.metallib` : lecture du format à rétro-documenter (en-tête, table des
  fonctions, offsets des modules). En attendant, la couche Metal accepte des `.air`/`.ll`.

## Contournement immédiat : `SNM_SPIRV_DIR`
Pour tester la chaîne sans traducteur, on fournit `<fonction>.spv` (GLSL compilé avec
`glslangValidator -V`) et `<fonction>.json` dans un dossier. Exemple :
`metal/tests/triangle/`.
