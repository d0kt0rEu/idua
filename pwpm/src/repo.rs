//! The online repo: a signed index of packages, and the packages themselves.
//!
//! Where things are (ppr, on GitHub):
//!   index     https://raw.githubusercontent.com/d0kt0rEu/ppr/main/x86_64/index.toml
//!             (another one can be set in /etc/pwpm/repo.toml: index = "https://...")
//!   packages  the index's `files` URL + each package's file name; for ppr,
//!             the assets of its release "x86_64"
//!
//! What's trusted: only the index's signature (sign.rs). The index lists every
//! package's size and sha256, so a package from anywhere (a mirror, a cache,
//! plain http) is installed only if it is exactly the file the index names.
//! The index also says when it was made, and pwpm never goes back to an older
//! one than it has, so nobody can quietly serve you last month's packages.
//!
//! On this system:
//!   /var/lib/pwpm/sync/index.toml   the index in use (signed, as downloaded)
//!   /var/cache/pwpm/pkg/            downloaded packages

use crate::db::Db;
use crate::pkgdef::PkgDef;
use crate::sign;
use crate::ui::{self, Ui};
use crate::version::cmp_full;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::cmp::Ordering;
use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::time::Duration;

pub const DEFAULT_INDEX: &str = "https://raw.githubusercontent.com/d0kt0rEu/ppr/main/x86_64/index.toml";
const INDEX_FORMAT: u32 = 1;
const SYNC: &str = "var/lib/pwpm/sync/index.toml";
const CACHE: &str = "var/cache/pwpm/pkg";
const CONFIG: &str = "etc/pwpm/repo.toml";
const MAX_INDEX: u64 = 32 << 20; // 32 MiB: far more than any index needs

#[derive(Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Index {
    pub format: u32,
    /// When the index was made (seconds since 1970)
    pub generated: u64,
    /// URL the package files are under
    pub files: String,
    #[serde(default, rename = "package")]
    pub packages: Vec<Entry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Entry {
    pub name: String,
    pub version: String,
    pub release: u32,
    pub arch: String,
    pub system: bool,
    pub license: String,
    #[serde(default)]
    pub depends: Vec<String>,
    pub file: String,
    pub size: u64,
    pub sha256: String,
}

impl Entry {
    pub fn label(&self) -> String {
        format!("{} {}-{}", self.name, self.version, self.release)
    }
}

#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct Config {
    index: Option<String>,
}

fn index_url(root: &Path) -> Result<String, String> {
    let path = root.join(CONFIG);
    let Ok(text) = fs::read_to_string(&path) else { return Ok(DEFAULT_INDEX.to_string()) };
    let config: Config = toml::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))?;
    Ok(config.index.unwrap_or_else(|| DEFAULT_INDEX.to_string()))
}

fn agent() -> ureq::Agent {
    ureq::Agent::config_builder()
        .timeout_connect(Some(Duration::from_secs(20)))
        // A server that stops sending (it happens on GitHub's CDN) would
        // otherwise hang the download for ever; this fails it as "broke off",
        // which fetch() tries again
        .timeout_per_read(Some(Duration::from_secs(60)))
        .user_agent(concat!("pwpm/", env!("CARGO_PKG_VERSION")))
        .build()
        .into()
}

impl Index {
    /// Check a signed index and read it.
    fn from_signed(signed: &str, root: &Path) -> Result<Index, String> {
        // An empty system (a new install, pwpm -i ... --root /mnt) has no
        // keys of its own yet: it trusts the keys of the system doing the
        // installing, as pacstrap does.
        let mut keys = sign::trusted_keys(root);
        if keys.is_empty() && !root.canonicalize().is_ok_and(|p| p == Path::new("/")) {
            keys = sign::trusted_keys(Path::new("/"));
        }
        if keys.is_empty() {
            return Err(format!(
                "no trusted keys in {}: idua-base puts ppr's key there",
                root.join("usr/share/pwpm/keys").display()
            ));
        }
        let text = sign::verify(signed, &keys)?;
        let index: Index = toml::from_str(text).map_err(|e| format!("the index doesn't parse: {e}"))?;
        if index.format != INDEX_FORMAT {
            return Err(format!("index format {} is not one this pwpm knows ({INDEX_FORMAT}): update pwpm", index.format));
        }
        for e in &index.packages {
            // The file name is fixed by the rest, so it can't point anywhere
            // but a plain file in the cache.
            let expect = format!("{}-{}-{}-{}.pkg.tar.zst", e.name, e.version, e.release, e.arch);
            let clean = |s: &str| !s.is_empty() && s.chars().all(|c| c.is_ascii_alphanumeric() || "+._-".contains(c));
            if e.file != expect || !clean(&e.name) || !clean(&e.version) || !clean(&e.arch) {
                return Err(format!("the index has a bad entry: {}", e.file));
            }
            if sign::unhex::<32>(&e.sha256).is_none() {
                return Err(format!("the index has a bad sha256 for {}", e.name));
            }
        }
        Ok(index)
    }

    /// The index this system uses, if it has one.
    pub fn stored(root: &Path) -> Result<Option<Index>, String> {
        match fs::read_to_string(root.join(SYNC)) {
            Ok(text) => Index::from_signed(&text, root).map(Some),
            Err(_) => Ok(None),
        }
    }

    /// The package for this machine with this name.
    pub fn get(&self, name: &str) -> Option<&Entry> {
        self.packages.iter().find(|e| e.name == name && (e.arch == std::env::consts::ARCH || e.arch == "any"))
    }
}

/// pwpm -y: download the index, check it, and keep it if it's newer.
pub fn refresh(root: &Path, ui: &mut Ui) -> Result<Index, String> {
    let url = index_url(root)?;
    ui.begin();
    ui.spin("refreshing the repo index", &url);
    let signed = agent()
        .get(&url)
        .call()
        .map_err(|e| format!("can't download the index ({url}): {e}"))?
        .body_mut()
        .with_config()
        .limit(MAX_INDEX)
        .read_to_string()
        .map_err(|e| format!("can't download the index ({url}): {e}"))?;
    let new = Index::from_signed(&signed, root)?;
    let old = Index::stored(root).ok().flatten();
    if let Some(old) = old {
        if new.generated < old.generated {
            ui.done("repo index", "kept the one you have: the server sent an older one (a cache catching up?)");
            return Ok(old);
        }
        if new.generated == old.generated {
            ui.done("repo index is up to date", &format!("{} packages", old.packages.len()));
            return Ok(old);
        }
    }
    let path = root.join(SYNC);
    let tmp = path.with_extension("toml.part");
    let saved = fs::create_dir_all(path.parent().unwrap())
        .and_then(|_| fs::write(&tmp, &signed))
        .and_then(|_| fs::rename(&tmp, &path));
    match saved {
        Ok(()) => ui.done("repo index refreshed", &format!("{} packages", new.packages.len())),
        // Not root: the checked index still answers -f and -q, it just isn't kept.
        Err(e) if e.kind() == std::io::ErrorKind::PermissionDenied => {
            ui.done("repo index downloaded", &format!("{} packages · not saved: sudo pwpm -y saves it", new.packages.len()))
        }
        Err(e) => return Err(format!("can't save the index in {}: {e}", path.display())),
    }
    Ok(new)
}

/// Refresh, but when the network fails, carry on with the index we have.
pub fn refresh_or_stored(root: &Path, ui: &mut Ui) -> Result<Index, String> {
    match refresh(root, ui) {
        Ok(i) => Ok(i),
        Err(e) if e.starts_with("can't download") => match Index::stored(root)? {
            Some(i) => {
                ui.fail(&format!("{e}\n  using the index from the last refresh"));
                Ok(i)
            }
            None => Err(e),
        },
        Err(e) => Err(e),
    }
}

/// Download a package into the cache (or reuse the copy there), checking its
/// size and sha256 against the index. Returns the file.
pub fn fetch(root: &Path, index: &Index, e: &Entry, ui: &mut Ui) -> Result<PathBuf, String> {
    let dir = root.join(CACHE);
    fs::create_dir_all(&dir).map_err(|err| format!("can't create {}: {err}", dir.display()))?;
    let path = dir.join(&e.file);
    if path.is_file() {
        if crate::payload::sha256_file(&path, |_| {}).is_ok_and(|s| s == e.sha256) {
            ui.done(&format!("{} is in the cache", e.file), &ui::size(e.size));
            return Ok(path);
        }
        let _ = fs::remove_file(&path);
    }
    let url = format!("{}/{}", index.files.trim_end_matches('/'), e.file);
    let part = dir.join(format!("{}.part", e.file));
    // A connection that drops (GitHub's CDN does now and then) is tried
    // again, twice; a wrong size or checksum isn't.
    let mut attempt = 1;
    loop {
        match download(&url, &part, e, ui) {
            Ok(()) => break,
            Err(err) => {
                let _ = fs::remove_file(&part);
                let transient = err.starts_with("can't download") || err.contains("broke off");
                if !transient || attempt == 3 {
                    return Err(err);
                }
                ui.spin(&format!("downloading {}", e.file), &format!("connection lost, trying again ({}/3)", attempt + 1));
                std::thread::sleep(std::time::Duration::from_secs(2 * attempt));
                attempt += 1;
            }
        }
    }
    fs::rename(&part, &path).map_err(|err| err.to_string())?;
    ui.done(&format!("downloaded {}", e.file), &ui::size(e.size));
    Ok(path)
}

fn download(url: &str, part: &Path, e: &Entry, ui: &mut Ui) -> Result<(), String> {
    let mut resp = agent().get(url).call().map_err(|err| format!("can't download {url}: {err}"))?;
    let mut body = resp.body_mut().as_reader();
    let mut out = fs::File::create(part).map_err(|err| format!("can't write {}: {err}", part.display()))?;
    let mut hasher = Sha256::new();
    let mut got: u64 = 0;
    let mut buf = vec![0u8; 256 * 1024];
    ui.begin();
    loop {
        let n = body.read(&mut buf).map_err(|err| format!("download of {} broke off: {err}", e.file))?;
        if n == 0 {
            break;
        }
        got += n as u64;
        if got > e.size {
            return Err(format!("{} is bigger than the index says: refusing it", e.file));
        }
        hasher.update(&buf[..n]);
        out.write_all(&buf[..n]).map_err(|err| err.to_string())?;
        let pct = got * 100 / e.size.max(1);
        ui.spin(&format!("downloading {}", e.file), &format!("{} of {} · {pct}%", ui::size(got), ui::size(e.size)));
    }
    out.sync_all().map_err(|err| err.to_string())?;
    if got != e.size {
        return Err(format!("{} came out {got} bytes, the index says {}: refusing it", e.file, e.size));
    }
    if sign::hex(&hasher.finalize()) != e.sha256 {
        return Err(format!("{} doesn't match the index's sha256: refusing it (damaged or tampered)", e.file));
    }
    Ok(())
}

// ---------- what to install ----------

/// Installed version of a package: (version, release).
fn installed(db: &Db, name: &str) -> Option<(String, u32)> {
    if !db.is_installed(name) {
        return None;
    }
    let def: PkgDef = toml::from_str(&db.pkgdef(name).ok()?).ok()?;
    Some((def.package.version, def.package.release))
}

/// Work out what to download and install for `wanted`, dependencies first.
/// A dependency that's installed counts as there (any version); one that isn't
/// comes from the repo. `notes` says what was skipped and why.
pub fn plan<'a>(index: &'a Index, db: &Db, wanted: &[String]) -> Result<(Vec<&'a Entry>, Vec<String>), String> {
    let mut p = Planner { index, db, seen: HashSet::new(), out: Vec::new(), notes: Vec::new() };
    for name in wanted {
        p.visit(name, None)?;
    }
    Ok((p.out, p.notes))
}

struct Planner<'a, 'd> {
    index: &'a Index,
    db: &'d Db,
    seen: HashSet<String>,
    out: Vec<&'a Entry>,
    notes: Vec<String>,
}

impl<'a> Planner<'a, '_> {
    /// `needed_by`: None for a package asked for, else who depends on it.
    fn visit(&mut self, name: &str, needed_by: Option<&str>) -> Result<(), String> {
        if !self.seen.insert(name.to_string()) {
            return Ok(());
        }
        let have = installed(self.db, name);
        if needed_by.is_some() && have.is_some() {
            return Ok(()); // a dependency that's already here
        }
        let Some(e) = self.index.get(name) else {
            return Err(match (needed_by, &have) {
                (None, Some(_)) => format!("{name} isn't in the repo (it's installed, from a local build)"),
                (None, None) => format!("{name} isn't in the repo: pwpm -f to search it"),
                (Some(by), _) => format!("{by} needs {name}, which isn't installed and isn't in the repo"),
            });
        };
        if let Some((v, r)) = &have {
            match cmp_full(&e.version, e.release, v, *r) {
                Ordering::Equal => {
                    self.notes.push(format!("{} is up to date", e.label()));
                    return Ok(());
                }
                Ordering::Less => {
                    self.notes.push(format!("{name} {v}-{r} is newer than the repo's {}-{}: kept", e.version, e.release));
                    return Ok(());
                }
                Ordering::Greater => {}
            }
        }
        for dep in &e.depends {
            self.visit(dep, Some(name))?;
        }
        self.out.push(e);
        Ok(())
    }
}

/// Installed packages the repo has a newer version of.
pub fn upgradable(index: &Index, db: &Db) -> Result<Vec<String>, String> {
    let mut out = Vec::new();
    for name in db.installed()? {
        if let (Some(e), Some((v, r))) = (index.get(&name), installed(db, &name))
            && cmp_full(&e.version, e.release, &v, r) == Ordering::Greater {
                out.push(name);
            }
    }
    Ok(out)
}

/// pwpm -f <text>: packages in the repo whose name contains the text.
pub fn find(index: &Index, db: &Db, text: &str) {
    for e in index.packages.iter().filter(|e| e.name.contains(text)) {
        let mark = match installed(db, &e.name) {
            Some((v, r)) if v == e.version && r == e.release => " [installed]".to_string(),
            Some((v, r)) => format!(" [installed: {v}-{r}]"),
            None => String::new(),
        };
        println!("{} {}-{}{mark}", e.name, e.version, e.release);
    }
}

/// pwpm -q <name>: what the repo and this system know about a package.
pub fn query(index: Option<&Index>, db: &Db, name: &str) -> Result<(), String> {
    let mine = installed(db, name);
    let theirs = index.and_then(|i| i.get(name));
    if mine.is_none() && theirs.is_none() {
        return Err(format!("{name}: not installed, and not in the repo"));
    }
    println!("name       {name}");
    match &mine {
        Some((v, r)) => println!("installed  {v}-{r}"),
        None => println!("installed  no"),
    }
    if let Some(e) = theirs {
        println!("repo       {}-{}", e.version, e.release);
        println!("license    {}", e.license);
        println!("depends    {}", if e.depends.is_empty() { "-".to_string() } else { e.depends.join(" ") });
        println!("download   {}", ui::size(e.size));
    }
    Ok(())
}

// ---------- making the index (for whoever publishes the repo) ----------

/// The pkg.def inside a package archive (always its first entry).
fn read_pkgdef(path: &Path) -> Result<String, String> {
    let file = fs::File::open(path).map_err(|e| format!("can't open {}: {e}", path.display()))?;
    let dec = zstd::stream::read::Decoder::new(file).map_err(|e| e.to_string())?;
    let mut ar = tar::Archive::new(dec);
    for entry in ar.entries().map_err(|e| e.to_string())? {
        let mut entry = entry.map_err(|e| e.to_string())?;
        let p = entry.path().map_err(|e| e.to_string())?.to_string_lossy().into_owned();
        if p.trim_start_matches("./") == ".pwpm/pkg.def" {
            let mut text = String::new();
            entry.read_to_string(&mut text).map_err(|e| e.to_string())?;
            return Ok(text);
        }
        if !p.starts_with(".pwpm") && !p.trim_start_matches("./").starts_with(".pwpm") {
            break;
        }
    }
    Err(format!("{} has no .pwpm/pkg.def", path.display()))
}

/// pwpm --index <dir> --key <secret key> --files <url> [--merge <index.toml>]:
/// write <dir>/index.toml, signed, listing the newest version of every package
/// in <dir>. With --merge, the packages of an index signed by the same key
/// are listed too (unless <dir> has a newer one): the repo's current index
/// plus what's new, so publishing never needs a copy of every package.
pub fn make_index(dir: &Path, key: &Path, files_url: &str, merge: Option<&Path>, ui: &mut Ui) -> Result<(), String> {
    let key = sign::load_secret(key)?;
    let mut newest: BTreeMap<(String, String), Entry> = BTreeMap::new();
    if let Some(m) = merge {
        let signed = fs::read_to_string(m).map_err(|e| format!("can't read {}: {e}", m.display()))?;
        let text = sign::verify(&signed, &[key.verifying_key()])
            .map_err(|e| format!("{}: {e} (it must be signed by this key)", m.display()))?;
        let old: Index = toml::from_str(text).map_err(|e| format!("{}: {e}", m.display()))?;
        if old.files.trim_end_matches('/') != files_url.trim_end_matches('/') {
            return Err(format!("{} lists files under {}, not {files_url}", m.display(), old.files));
        }
        for e in old.packages {
            newest.insert((e.name.clone(), e.arch.clone()), e);
        }
    }
    let mut paths: Vec<PathBuf> = fs::read_dir(dir)
        .map_err(|e| format!("can't read {}: {e}", dir.display()))?
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.to_string_lossy().ends_with(".pkg.tar.zst"))
        .collect();
    paths.sort();
    for path in paths {
        let label = path.file_name().unwrap().to_string_lossy().into_owned();
        ui.begin();
        ui.spin("reading", &label);
        let def = PkgDef::parse(&read_pkgdef(&path)?, &label)?;
        let size = fs::metadata(&path).map_err(|e| e.to_string())?.len();
        let sha256 = crate::payload::sha256_file(&path, |_| {}).map_err(|e| e.to_string())?;
        if def.archive_name() != label {
            return Err(format!("{label}: its pkg.def says it should be called {}", def.archive_name()));
        }
        let p = def.package;
        let e = Entry {
            name: p.name.clone(),
            version: p.version,
            release: p.release,
            arch: p.arch.clone(),
            system: p.system,
            license: p.license,
            depends: def.depends.runtime,
            file: label,
            size,
            sha256,
        };
        let key = (p.name, p.arch);
        let keep_old = newest.get(&key).is_some_and(|o| cmp_full(&o.version, o.release, &e.version, e.release) == Ordering::Greater);
        if !keep_old {
            newest.insert(key, e);
        }
    }
    let generated = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_err(|e| e.to_string())?
        .as_secs();
    let index = Index {
        format: INDEX_FORMAT,
        generated,
        files: files_url.trim_end_matches('/').to_string(),
        packages: newest.into_values().collect(),
    };
    let text = toml::to_string(&index).map_err(|e| e.to_string())?;
    let out = dir.join("index.toml");
    let tmp = dir.join("index.toml.part");
    fs::write(&tmp, sign::sign(&key, &text)).and_then(|_| fs::rename(&tmp, &out)).map_err(|e| e.to_string())?;
    ui.done(&format!("wrote {}", out.display()), &format!("{} packages, signed by key {}", index.packages.len(), sign::key_id(&key.verifying_key())));
    let names: HashSet<&str> = index.packages.iter().map(|e| e.name.as_str()).collect();
    for e in &index.packages {
        let outside: Vec<&str> = e.depends.iter().map(|d| d.as_str()).filter(|d| !names.contains(d)).collect();
        let note = if outside.is_empty() { String::new() } else { format!(" · needs from the base system: {}", outside.join(" ")) };
        println!("  {} {}{note}", e.label(), ui::size(e.size));
    }
    Ok(())
}
