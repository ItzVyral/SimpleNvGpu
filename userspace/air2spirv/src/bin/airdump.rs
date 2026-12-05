// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! airdump — inventaire d'un fichier AIR (.air ou .ll) pour construire la table
//! de correspondance AIR -> SPIR-V.
//!
//!   xcrun -sdk macosx metal -c shader.metal -o shader.air
//!   airdump shader.air            # nécessite llvm-dis (ou LLVM_DIS=/chemin)
//!   airdump shader.ll             # IR textuel déjà désassemblé
//!
//! Affiche : triple, data layout, métadonnées nommées (développées sur un niveau),
//! fonctions définies, intrinsèques `air.*` appelées et leur couverture.

use std::path::PathBuf;
use std::process::ExitCode;

use air2spirv::{llvm_text, translate};

fn main() -> ExitCode {
    let Some(path) = std::env::args().nth(1).map(PathBuf::from) else {
        eprintln!("usage : airdump <fichier.air|fichier.ll>");
        return ExitCode::from(2);
    };
    let m = match llvm_text::load(&path) {
        Ok(m) => m,
        Err(e) => { eprintln!("airdump : {e}"); return ExitCode::from(1); }
    };

    println!("# {}", path.display());
    println!("triple     : {}", m.target_triple.as_deref().unwrap_or("?"));
    println!("datalayout : {}", m.data_layout.as_deref().unwrap_or("?"));

    println!("\n## Métadonnées nommées");
    for (name, value) in &m.named_metadata {
        println!("!{name} = {value}");
        for r in llvm_text::metadata_refs(value) {
            if let Some(v) = m.numbered_metadata.get(&r) {
                println!("    !{r} = {v}");
                for r2 in llvm_text::metadata_refs(v) {
                    if let Some(v2) = m.numbered_metadata.get(&r2) {
                        println!("        !{r2} = {v2}");
                    }
                }
            }
        }
    }

    println!("\n## Fonctions définies");
    for sig in m.defined.values() { println!("{sig}"); }

    println!("\n## Intrinsèques air.* (appels)");
    for (name, count) in m.call_counts.iter().filter(|(n, _)| n.starts_with("air.")) {
        let decl = m.declared.get(name).map(String::as_str).unwrap_or("");
        println!("{count:5}  {name}\n       {decl}");
    }

    println!("\n## Autres appels externes");
    for (name, count) in m.call_counts.iter().filter(|(n, _)| !n.starts_with("air.") && !m.defined.contains_key(*n)) {
        println!("{count:5}  {name}");
    }

    let (known, unknown) = translate::coverage(&m);
    println!("\n## Couverture de mapping.rs : {} connues, {} inconnues", known.len(), unknown.len());
    for u in unknown { println!("  manquante : {u}"); }
    ExitCode::SUCCESS
}
