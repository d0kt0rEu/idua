//! pwpm, the Idua package manager.
//! For now: -b (pack), -i (install), -l (list), -o (owner of a file).

mod archive;
mod db;
mod install;
mod map;
mod payload;
mod pkgdef;
mod ui;

use pkgdef::{ListResult, PkgDef};
use std::path::Path;
use std::{env, fs, process};
use ui::{Style, Ui, Work};

const USAGE: &str = "usage:
  pwpm -b <dir>/.pwpm/pkg.def [--repo]     pack a package folder
  pwpm -i <file>.pkg.tar.zst [--overwrite] install a package
  pwpm -l                                  list installed packages
  pwpm -o <path>                           which package owns a file
options:
  --root <dir>       work on the system in <dir> instead of / (for -i, -l, -o)
  --progress map|bars|classic";

/// zstd levels, as Arch does it. Packages you build for yourself (the LFS
/// system, a kernel) rarely leave your machine, so they pack fast. Packages for
/// the repo are downloaded many times, so CI packs those small with --repo.
/// Both are reproducible: same level, same bytes, on any machine.
const LEVEL_LOCAL: i32 = 3; // zstd's own default; what makepkg uses for local builds
const LEVEL_REPO: i32 = 19; // the highest level that doesn't need more memory to unpack

/// What the command line asked for.
enum Action<'a> {
    Build(&'a str),
    Install(&'a str),
    List,
    Owner(&'a str),
}

struct Options<'a> {
    action: Action<'a>,
    style: Style,
    level: i32,
    root: &'a str,
    overwrite: bool,
}

/// zstd level 19 needs roughly this much memory per thread.
const MB_PER_THREAD: u64 = 80;

/// How many threads to work with. Fits any machine:
/// - all CPU threads but one, so the system always has one to itself
///   (measured on a 16-thread laptop: 15 threads packed 30% faster than 7)
/// - no more than a quarter of the free memory, at 80 MB per thread
/// - at least 1, at most 16
///
/// The map doesn't need a thread of its own: drawn once a second while
/// packing, it measured 0.0% slower than no output at all (bench.sh, 500 MB).
///
/// PWPM_JOBS=N overrides all of this, for testing.
pub fn workers() -> usize {
    if let Some(n) = env::var("PWPM_JOBS").ok().and_then(|v| v.parse::<usize>().ok()) {
        return n.max(1);
    }
    let threads = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
    let by_threads = threads.saturating_sub(1);
    let by_memory = match free_memory_mb() {
        Some(mb) => (mb / 4 / MB_PER_THREAD) as usize,
        None => by_threads, // couldn't tell: go by threads alone
    };
    by_threads.min(by_memory).clamp(1, 16)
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
    let Some(opts) = parse_args(&args) else {
        eprintln!("{USAGE}");
        process::exit(2);
    };
    let mut ui = Ui::new(opts.style);
    let root = Path::new(opts.root);
    // Every step returns Result, so one place handles every error.
    let result = match opts.action {
        Action::Build(path) => build(Path::new(path), opts.level, &mut ui),
        Action::Install(file) => install::install(Path::new(file), root, opts.overwrite, &mut ui),
        Action::List => list(root),
        Action::Owner(path) => owner(root, path),
    };
    if let Err(e) = result {
        ui.fail(&e);
        process::exit(1);
    }
}

/// Read the command line. Options can come in any order.
fn parse_args(args: &[String]) -> Option<Options<'_>> {
    let mut action = None;
    let mut style = Style::Map; // the default, as designed
    let mut level = LEVEL_LOCAL;
    let mut root = "/";
    let mut overwrite = false;
    let mut i = 0;
    while i < args.len() {
        let next = args.get(i + 1).map(|s| s.as_str());
        let mut takes_value = true;
        match args[i].as_str() {
            "-b" | "--build" => action = Some(Action::Build(next?)),
            "-i" | "--install" => action = Some(Action::Install(next?)),
            "-o" | "--owns" => action = Some(Action::Owner(next?)),
            "-l" | "--list" => {
                action = Some(Action::List);
                takes_value = false;
            }
            "--progress" => style = Style::parse(next?)?,
            "--root" => root = next?,
            "--repo" => {
                level = LEVEL_REPO;
                takes_value = false;
            }
            "--overwrite" => {
                overwrite = true;
                takes_value = false;
            }
            _ => return None,
        }
        i += if takes_value { 2 } else { 1 };
    }
    Some(Options { action: action?, style, level, root, overwrite })
}

/// pwpm -l: every installed package, with its version.
fn list(root: &Path) -> Result<(), String> {
    let db = db::Db::open(root)?;
    for name in db.installed()? {
        let def: PkgDef = toml::from_str(&db.pkgdef(&name)?).map_err(|e| format!("{name}: {e}"))?;
        println!("{} {}-{}", name, def.package.version, def.package.release);
    }
    Ok(())
}

/// pwpm -o <path>: which package owns it. Takes /usr/bin/x or usr/bin/x.
fn owner(root: &Path, path: &str) -> Result<(), String> {
    let db = db::Db::open(root)?;
    let rel = path.trim_start_matches('/');
    match db.owners()?.get(rel) {
        Some(name) => {
            println!("/{rel} is owned by {name}");
            Ok(())
        }
        None => Err(format!("/{rel} is not owned by any package")),
    }
}

/// pwpm -b: check the package folder, hash it, write or verify the file list, pack it.
fn build(path: &Path, level: i32, ui: &mut Ui) -> Result<(), String> {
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
    payload::check_setuid(&entries, &def.install.setuid)?;
    let total: u64 = entries.iter().map(|e| e.size).sum();
    ui.done(&format!("found {} entries", entries.len()), &ui::size(total));

    // 3. Hash every file. From here on the map shows the package's bytes.
    let mut work = Work::new(entries.iter().map(|e| e.size).collect(), &def.package.name, ui::Mode::Build);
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
    archive::write(root, &def.meta_files(), &entries, Path::new(&out), level, ui, &mut work)?;
    let size = fs::metadata(&out).map(|m| m.len()).unwrap_or(0);
    ui.done("hashed every file", &list_msg);
    ui.done_with_map(&format!("packed {out}"), &ui::size(size), &work);
    Ok(())
}
