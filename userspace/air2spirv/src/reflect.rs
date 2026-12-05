// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! Format de réflexion produit pour chaque fonction de shader : contrat avec la
//! couche Metal (metal/src/SNMPipeline.mm). Fichier `<fonction>.json` à côté de
//! `<fonction>.spv`.
//!
//! Convention de liaison (fixée ici, appliquée par le traducteur ET par la couche Metal) :
//!   - un seul set (0) pour tous les étages : Vulkan n'autorise qu'un set
//!     « push descriptor » par pipeline layout ;
//!   - buffer  [[buffer(n)]]  -> binding n       (n < 31), STORAGE_BUFFER ;
//!   - texture [[texture(n)]] -> binding 32 + n  (n < 16), SAMPLED_IMAGE ou STORAGE_IMAGE ;
//!   - sampler [[sampler(n)]] -> binding 48 + n  (n < 16), SAMPLER ;
//!   - étage fragment : + 64 sur toutes les liaisons ci-dessus ;
//!   - entrées de vertex [[stage_in]] -> Location = index d'attribut MTLVertexDescriptor ;
//!   - compute : taille de threadgroup en constantes de spécialisation 0, 1, 2
//!     (WorkgroupSize), fixées par la couche Metal à chaque dispatch.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stage { Vertex, Fragment, Kernel }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BindingKind { Buffer, Texture, StorageTexture, Sampler }

#[derive(Clone, Debug)]
pub struct Binding {
    pub kind: BindingKind,
    pub index: u32,   // index Metal (n)
}

pub const FRAGMENT_BINDING_OFFSET: u32 = 64;

impl Binding {
    pub fn set(&self) -> u32 { 0 }
    pub fn vk_binding(&self, stage: Stage) -> u32 {
        let base = match self.kind {
            BindingKind::Buffer => self.index,
            BindingKind::Texture | BindingKind::StorageTexture => 32 + self.index,
            BindingKind::Sampler => 48 + self.index,
        };
        if stage == Stage::Fragment { base + FRAGMENT_BINDING_OFFSET } else { base }
    }
}

#[derive(Clone, Debug)]
pub struct Reflection {
    pub name: String,
    pub stage: Stage,
    pub entry: String,
    pub bindings: Vec<Binding>,
}

impl Reflection {
    pub fn to_json(&self) -> String {
        let stage = match self.stage { Stage::Vertex => "vertex", Stage::Fragment => "fragment", Stage::Kernel => "kernel" };
        let b: Vec<String> = self.bindings.iter().map(|b| {
            let kind = match b.kind {
                BindingKind::Buffer => "buffer",
                BindingKind::Texture => "texture",
                BindingKind::StorageTexture => "storage_texture",
                BindingKind::Sampler => "sampler",
            };
            format!(r#"{{"kind":"{kind}","index":{},"set":{},"binding":{}}}"#,
                    b.index, b.set(), b.vk_binding(self.stage))
        }).collect();
        format!(r#"{{"name":"{}","stage":"{stage}","entry":"{}","bindings":[{}]}}"#,
                self.name, self.entry, b.join(","))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn json_shape() {
        let r = Reflection { name: "f".into(), stage: Stage::Fragment, entry: "main".into(),
                             bindings: vec![Binding { kind: BindingKind::Texture, index: 2 }] };
        assert_eq!(r.to_json(),
            r#"{"name":"f","stage":"fragment","entry":"main","bindings":[{"kind":"texture","index":2,"set":0,"binding":98}]}"#);
    }
}
