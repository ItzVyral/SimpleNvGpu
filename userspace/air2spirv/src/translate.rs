// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! Traduction AIR -> SPIR-V : STUB.
//!
//! Pipeline cible (docs/air2spirv.md) :
//!   1. charger le module (llvm_text pour l'analyse, ou LLVM via C API pour la réécriture) ;
//!   2. identifier les points d'entrée et leur étage grâce aux métadonnées nommées
//!      relevées par airdump ;
//!   3. pour chaque argument d'entrée, déterminer buffer/texture/sampler/stage_in
//!      et son index Metal (métadonnées d'argument : format à relever) -> reflect::Binding ;
//!   4. abaisser chaque appel `air.*` selon mapping::TABLE ; échec explicite si absent ;
//!   5. émettre le SPIR-V (Shader, Vulkan 1.3), au choix :
//!      - stratégie A : réécrire l'IR vers les conventions du backend SPIR-V de
//!        LLVM (triple spirv-unknown-vulkan1.3) et appeler llc ;
//!      - stratégie B : émetteur maison (rspirv) + structuration du CFG
//!        (OpSelectionMerge/OpLoopMerge obligatoires en Vulkan) ;
//!   6. valider avec spirv-val (SPIRV-Tools).

use crate::llvm_text::Module;
use crate::reflect::Reflection;

pub struct Output {
    pub reflection: Reflection,
    pub spirv: Vec<u32>,
}

#[derive(Debug)]
pub enum Error {
    NotImplemented(&'static str),
    UnknownIntrinsic(String),
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Error::NotImplemented(what) => write!(f, "non implémenté : {what}"),
            Error::UnknownIntrinsic(n) => write!(f, "intrinsèque AIR sans correspondance : {n}"),
        }
    }
}

/// Vérifie que toutes les intrinsèques `air.*` du module sont couvertes par la
/// table ; utile dès maintenant pour mesurer la couverture d'un corpus.
pub fn coverage(m: &Module) -> (Vec<String>, Vec<String>) {
    let mut known = Vec::new();
    let mut unknown = Vec::new();
    for name in m.declared.keys().filter(|n| n.starts_with("air.")) {
        if crate::mapping::lookup(name).is_some() { known.push(name.clone()) } else { unknown.push(name.clone()) }
    }
    (known, unknown)
}

pub fn translate(m: &Module) -> Result<Vec<Output>, Error> {
    let (_, unknown) = coverage(m);
    if let Some(first) = unknown.into_iter().next() {
        return Err(Error::UnknownIntrinsic(first));
    }
    Err(Error::NotImplemented("émission SPIR-V (étapes 2 à 6)"))
}
