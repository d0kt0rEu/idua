//! pwpm, the Idua package manager.
//! -b pack, -i install (a file, or a package from the repo), -U update,
//! -y refresh the repo index, -f find, -q query, -l list, -o owner of a file.
//! For the repo's publisher: --keygen, --index (repo.rs, sign.rs).

mod archive;
mod db;
mod install;
mod map;
mod payload;
mod pkgdef;
mod repo;
mod sign;
mod ui;
mod version;

use pkgdef::{ListResult, PkgDef};
use std::path::{Path, PathBuf};
use std::{env, fs, process};
use ui::{Style, Ui, Work};

/// Every option parse_args takes.
const KNOWN: [&str; 29] = [
    "-b", "--build", "-i", "--install", "-U", "--update", "-Ua", "-Us", "-Uas", "-Usa", "-y", "--refresh",
    "-f", "--find", "-q", "--query", "-o", "--owns", "-l", "--list", "--keygen", "--index", "--key", "--files",
    "--root", "--progress", "--repo", "--overwrite", "--merge",
];

const USAGE: &str = "usage:
  pwpm -i <name>...                        install packages from the repo, with what they need
  pwpm -i <file>.pkg.tar.zst [--overwrite] install a package file
  pwpm -U [<name>...]                      update these packages; none named: all but the system's
  pwpm -Us                                 update the system: base, kernel, firmware, pwpm
  pwpm -Uas                                update everything
  pwpm -y                                  refresh the repo index (-i and -U do it themselves)
  pwpm -f <text>                           find packages in the repo
  pwpm -q <name>                           a package's versions, license, dependencies
  pwpm -l [<name>]                         list installed packages, or one package's files
  pwpm -o <path>                           which package owns a file
  pwpm -b <dir>/.pwpm/pkg.def [--repo]     pack a package folder
publishing the repo:
  pwpm --keygen <file>                     new signing key: <file> (secret) and its .pub
  pwpm --index <dir> --key <file> --files <url> [--merge <index.toml>]
                                           sign <dir>/index.toml for the packages in <dir>
                                           (and those of the index merged in)
options:
  --root <dir>       work on the system in <dir> instead of /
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
    Install(Vec<&'a str>),
    Update(Vec<&'a str>, Scope),
    Refresh,
    Find(&'a str),
    Query(&'a str),
    List(Option<&'a str>),
    Owner(&'a str),
    Keygen(&'a str),
    Index(&'a str),
}

/// Which installed packages -U looks at when none are named.
#[derive(Clone, Copy)]
struct Scope {
    others: bool, // packages added on top of the system (curl, git): -U, -Ua
    system: bool, // the system itself (base, kernel, firmware, pwpm): -Us
}

struct Options<'a> {
    action: Action<'a>,
    style: Style,
    level: i32,
    root: &'a str,
    overwrite: bool,
    key: Option<&'a str>,
    files: Option<&'a str>,
    merge: Option<&'a str>,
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
        // Name the word that didn't fit, then the usage.
        if let Some(bad) = args.iter().find(|a| a.starts_with('-') && !KNOWN.contains(&a.as_str())) {
            eprintln!("pwpm: there's no option {bad}\n");
        }
        eprintln!("{USAGE}");
        process::exit(2);
    };
    let mut ui = Ui::new(opts.style);
    let root = Path::new(opts.root);
    // Installing, updating and refreshing change the system: say so up front,
    // instead of failing halfway on a permission error.
    if matches!(opts.action, Action::Install(_) | Action::Update(..) | Action::Refresh) && !writable(root) {
        ui.fail(&format!("this changes the system, so it needs root: sudo pwpm {}", args.join(" ")));
        process::exit(1);
    }
    // Every step returns Result, so one place handles every error.
    let result = match opts.action {
        Action::Build(path) => build(Path::new(path), opts.level, &mut ui),
        Action::Install(args) => install_args(&args, root, opts.overwrite, &mut ui),
        Action::Update(names, scope) => update(&names, scope, root, &mut ui),
        Action::Refresh => repo::refresh(root, &mut ui).map(|_| ()),
        Action::Find(text) => find(root, text, &mut ui),
        Action::Query(name) => query(root, name, &mut ui),
        Action::List(None) => list(root),
        Action::List(Some(name)) => list_files(root, name),
        Action::Owner(path) => owner(root, path),
        Action::Keygen(path) => sign::keygen(Path::new(path)),
        Action::Index(dir) => match (opts.key, opts.files) {
            (Some(key), Some(files)) => repo::make_index(Path::new(dir), Path::new(key), files, opts.merge.map(Path::new), &mut ui),
            _ => Err("--index needs --key <secret key> and --files <url the packages are under>".to_string()),
        },
    };
    if let Err(e) = result {
        ui.fail(&e);
        process::exit(1);
    }
}

/// Can we change the system under `root`? (pwpm's database folder, or the
/// root itself on a system pwpm hasn't touched yet)
fn writable(root: &Path) -> bool {
    use std::os::unix::ffi::OsStrExt;
    let dir = root.join("var/lib/pwpm");
    let dir = if dir.is_dir() { dir } else { root.to_path_buf() };
    let Ok(c) = std::ffi::CString::new(dir.as_os_str().as_bytes()) else { return false };
    // access() asks the kernel, so it's right for root, groups and read-only mounts alike.
    unsafe { libc::access(c.as_ptr(), libc::W_OK) == 0 }
}

/// Read the command line. Options can come in any order.
fn parse_args(args: &[String]) -> Option<Options<'_>> {
    let mut action = None;
    let mut style = Style::Map; // the default, as designed
    let mut level = LEVEL_LOCAL;
    let mut root = "/";
    let mut overwrite = false;
    let mut key = None;
    let mut files = None;
    let mut merge = None;
    // The words after args[i] up to the next option: -i a b c
    let words = |i: usize| -> Vec<&str> {
        args[i + 1..].iter().take_while(|a| !a.starts_with('-')).map(|s| s.as_str()).collect()
    };
    let mut i = 0;
    while i < args.len() {
        let next = args.get(i + 1).map(|s| s.as_str());
        let mut takes_value = true;
        match args[i].as_str() {
            "-b" | "--build" => action = Some(Action::Build(next?)),
            "-i" | "--install" => {
                let w = words(i);
                if w.is_empty() {
                    return None;
                }
                takes_value = false;
                i += w.len();
                action = Some(Action::Install(w));
            }
            "-U" | "--update" | "-Ua" | "-Us" | "-Uas" | "-Usa" => {
                let flag = args[i].as_str();
                let scope = match flag {
                    "-Us" => Scope { others: false, system: true },
                    "-Uas" | "-Usa" => Scope { others: true, system: true },
                    _ => Scope { others: true, system: false },
                };
                let w = words(i);
                if !w.is_empty() && flag != "-U" && flag != "--update" {
                    return None; // -Ua/-Us pick the packages themselves
                }
                takes_value = false;
                i += w.len();
                action = Some(Action::Update(w, scope));
            }
            "-y" | "--refresh" => {
                action = Some(Action::Refresh);
                takes_value = false;
            }
            "-f" | "--find" => action = Some(Action::Find(next?)),
            "-q" | "--query" => action = Some(Action::Query(next?)),
            "-o" | "--owns" => action = Some(Action::Owner(next?)),
            "-l" | "--list" => {
                let w = words(i);
                if w.len() > 1 {
                    return None;
                }
                takes_value = !w.is_empty();
                action = Some(Action::List(w.first().copied()));
            }
            "--keygen" => action = Some(Action::Keygen(next?)),
            "--index" => action = Some(Action::Index(next?)),
            "--key" => key = Some(next?),
            "--files" => files = Some(next?),
            "--merge" => merge = Some(next?),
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
    Some(Options { action: action?, style, level, root, overwrite, key, files, merge })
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

/// pwpm -l <name>: every path a package installed (folders end in /).
fn list_files(root: &Path, name: &str) -> Result<(), String> {
    let db = db::Db::open(root)?;
    if !db.is_installed(name) {
        return Err(format!("{name} is not installed"));
    }
    for f in db.files(name)? {
        let slash = if f.kind == 'd' { "/" } else { "" };
        println!("/{}{slash}", f.path);
    }
    Ok(())
}

/// pwpm -i: files are installed as they are; names come from the repo, with
/// whatever they need that isn't installed yet.
fn install_args(args: &[&str], root: &Path, overwrite: bool, ui: &mut Ui) -> Result<(), String> {
    let is_file = |a: &&str| a.ends_with(".pkg.tar.zst") || a.contains('/') || Path::new(a).is_file();
    let (files, names): (Vec<&str>, Vec<&str>) = args.iter().copied().partition(is_file);
    let paths: Vec<PathBuf> = files.iter().map(PathBuf::from).collect();
    install_all(&paths, root, overwrite, ui)?;
    if names.is_empty() {
        return Ok(());
    }
    let index = repo::refresh_or_stored(root, ui)?;
    let names: Vec<String> = names.iter().map(|s| s.to_string()).collect();
    run_plan(&index, root, &names, overwrite, ui)
}

/// Install package files in order, then run their install scripts: every
/// package is in place before any script runs (and the scripts of the ones
/// that did install still run if a later one fails).
fn install_all(paths: &[PathBuf], root: &Path, overwrite: bool, ui: &mut Ui) -> Result<(), String> {
    let mut pending = Vec::new();
    let mut result = Ok(());
    for p in paths {
        match install::install(p, root, overwrite, ui) {
            Ok(Some(s)) => pending.push(s),
            Ok(None) => {}
            Err(e) => {
                result = Err(e);
                break;
            }
        }
    }
    let scripts = install::run_pending(root, &pending, ui);
    result.and(scripts)
}

/// pwpm -U [names]: newer versions from the repo. With no names, the
/// packages in scope; system packages (the repo marks them) only with -Us,
/// because they're the ones that need care: a kernel, the C library.
fn update(names: &[&str], scope: Scope, root: &Path, ui: &mut Ui) -> Result<(), String> {
    let index = repo::refresh_or_stored(root, ui)?;
    let db = db::Db::open(root)?;
    let names: Vec<String> = if names.is_empty() {
        let all = repo::upgradable(&index, &db)?;
        let is_system = |n: &String| index.get(n).is_some_and(|e| e.system);
        let (system, others): (Vec<String>, Vec<String>) = all.into_iter().partition(is_system);
        let mut todo = Vec::new();
        if scope.others {
            todo.extend(others);
        }
        if scope.system {
            todo.extend(system.iter().cloned());
        } else if !system.is_empty() {
            ui.done(
                &format!("{} system update{} waiting: {}", system.len(), if system.len() == 1 { "" } else { "s" }, system.join(" ")),
                "sudo pwpm -Us installs them",
            );
        }
        if todo.is_empty() {
            let waiting = !scope.system && !system.is_empty();
            ui.done(if waiting { "nothing else to update" } else { "everything is up to date" }, "");
            return Ok(());
        }
        todo
    } else {
        for n in names {
            if !db.is_installed(n) {
                return Err(format!("{n} is not installed (pwpm -i {n} installs it)"));
            }
        }
        names.iter().map(|s| s.to_string()).collect()
    };
    run_plan(&index, root, &names, false, ui)
}

/// Download everything first, so a broken connection leaves nothing half
/// done; then install in order, dependencies first.
fn run_plan(index: &repo::Index, root: &Path, names: &[String], overwrite: bool, ui: &mut Ui) -> Result<(), String> {
    let db = db::Db::open(root)?;
    let (todo, notes) = repo::plan(index, &db, names)?;
    for n in &notes {
        ui.done(n, "");
    }
    if todo.is_empty() {
        return Ok(());
    }
    let total: u64 = todo.iter().map(|e| e.size).sum();
    let list: Vec<String> = todo.iter().map(|e| e.label()).collect();
    println!("{} package{}: {} · {}", todo.len(), if todo.len() == 1 { "" } else { "s" }, list.join(", "), ui::size(total));
    let mut paths = Vec::new();
    for e in &todo {
        paths.push(repo::fetch(root, index, e, ui)?);
    }
    install_all(&paths, root, overwrite, ui)
}

/// pwpm -f: search the index (the one from the last refresh, or a fresh one).
fn find(root: &Path, text: &str, ui: &mut Ui) -> Result<(), String> {
    let index = match repo::Index::stored(root)? {
        Some(i) => i,
        None => repo::refresh(root, ui)?,
    };
    repo::find(&index, &db::Db::open(root)?, text);
    Ok(())
}

/// pwpm -q: the index from the last refresh, or a fresh one; without either
/// (offline, say), what's installed.
fn query(root: &Path, name: &str, ui: &mut Ui) -> Result<(), String> {
    let index = match repo::Index::stored(root)? {
        Some(i) => Some(i),
        None => repo::refresh(root, ui).ok(),
    };
    repo::query(index.as_ref(), &db::Db::open(root)?, name)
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
