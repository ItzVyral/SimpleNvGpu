// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! air2spirv — CLI de traduction (appelée par la couche Metal pour les .metallib).
//!
//!   air2spirv <entrée.air|.ll> -o <dossier>
//!     -> <dossier>/<fonction>.spv + <dossier>/<fonction>.json (réflexion)
//!
//! Tant que translate::translate est un stub, la commande échoue proprement :
//! la couche Metal se rabat alors sur SNM_SPIRV_DIR (SPIR-V fourni à la main).

use std::path::PathBuf;
use std::process::ExitCode;

use air2spirv::{llvm_text, translate};

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    let (input, outdir) = match args.as_slice() {
        [_, i, flag, o] if flag == "-o" => (PathBuf::from(i), PathBuf::from(o)),
        _ => { eprintln!("usage : air2spirv <entrée> -o <dossier>"); return ExitCode::from(2); }
    };
    let m = match llvm_text::load(&input) {
        Ok(m) => m,
        Err(e) => { eprintln!("air2spirv : {e}"); return ExitCode::from(1); }
    };
    match translate::translate(&m) {
        Ok(outputs) => {
            if let Err(e) = std::fs::create_dir_all(&outdir) { eprintln!("{e}"); return ExitCode::from(1); }
            for o in outputs {
                let bytes: Vec<u8> = o.spirv.iter().flat_map(|w| w.to_le_bytes()).collect();
                let base = outdir.join(&o.reflection.name);
                if std::fs::write(base.with_extension("spv"), bytes).is_err()
                    || std::fs::write(base.with_extension("json"), o.reflection.to_json()).is_err() {
                    eprintln!("écriture impossible dans {}", outdir.display());
                    return ExitCode::from(1);
                }
            }
            ExitCode::SUCCESS
        }
        Err(e) => { eprintln!("air2spirv : {e}"); ExitCode::from(3) }
    }
}
