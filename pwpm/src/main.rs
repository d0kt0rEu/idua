//! pwpm, the Idua package manager.
//! For now: pwpm -b <dir>/.pwpm/pkg.def [--progress map|bars|classic]

mod archive;
mod map;
mod payload;
mod pkgdef;
mod ui;

use pkgdef::{ListResult, PkgDef};
use std::path::Path;
use std::{env, fs, process};
use ui::{Style, Ui, Work};

const USAGE: &str = "usage: pwpm -b <dir>/.pwpm/pkg.def [--progress map|bars|classic]";

/// How many threads to work with: all cores but one, at most 8. The spare core
/// keeps the desktop responsive, and the cap keeps zstd's memory use in check
/// (level 19 needs roughly 80 MB per thread).
pub fn workers() -> usize {
    let cores = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
    cores.saturating_sub(1).clamp(1, 8)
}

fn main() {
    // Run at low priority (nice 10), like a background job. Threads started
    // later, including zstd's, inherit it, so the rest of the system stays
    // smooth while pwpm uses the CPU. `unsafe` because it calls the C library
    // directly; this call can't break memory, and if it fails we just carry on.
    unsafe {
        libc::setpriority(libc::PRIO_PROCESS, 0, 10);
    }

    let args: Vec<String> = env::args().skip(1).collect();
    let (path, style) = match parse_args(&args) {
        Some(x) => x,
        None => {
            eprintln!("{USAGE}");
            process::exit(2);
        }
    };
    let mut ui = Ui::new(style);
    // Every step returns Result, so one place handles every error.
    if let Err(e) = build(Path::new(path), &mut ui) {
        ui.fail(&e);
        process::exit(1);
    }
}

/// -b <path>, and optionally --progress <style>, in either order.
fn parse_args(args: &[String]) -> Option<(&str, Style)> {
    let mut path = None;
    let mut style = Style::Map; // the default, as designed
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "-b" | "--build" => path = Some(args.get(i + 1)?.as_str()),
            "--progress" => style = Style::parse(args.get(i + 1)?)?,
            _ => return None,
        }
        i += 2;
    }
    Some((path?, style))
}

/// pwpm -b: check the package folder, hash it, write or verify the file list, pack it.
fn build(path: &Path, ui: &mut Ui) -> Result<(), String> {
    // pkg.def must sit in a folder called .pwpm
    let meta_dir = match path.parent() {
        Some(d) if d.file_name().is_some_and(|n| n == ".pwpm") => d,
        _ => return Err("pkg.def must be inside a .pwpm/ folder".to_string()),
    };
    // The package root is the folder that holds .pwpm/
    let root = match meta_dir.parent() {
        Some(p) if !p.as_os_str().is_empty() => p,
        _ => Path::new("."),
    };

    // 1. pkg.def and .pwpm/
    let def = PkgDef::load(path)?;
    pkgdef::check_meta_dir(meta_dir, &def)?;
    ui.done(&def.label(), "pkg.def ok");

    // 2. Walk the payload: names, types, sizes. Quick, so a spinner is enough.
    ui.begin();
    let mut entries = payload::scan(root, ui)?;
    let total: u64 = entries.iter().map(|e| e.size).sum();
    ui.done(&format!("found {} entries", entries.len()), &ui::size(total));

    // 3. Hash every file. From here on the map shows the package's bytes.
    let mut work = Work::new(entries.iter().map(|e| e.size).collect(), &def.package.name);
    ui.begin();
    payload::hash_all(root, &mut entries, ui, &mut work)?;

    // 4. The file list
    let tsv: String = entries.iter().map(|e| e.to_tsv() + "\n").collect();
    let list = meta_dir.join(&def.meta.files);
    let list_msg = match pkgdef::write_or_verify(&list, &tsv)? {
        ListResult::Wrote => format!("wrote .pwpm/{}", def.meta.files),
        ListResult::Matches => format!(".pwpm/{} matches", def.meta.files),
    };

    // 5. The archive
    let out = def.archive_name();
    archive::write(root, &def.meta_files(), &entries, Path::new(&out), ui, &mut work)?;
    let size = fs::metadata(&out).map(|m| m.len()).unwrap_or(0);
    ui.done("hashed every file", &list_msg);
    ui.done_with_map(&format!("packed {out}"), &ui::size(size), &work);
    Ok(())
}