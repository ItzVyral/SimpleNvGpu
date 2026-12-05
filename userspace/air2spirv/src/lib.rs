// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! air2spirv — traduction des shaders Metal compilés (AIR) vers SPIR-V.
//!
//! AIR (Apple IR) est du bitcode LLVM : métadonnées nommées et appels à des
//! fonctions intrinsèques préfixées `air.`. Apple ne documente ni ces
//! intrinsèques ni le format des métadonnées. La démarche est donc :
//!
//!  1. **Découverte** (`airdump`, implémenté) : désassembler des .air produits
//!     par `xcrun metal -c` à partir de shaders MSL écrits pour l'occasion, et
//!     relever empiriquement chaque métadonnée et intrinsèque utilisée.
//!  2. **Table de correspondance** (`mapping.rs`, vide) : chaque entrée relie
//!     une intrinsèque observée à son équivalent SPIR-V, avec le shader MSL de
//!     référence qui la produit.
//!  3. **Traduction** (`translate.rs`, stub) : voir docs/air2spirv.md pour les
//!     deux stratégies (réécriture LLVM -> backend SPIR-V de LLVM, ou émetteur
//!     maison avec rspirv + structuration du CFG).
//!
//! Le format de réflexion (`reflect.rs`) est déjà fixé : c'est le contrat avec
//! la couche Metal (metal/src/SNMPipeline.mm).

pub mod llvm_text;
pub mod mapping;
pub mod reflect;
pub mod translate;
