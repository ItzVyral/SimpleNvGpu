# Contribuer à SimpleNvGpu

Merci de votre intérêt ! Les contributions sont les bienvenues : rapports de tests,
corrections, documentation, rétro-ingénierie sourcée, code.

## Avant tout
- Lisez le [README](README.md) et la [LICENSE.md](LICENSE.md) : projet **expérimental**, licence
  **non commerciale**. La mention « Copyright (c) 2026 ItzVyral » doit être conservée.
- En ouvrant une Pull Request, vous acceptez que votre contribution soit distribuée
  sous cette licence et vous garantissez en avoir le droit.

## Signaler un bug : ouvrir une Issue
Utilisez le modèle « Rapport de bug » et joignez **obligatoirement** :
1. le commit testé (`git rev-parse HEAD`) ; **le code doit être non modifié** (voir plus bas) ;
2. la version de macOS (`sw_vers`) et d'OpenCore ;
3. la sortie complète de `sh tools/snvg-status.sh` ;
4. les boot-args utilisés ;
5. en cas de kernel panic : le fichier `.panic` de `/Library/Logs/DiagnosticReports/` ;
6. pour une erreur de compilation : la sortie complète de `make`.

> **Code modifié localement = pas de support.** Si le kext ne fonctionne plus après une
> modification de votre part, aucune aide ne sera apportée. Reproduisez d'abord le
> problème sur le code officiel non modifié.

## Proposer une modification : Pull Request
1. Forkez le dépôt, créez une branche (`fix/...`, `feat/...`, `docs/...`).
2. Une PR = un sujet. Décrivez le **quoi**, le **pourquoi** et **comment c'est testé**.
3. La CI GitHub Actions doit passer (compilation du kext, des outils Rust et de la couche Metal).
4. Indiquez sur quel matériel et quelle version de macOS vous avez testé, ou « non testé ».

## Règles techniques (importantes)
- **N'inventez jamais un registre, une structure de firmware ou une API.** Toute valeur
  matérielle doit citer sa source (fichier et version d'open-gpu-kernel-modules, de
  nouveau, de Mesa, ou une observation documentée). Sinon, marquez-la `[UNK]` / `TODO`.
- Niveaux de confiance dans `NvRegs.hpp` : `[SRC]` (source citée), `[MEM]` (à vérifier),
  `[UNK]`. Une PR qui fait passer un registre de `[MEM]` à `[SRC]` avec la référence
  exacte est une excellente contribution.
- **Aucune écriture MMIO** hors de `NvMmio::wr32` (bloqué sans `-snvgwrite`).
- Toute nouvelle capacité risquée du kext doit être derrière un boot-arg et désactivée
  par défaut.
- Modifier l'ABI kext ↔ userspace : mettez à jour `SimpleNvShared.h`, `libsnvg/src/lib.rs`
  et le test `abi_sizes`, et incrémentez `SNVG_ABI_VERSION`.
- Rétro-ingénierie Apple : notes dans `docs/re-notes/`, avec la version de macOS et la
  méthode d'observation. Ne copiez jamais de code ou de binaire Apple ou NVIDIA.
- Ne committez **jamais** de firmware NVIDIA, de binaire Apple ni de fichier soumis à une
  licence incompatible.

## Style
- C++ (kext) : C++17 sans exceptions ni RTTI, préfixe des logs `SimpleNvGpu[...]`.
- Rust : `cargo fmt` et `cargo clippy` sans avertissement.
- Objective-C++ (Metal) : ARC, préfixe `SNM`.
- Commentaires et documentation en français (l'anglais est accepté).

## Où aider en priorité
1. Tester la phase 1 sur une RTX 50 et rapporter `snvg-status.sh`.
2. Séquence de boot GSP Blackwell (open-gpu-kernel-modules → `NvGsp::boot`).
3. Corpus `airdump` pour la table AIR → SPIR-V.
4. Backend `nvkmd/snvg` pour Mesa NVK.
