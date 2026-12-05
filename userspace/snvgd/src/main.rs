// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
//! snvgd — démon de démarrage SimpleNvGpu (lancé par launchd, root).
//!
//! 1. attend que le service SimpleNvGpu soit publié ;
//! 2. pousse les firmwares présents dans le dossier firmware (<type>.bin) ;
//! 3. appelle GspPrepare puis GspBoot ;
//! 4. logue l'état final (sortie standard -> fichier défini dans le plist launchd).
//!
//! Le kext doit tourner avec `snvgphase=2`. Tant que `NvGsp::boot()` est un stub,
//! l'étape 3 se termine par kIOReturnUnsupported : c'est attendu, le démon le dit
//! et sort avec le code 3.
//!
//! Usage : snvgd [--firmware-dir DIR] [--no-boot] [--info]

use std::path::PathBuf;
use std::process::ExitCode;
use std::thread::sleep;
use std::time::Duration;

use libsnvg::{Device, FwKind};

const DEFAULT_FW_DIR: &str = "/Library/Application Support/SimpleNvGpu/firmware";

struct Args {
    fw_dir: PathBuf,
    boot: bool,
    info_only: bool,
}

fn parse_args() -> Result<Args, String> {
    let mut a = Args { fw_dir: PathBuf::from(DEFAULT_FW_DIR), boot: true, info_only: false };
    let mut it = std::env::args().skip(1);
    while let Some(arg) = it.next() {
        match arg.as_str() {
            "--firmware-dir" => a.fw_dir = PathBuf::from(it.next().ok_or("--firmware-dir sans valeur")?),
            "--no-boot" => a.boot = false,
            "--info" => a.info_only = true,
            "-h" | "--help" => return Err("usage : snvgd [--firmware-dir DIR] [--no-boot] [--info]".into()),
            other => return Err(format!("argument inconnu : {other}")),
        }
    }
    Ok(a)
}

fn open_with_retry() -> Option<Device> {
    for attempt in 1..=30 {
        match Device::open() {
            Ok(d) => return Some(d),
            Err(e) => {
                if attempt == 1 || attempt % 10 == 0 {
                    println!("snvgd: service SimpleNvGpu indisponible ({e}), tentative {attempt}/30");
                }
                sleep(Duration::from_secs(1));
            }
        }
    }
    None
}

fn print_info(dev: &Device) {
    match dev.info() {
        Ok(i) => {
            println!("snvgd: PCI {:04x}:{:04x} chipset 0x{:03x} phase {} gsp_state {} fw_mask 0x{:x} irq {}",
                     i.vendor_id, i.device_id, i.chipset, i.phase, i.gsp_state, i.fw_loaded_mask, i.irq_count);
            if i.abi_version != libsnvg::ABI_VERSION {
                println!("snvgd: ATTENTION ABI kext {} != libsnvg {}", i.abi_version, libsnvg::ABI_VERSION);
            }
        }
        Err(e) => println!("snvgd: GetInfo échoué : {e}"),
    }
}

fn main() -> ExitCode {
    let args = match parse_args() {
        Ok(a) => a,
        Err(msg) => { eprintln!("{msg}"); return ExitCode::from(2); }
    };

    let Some(dev) = open_with_retry() else {
        println!("snvgd: abandon, kext absent ou accès refusé (root requis)");
        return ExitCode::from(1);
    };
    print_info(&dev);
    if args.info_only { return ExitCode::SUCCESS; }

    let mut uploaded = 0;
    for kind in FwKind::ALL {
        let path = args.fw_dir.join(format!("{}.bin", kind.name()));
        let Ok(data) = std::fs::read(&path) else { continue };
        match dev.upload_firmware(kind, &data) {
            Ok(()) => { println!("snvgd: {} envoyé ({} octets)", kind.name(), data.len()); uploaded += 1; }
            Err(e) => println!("snvgd: {} refusé : {e} (snvgphase=2 requis ?)", kind.name()),
        }
    }
    if uploaded == 0 {
        println!("snvgd: aucun firmware dans {} (attendu : gsp-rm.bin, ...)", args.fw_dir.display());
        return ExitCode::from(1);
    }

    if let Err(e) = dev.gsp_prepare() {
        println!("snvgd: GspPrepare échoué : {e} — voir log kernel (SimpleNvGpu[gsp])");
        return ExitCode::from(2);
    }
    println!("snvgd: GspPrepare OK");

    if args.boot {
        match dev.gsp_boot() {
            Ok(()) => println!("snvgd: GSP démarré"),
            Err(e) => {
                println!("snvgd: GspBoot : {e} (attendu tant que la séquence matérielle est un stub)");
                print_info(&dev);
                return ExitCode::from(3);
            }
        }
    }
    print_info(&dev);
    ExitCode::SUCCESS
}
