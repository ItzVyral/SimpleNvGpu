// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! Lecture minimale de LLVM IR **textuel** (.ll), sans dépendre de LLVM.
//! Suffisant pour la découverte (airdump) : ce n'est pas un parseur complet.

use std::collections::BTreeMap;
use std::path::Path;
use std::process::Command;

#[derive(Debug, Default)]
pub struct Module {
    /// `!nom = !{...}` : métadonnées nommées (ex. celles qui commencent par `!air.`)
    pub named_metadata: BTreeMap<String, String>,
    /// `!42 = ...` : métadonnées numérotées (pour résoudre les références)
    pub numbered_metadata: BTreeMap<u32, String>,
    /// Fonctions définies : nom -> ligne de signature complète
    pub defined: BTreeMap<String, String>,
    /// Fonctions déclarées (externes) : nom -> ligne `declare`
    pub declared: BTreeMap<String, String>,
    /// Nombre d'appels par fonction appelée
    pub call_counts: BTreeMap<String, usize>,
    pub target_triple: Option<String>,
    pub data_layout: Option<String>,
}

/// Charge un module : `.ll` lu directement, sinon désassemblé avec `llvm-dis`
/// (variable d'environnement LLVM_DIS pour choisir le binaire).
/// ATTENTION : l'AIR produit par le compilateur Metal d'Apple peut utiliser une
/// version de bitcode que le llvm-dis upstream ne lit pas : c'est le premier
/// point à vérifier (docs/air2spirv.md, § Risques).
pub fn load(path: &Path) -> Result<Module, String> {
    let text = if path.extension().and_then(|e| e.to_str()) == Some("ll") {
        std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?
    } else {
        let tool = std::env::var("LLVM_DIS").unwrap_or_else(|_| "llvm-dis".into());
        let out = Command::new(&tool).arg(path).arg("-o").arg("-").output()
            .map_err(|e| format!("lancement de {tool} : {e}"))?;
        if !out.status.success() {
            return Err(format!("{tool} a échoué : {}", String::from_utf8_lossy(&out.stderr)));
        }
        String::from_utf8(out.stdout).map_err(|e| e.to_string())?
    };
    Ok(parse(&text))
}

pub fn parse(text: &str) -> Module {
    let mut m = Module::default();
    for raw in text.lines() {
        let line = raw.trim();
        if let Some(rest) = line.strip_prefix("target triple = ") {
            m.target_triple = Some(rest.trim_matches('"').to_string());
        } else if let Some(rest) = line.strip_prefix("target datalayout = ") {
            m.data_layout = Some(rest.trim_matches('"').to_string());
        } else if line.starts_with('!') {
            if let Some((lhs, rhs)) = line.split_once(" = ") {
                let name = &lhs[1..];
                if let Ok(n) = name.parse::<u32>() {
                    m.numbered_metadata.insert(n, rhs.to_string());
                } else {
                    m.named_metadata.insert(name.to_string(), rhs.to_string());
                }
            }
        } else if line.starts_with("define ") {
            if let Some(name) = function_name(line) { m.defined.insert(name, line.to_string()); }
        } else if line.starts_with("declare ") {
            if let Some(name) = function_name(line) { m.declared.insert(name, line.to_string()); }
        }
        // Appels : `call ... @nom(` n'importe où dans la ligne.
        let mut rest = line;
        while let Some(pos) = rest.find("call ") {
            rest = &rest[pos + 5..];
            if let Some(at) = rest.find('@') {
                let after = &rest[at + 1..];
                let end = after.find('(').unwrap_or(after.len());
                let callee = after[..end].trim_matches('"').to_string();
                if !callee.is_empty() { *m.call_counts.entry(callee).or_default() += 1; }
            }
        }
    }
    m
}

/// Extrait `nom` de `define ... @nom(...)` ou `declare ... @"nom"(...)`.
fn function_name(line: &str) -> Option<String> {
    let at = line.find('@')?;
    let after = &line[at + 1..];
    let end = after.find('(')?;
    Some(after[..end].trim_matches('"').to_string())
}

/// Références `!N` contenues dans une valeur de métadonnée.
pub fn metadata_refs(value: &str) -> Vec<u32> {
    let mut v = Vec::new();
    let b = value.as_bytes();
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'!' {
            let start = i + 1;
            let mut j = start;
            while j < b.len() && b[j].is_ascii_digit() { j += 1; }
            if j > start { if let Ok(n) = value[start..j].parse() { v.push(n); } }
            i = j.max(i + 1);
        } else {
            i += 1;
        }
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_basic_module() {
        let ir = r#"
target triple = "air64-apple-macosx26.0.0"
define void @vmain(ptr addrspace(1) %0) {
  %r = call float @air.example.intrinsic(float 1.0)
  ret void
}
declare float @air.example.intrinsic(float)
!air.vertex = !{!3}
!3 = !{ptr @vmain, !4}
"#;
        let m = parse(ir);
        assert_eq!(m.target_triple.as_deref(), Some("air64-apple-macosx26.0.0"));
        assert!(m.defined.contains_key("vmain"));
        assert!(m.declared.contains_key("air.example.intrinsic"));
        assert_eq!(m.call_counts.get("air.example.intrinsic"), Some(&1));
        assert!(m.named_metadata.contains_key("air.vertex"));
        assert_eq!(metadata_refs("!{ptr @vmain, !4, !12}"), vec![4, 12]);
    }
}
