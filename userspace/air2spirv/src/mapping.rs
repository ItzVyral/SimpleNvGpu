// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! Table de correspondance intrinsèque AIR -> construction SPIR-V.
//!
//! VIDE VOLONTAIREMENT. Chaque entrée doit être justifiée par une observation
//! `airdump` sur un shader MSL de référence (rangé dans tests/corpus/, à créer),
//! pas par un souvenir. Format prévu :
//!
//! ```text
//! Entry {
//!     air: "<nom exact relevé par airdump>",
//!     spirv: Lowering::Builtin(<BuiltIn SPIR-V>) | Lowering::GlslExt(<instr>) | Lowering::Op(<opcode>) | Lowering::Custom(fn),
//!     source: "tests/corpus/<fichier>.metal",
//! }
//! ```
//!
//! Catégories à couvrir, dans l'ordre (voir docs/air2spirv.md) :
//!   1. entrées/sorties d'étage : position, vertex_id, instance_id, attributs stage_in, couleur de sortie ;
//!   2. math : fonctions du namespace `metal::` -> GLSL.std.450 ;
//!   3. textures : sample/read/write/get_width... -> OpImageSample*/OpImageRead/OpImageWrite/OpImageQuerySize ;
//!   4. compute : thread_position_in_grid, threadgroup_position..., barrières -> OpControlBarrier ;
//!   5. atomiques, SIMD-group (-> GroupNonUniform*), argument buffers (Metal 3).

#[derive(Debug)]
pub enum Lowering {
    /// Lecture d'une variable BuiltIn SPIR-V (numéro de BuiltIn).
    Builtin(u32),
    /// Instruction étendue GLSL.std.450 (numéro d'instruction).
    GlslExt(u32),
    /// Opcode SPIR-V direct.
    Op(u16),
}

#[derive(Debug)]
pub struct Entry {
    pub air: &'static str,
    pub lowering: Lowering,
    pub source: &'static str,
}

pub static TABLE: &[Entry] = &[];

pub fn lookup(name: &str) -> Option<&'static Entry> {
    TABLE.iter().find(|e| e.air == name)
}
