//! pwpm -i: install a .pkg.tar.zst.
//!
//! Nothing on the system changes until every check has passed:
//!   1. unpack into a staging folder next to the database (never following a
//!      symlink, never leaving the folder)
//!   2. run the same checks as pwpm -b: pkg.def, .pwpm/, names, paths, modes,
//!      symlinks, and every file's sha256 against files.tsv
//!   3. check every path against the database and the disk: no file may belong
//!      to another package, and unowned files are only replaced with --overwrite
//!
//! Only then:
//!   4. move each file into place with rename(), which swaps it in one step:
//!      a program that's running (even the C library) keeps its old copy
//!   5. remove files the previous version had and this one doesn't
//!   6. create declared config files in /etc (keeping your edits: .new)
//!   7. record the package in the database
//!   8. hand back its install script, if it has one (users, ldconfig,
//!      generated files): the caller runs it with run_pending, after every
//!      package of the same command is in place. Installing a whole system
//!      into an empty folder needs that: glibc's script can only run once
//!      bash is there too.

use crate::db::Db;
use crate::payload::{self, Entry};
use crate::pkgdef::{self, PkgDef};
use crate::ui::{self, Mode, Phase, Ui, Work};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Component, Path, PathBuf};
use std::process::Command;

/// Where config files wait in a package, to be copied to /etc on install.
/// (Packages ship files only under /usr; /etc belongs to the user.)
const FACTORY: &str = "usr/share/factory";

/// The staging folder, deleted again however install() ends.
struct Staging(PathBuf);

impl Drop for Staging {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// An install script waiting to run (see run_pending).
pub struct Pending {
    name: String,
    new: String,
    old: Option<String>,
}

pub fn install(pkg: &Path, root: &Path, overwrite: bool, ui: &mut Ui) -> Result<Option<Pending>, String> {
    let db = Db::open(root)?;

    // 1. Unpack into a fresh staging folder, on the same disk as the system,
    //    so moving files into place later is a rename, not a copy.
    let base = root.join("var/lib/pwpm/staging");
    fs::create_dir_all(&base).map_err(|e| format!("can't create {}: {e}", base.display()))?;
    let stage = Staging(base.join(format!("{}", std::process::id())));
    let _ = fs::remove_dir_all(&stage.0);
    fs::create_dir(&stage.0).map_err(|e| e.to_string())?;
    ui.begin();
    unpack(pkg, &stage.0, ui)?;

    // 2. The same checks as -b. The file list must be there this time.
    let meta_dir = stage.0.join(".pwpm");
    let def = PkgDef::load(&meta_dir.join("pkg.def"))?;
    pkgdef::check_meta_dir(&meta_dir, &def)?;
    let list_path = meta_dir.join(&def.meta.files);
    let list = fs::read_to_string(&list_path).map_err(|_| format!("the package has no .pwpm/{}", def.meta.files))?;
    let mut entries = payload::scan(&stage.0, ui)?;
    payload::check_setuid(&entries, &def.install.setuid)?;
    let mut work = Work::new(entries.iter().map(|e| e.size).collect(), &def.package.name, Mode::Install);
    ui.begin();
    payload::hash_all(&stage.0, &mut entries, ui, &mut work)?;
    let tsv: String = entries.iter().map(|e| e.to_tsv() + "\n").collect();
    if tsv != list {
        // the first line that differs, to see what (a mode, a size, a file)
        let (mut a, mut b) = (list.lines(), tsv.lines());
        let first = loop {
            match (a.next(), b.next()) {
                (Some(x), Some(y)) if x == y => continue,
                (x, y) => break format!("\n  list says:   {}\n  archive has: {}", x.unwrap_or("(nothing)"), y.unwrap_or("(nothing)")),
            }
        };
        return Err(format!("the package is damaged: its contents don't match .pwpm/{}{first}", def.meta.files));
    }
    let configs = check_configs(&def, &entries)?;
    let name = def.package.name.clone();
    let upgrading = db.is_installed(&name);
    // The version already installed, if any: "1.0-1"
    let old_version = if upgrading {
        toml::from_str::<PkgDef>(&db.pkgdef(&name)?)
            .map(|d| format!("{}-{}", d.package.version, d.package.release))
            .ok()
    } else {
        None
    };

    // The old version's config files, as it shipped them: an /etc file that
    // still matches its old version was never edited, so an upgrade may
    // replace it (pacman's rule).
    let old_sums: HashMap<String, String> = if upgrading {
        db.files(&name)?.into_iter().filter(|f| f.kind == 'f').map(|f| (f.path, f.sum)).collect()
    } else {
        HashMap::new()
    };

    // 3. Conflicts, all found before anything moves.
    check_conflicts(&db, root, &name, &entries, overwrite)?;

    // 4. Move everything into place.
    for e in &entries {
        place(&stage.0, root, e)?;
        work.packed += e.size;
        ui.work(Phase::Packing, &e.path, &work);
    }

    // 5. Upgrading: remove what the old version had and this one doesn't.
    let mut removed = 0;
    if upgrading {
        let new: HashSet<&str> = entries.iter().map(|e| e.path.as_str()).collect();
        for old in db.files(&name)? {
            if old.kind != 'd' && !new.contains(old.path.as_str()) {
                let p = root.join(&old.path);
                if p.symlink_metadata().is_ok() && fs::remove_file(&p).is_ok() {
                    removed += 1;
                }
            }
        }
    }

    // 6. Config files in /etc.
    let notes = install_configs(root, &configs, &old_sums)?;

    // 7. The database.
    let pkgdef_text = fs::read_to_string(meta_dir.join("pkg.def")).map_err(|e| e.to_string())?;
    let script = match &def.meta.script {
        Some(s) => Some(fs::read_to_string(meta_dir.join(s)).map_err(|e| format!(".pwpm/{s}: {e}"))?),
        None => None,
    };
    db.record(&name, &pkgdef_text, &tsv, script.as_deref())?;

    let mut extra = ui::size(work.total);
    if removed > 0 {
        extra += &format!(" · {removed} old file{} removed", if removed == 1 { "" } else { "s" });
    }
    let new_version = format!("{}-{}", def.package.version, def.package.release);
    let what = match &old_version {
        None => format!("installed {}", def.label()),
        Some(v) if *v == new_version => format!("reinstalled {}", def.label()),
        Some(v) => format!("upgraded {} {v} → {new_version}", def.package.name),
    };
    ui.done_with_map(&what, &extra, &work);
    for n in notes {
        println!("  {n}");
    }

    // 8. The install script, for the caller to run.
    Ok(script.map(|_| Pending { name, new: new_version, old: old_version }))
}

/// Run the install scripts of a command's packages, in the order they were
/// installed. Every one runs even if one fails; the first failure is returned.
pub fn run_pending(root: &Path, pending: &[Pending], ui: &mut Ui) -> Result<(), String> {
    let mut first_err = None;
    for p in pending {
        match run_script(root, &p.name, &p.new, p.old.as_deref()) {
            Ok(()) => ui.done(&format!("ran {}'s install script", p.name), ""),
            Err(e) => {
                ui.fail(&e);
                first_err.get_or_insert(e);
            }
        }
    }
    first_err.map_or(Ok(()), Err)
}

/// The PATH an install script gets inside another system (--root)
const STD_PATH: &str = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin";

/// Run a package's install script with bash, inside the system it belongs
/// to: straight away for /, through chroot for --root (which needs root).
/// It gets PWPM_VERSION (and PWPM_OLD_VERSION on an upgrade).
fn run_script(root: &Path, name: &str, new: &str, old: Option<&str>) -> Result<(), String> {
    let inside = format!("/var/lib/pwpm/local/{name}/{}", crate::db::SCRIPT);
    let is_slash = root.canonicalize().is_ok_and(|p| p == Path::new("/"));
    let mut cmd = if is_slash {
        let mut c = Command::new("/bin/bash");
        c.arg(&inside);
        c
    } else {
        let mut c = Command::new("chroot");
        c.arg(root).arg("/bin/bash").arg(&inside);
        // The PATH of the system it runs in, not the caller's: Arch's sudo,
        // for one, has no /usr/sbin, where Idua keeps ldconfig
        c.env("PATH", STD_PATH);
        c
    };
    cmd.current_dir("/").env("PWPM_VERSION", new).env("PWPM_OLD_VERSION", old.unwrap_or(""));
    let status = cmd.status().map_err(|e| format!("can't run {name}'s install script: {e}"))?;
    if !status.success() {
        let code = status.code().map(|c| format!(" (exit {c})")).unwrap_or_default();
        let again = if is_slash {
            format!("bash {inside}")
        } else {
            format!("chroot {} /usr/bin/env PATH={STD_PATH} /bin/bash {inside}", root.display())
        };
        return Err(format!("{name} is installed, but its install script failed{code}; once fixed, run it again with:  {again}"));
    }
    Ok(())
}

/// Unpack the archive into `dest`, refusing anything that could land outside it.
fn unpack(pkg: &Path, dest: &Path, ui: &mut Ui) -> Result<(), String> {
    let file = fs::File::open(pkg).map_err(|e| format!("can't open {}: {e}", pkg.display()))?;
    let zst = zstd::Decoder::new(file).map_err(|e| format!("{} is not a zstd file: {e}", pkg.display()))?;
    let mut archive = tar::Archive::new(zst);
    let mut count = 0;
    for entry in archive.entries().map_err(|e| format!("{} is not a package: {e}", pkg.display()))? {
        let mut entry = entry.map_err(|e| format!("damaged archive: {e}"))?;
        let raw = entry.path().map_err(|e| format!("damaged archive: {e}"))?.into_owned();
        let rel = safe_path(&raw)?;
        let target = dest.join(&rel);
        check_parents(dest, &rel)?;
        let mode = entry.header().mode().map_err(|e| e.to_string())? & 0o7777;
        match entry.header().entry_type() {
            tar::EntryType::Directory => {
                fs::create_dir(&target).map_err(|e| format!("{}: {e}", rel.display()))?;
                fs::set_permissions(&target, fs::Permissions::from_mode(mode)).map_err(|e| e.to_string())?;
            }
            tar::EntryType::Regular => {
                // create_new: never write over (or through) something already there
                let mut out = fs::OpenOptions::new()
                    .write(true)
                    .create_new(true)
                    .mode(0o600)
                    .open(&target)
                    .map_err(|e| format!("{}: {e}", rel.display()))?;
                io::copy(&mut entry, &mut out).map_err(|e| format!("{}: {e}", rel.display()))?;
                fs::set_permissions(&target, fs::Permissions::from_mode(mode)).map_err(|e| e.to_string())?;
            }
            tar::EntryType::Symlink => {
                let link = entry
                    .link_name()
                    .map_err(|e| e.to_string())?
                    .ok_or(format!("{}: symlink without a target", rel.display()))?;
                // Where it points is checked later by payload::scan, like in -b.
                std::os::unix::fs::symlink(&*link, &target).map_err(|e| format!("{}: {e}", rel.display()))?;
            }
            other => return Err(format!("{}: entries of type {other:?} aren't allowed", rel.display())),
        }
        count += 1;
        ui.spin("unpacking", &format!("{count} entries"));
    }
    Ok(())
}

/// An archive path must be relative, plain (no "..", no "/x"), start with
/// .pwpm or usr, and have no control characters.
fn safe_path(raw: &Path) -> Result<PathBuf, String> {
    let s = raw.to_str().ok_or(format!("{} is not valid UTF-8", raw.display()))?;
    if s.chars().any(|c| c.is_control()) {
        return Err(format!("{s:?} has a control character"));
    }
    let mut out = PathBuf::new();
    for c in raw.components() {
        match c {
            Component::Normal(p) => out.push(p),
            Component::CurDir => {}
            _ => return Err(format!("{s:?} tries to leave the package")),
        }
    }
    match out.components().next() {
        Some(Component::Normal(first)) if first == ".pwpm" || first == "usr" => Ok(out),
        _ => Err(format!("{s:?}: packages may only contain .pwpm/ and usr/")),
    }
}

/// Every folder above `rel` must be a real folder we created, not a symlink:
/// otherwise a package could ship "usr/x -> /etc" and then write "usr/x/passwd".
fn check_parents(dest: &Path, rel: &Path) -> Result<(), String> {
    let mut at = dest.to_path_buf();
    let parts: Vec<_> = rel.components().collect();
    for part in &parts[..parts.len().saturating_sub(1)] {
        at.push(part);
        match at.symlink_metadata() {
            Ok(m) if m.is_dir() => {}
            _ => return Err(format!("{}: a folder above it is missing or a symlink", rel.display())),
        }
    }
    Ok(())
}

/// Declared config files: [install] config = ["etc/login.defs", ...]. Each must
/// be a plain path under etc/, and the package must ship it at
/// usr/share/factory/etc/... Returns (source in package, target under root).
fn check_configs(def: &PkgDef, entries: &[Entry]) -> Result<Vec<(String, String)>, String> {
    let files: HashSet<&str> = entries.iter().filter(|e| e.kind == 'f').map(|e| e.path.as_str()).collect();
    let mut out = Vec::new();
    for c in &def.install.config {
        let ok = c.starts_with("etc/")
            && Path::new(c).components().all(|p| matches!(p, Component::Normal(_)))
            && !c.chars().any(|ch| ch.is_control());
        if !ok {
            return Err(format!("[install] config {c:?} must be a plain path under etc/"));
        }
        let src = format!("{FACTORY}/{c}");
        if !files.contains(src.as_str()) {
            return Err(format!("[install] config {c:?}: the package has no {src}"));
        }
        out.push((src, c.clone()));
    }
    Ok(out)
}

/// Before anything moves: does any path clash with the system?
fn check_conflicts(db: &Db, root: &Path, name: &str, entries: &[Entry], overwrite: bool) -> Result<(), String> {
    let owners = db.owners()?;
    let mut problems = Vec::new();
    for e in entries {
        let target = root.join(&e.path);
        let on_disk = target.symlink_metadata().ok();
        if e.kind == 'd' {
            // A folder is fine if it's missing or already a real folder.
            if let Some(m) = on_disk
                && !m.is_dir()
            {
                problems.push(format!("{}: a folder in the package, but not a folder on disk", e.path));
            }
            continue;
        }
        match owners.get(&e.path) {
            Some(owner) if owner != name => problems.push(format!("{}: already belongs to {owner}", e.path)),
            Some(_) => {} // our own file from the version being upgraded
            None => match on_disk {
                Some(m) if m.is_dir() => problems.push(format!("{}: a folder on disk", e.path)),
                Some(_) if !overwrite => {
                    problems.push(format!("{}: exists on disk, owned by no package (--overwrite replaces it)", e.path))
                }
                _ => {}
            },
        }
    }
    if problems.is_empty() {
        return Ok(());
    }
    let n = problems.len();
    problems.truncate(10);
    let more = if n > 10 { format!("\n  ...and {} more", n - 10) } else { String::new() };
    Err(format!("{n} conflicts, nothing was changed:\n  {}{more}", problems.join("\n  ")))
}

/// Put one entry in place. Files and symlinks are swapped in with rename(), so
/// at every moment the path holds either the old version or the new one.
fn place(stage: &Path, root: &Path, e: &Entry) -> Result<(), String> {
    let from = stage.join(&e.path);
    let to = root.join(&e.path);
    let err = |x: io::Error| format!("{}: {x}", e.path);
    match e.kind {
        'd' => {
            if to.symlink_metadata().is_err() {
                fs::create_dir(&to).map_err(err)?;
                fs::set_permissions(&to, fs::Permissions::from_mode(e.mode)).map_err(err)?;
            }
        }
        _ => {
            if fs::rename(&from, &to).is_err() {
                // Different disks (rare): copy next to the target, then rename.
                let tmp = to.with_file_name(format!(
                    ".{}.pwpm-new",
                    to.file_name().and_then(|n| n.to_str()).unwrap_or("x")
                ));
                let _ = fs::remove_file(&tmp);
                if e.kind == 'l' {
                    std::os::unix::fs::symlink(fs::read_link(&from).map_err(err)?, &tmp).map_err(err)?;
                } else {
                    fs::copy(&from, &tmp).map_err(err)?;
                    fs::set_permissions(&tmp, fs::Permissions::from_mode(e.mode)).map_err(err)?;
                }
                fs::rename(&tmp, &to).map_err(err)?;
            }
        }
    }
    Ok(())
}

/// Copy declared config files from usr/share/factory to /etc. A file that's
/// already there and different (you edited it) is left alone; the new one is
/// saved next to it as .new.
fn install_configs(
    root: &Path,
    configs: &[(String, String)],
    old_sums: &HashMap<String, String>,
) -> Result<Vec<String>, String> {
    let mut notes = Vec::new();
    for (src, target) in configs {
        let from = root.join(src);
        let to = root.join(target);
        let new = fs::read(&from).map_err(|e| format!("{src}: {e}"))?;
        if let Some(parent) = to.parent() {
            fs::create_dir_all(parent).map_err(|e| format!("{target}: {e}"))?;
        }
        match fs::read(&to) {
            // fs::copy keeps the factory file's mode (a script in /etc stays 0755).
            Err(_) => {
                fs::copy(&from, &to).map_err(|e| format!("{target}: {e}"))?;
                notes.push(format!("created /{target}"));
            }
            Ok(old) if old == new => {}
            Ok(_) => {
                let live = payload::sha256_file(&to, |_| {}).map_err(|e| format!("{target}: {e}"))?;
                let shipped = payload::sha256_file(&from, |_| {}).map_err(|e| format!("{src}: {e}"))?;
                let old = old_sums.get(src);
                if old.is_some_and(|s| *s == shipped) {
                    // The package didn't change this file, you did: keep yours.
                } else if old.is_some_and(|s| *s == live) {
                    // Unchanged since the old version put it there: replace it,
                    // through a temporary file so it's never half-written.
                    let tmp = root.join(format!("{target}.pwpm-new"));
                    fs::copy(&from, &tmp).map_err(|e| format!("{target}: {e}"))?;
                    fs::rename(&tmp, &to).map_err(|e| format!("{target}: {e}"))?;
                    notes.push(format!("updated /{target}"));
                } else {
                    let dotnew = format!("{target}.new");
                    fs::copy(&from, root.join(&dotnew)).map_err(|e| format!("{dotnew}: {e}"))?;
                    notes.push(format!("/{target} has your changes: the package's new version is saved as /{dotnew}"));
                }
            }
        }
    }
    Ok(notes)
}
