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

/// zstd level 19 needs roughly this much memory per thread.
const MB_PER_THREAD: u64 = 80;

/// How many threads to work with. Fits any machine:
/// - one per real core, minus one. A core running two threads (SMT /
///   Hyper-Threading) packs barely faster than with one, but runs hotter,
///   and on a laptop the heat slows everything down.
/// - no more than a quarter of the free memory, at 80 MB per thread
/// - at least 1, at most 16
///
/// PWPM_JOBS=N overrides all of this, for testing.
pub fn workers() -> usize {
    if let Some(n) = env::var("PWPM_JOBS").ok().and_then(|v| v.parse::<usize>().ok()) {
        return n.max(1);
    }
    let threads = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
    let cores = real_cores().unwrap_or(threads);
    let by_cores = cores.saturating_sub(1);
    let by_memory = match free_memory_mb() {
        Some(mb) => (mb / 4 / MB_PER_THREAD) as usize,
        None => by_cores, // couldn't tell: go by cores alone
    };
    by_cores.min(by_memory).clamp(1, 16)
}

/// Real cores, not threads. Linux lists, for every CPU thread, which threads
/// share its core ("0,8" or "0-1"); counting the different lists counts cores.
fn real_cores() -> Option<usize> {
    let mut cores = std::collections::HashSet::new();
    for entry in fs::read_dir("/sys/devices/system/cpu").ok()? {
        let name = entry.ok()?.file_name().into_string().ok()?;
        // cpu0, cpu1, ... (skip cpufreq, cpuidle and friends)
        if name.starts_with("cpu") && name[3..].chars().all(|c| c.is_ascii_digit()) && name.len() > 3 {
            let path = format!("/sys/devices/system/cpu/{name}/topology/core_cpus_list");
            if let Ok(list) = fs::read_to_string(path) {
                cores.insert(list.trim().to_string());
            }
        }
    }
    if cores.is_empty() { None } else { Some(cores.len()) }
}

/// Free memory in MB, from the "MemAvailable:  12345678 kB" line of /proc/meminfo.
fn free_memory_mb() -> Option<u64> {
    let info = std::fs::read_to_string("/proc/meminfo").ok()?;
    let line = info.lines().find(|l| l.starts_with("MemAvailable:"))?;
    let kb: u64 = line.split_whitespace().nth(1)?.parse().ok()?;
    Some(kb / 1024)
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