//! The database of installed packages: plain files, one folder per package.
//!
//!   <root>/var/lib/pwpm/local/<name>/pkg.def     the package's pkg.def
//!   <root>/var/lib/pwpm/local/<name>/files.tsv   every path it installed
//!   <root>/var/lib/pwpm/local/<name>/install.sh  its install script, if it has one
//!
//! Plain files on purpose: you can read the database with cat and grep, and
//! fix it with an editor if it ever has to come to that.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

/// A package's install script, in its database folder.
pub const SCRIPT: &str = "install.sh";

pub struct Db {
    dir: PathBuf,
}

/// The parts of a files.tsv line the database needs.
pub struct Owned {
    pub path: String,
    pub kind: char, // 'f' file, 'd' directory, 'l' symlink
    pub sum: String, // a file's sha256 (a symlink's target; empty for folders)
}

impl Db {
    /// Open (and create, if needed) the database under `root`.
    pub fn open(root: &Path) -> Result<Db, String> {
        let dir = root.join("var/lib/pwpm/local");
        fs::create_dir_all(&dir).map_err(|e| format!("can't create {}: {e}", dir.display()))?;
        Ok(Db { dir })
    }

    /// Names of all installed packages, sorted.
    pub fn installed(&self) -> Result<Vec<String>, String> {
        let mut names = Vec::new();
        for entry in fs::read_dir(&self.dir).map_err(|e| e.to_string())? {
            let entry = entry.map_err(|e| e.to_string())?;
            let name = entry.file_name().to_string_lossy().into_owned();
            // Half-written entries end in .new or .old; skip them.
            if entry.path().join("files.tsv").is_file() && !name.ends_with(".new") && !name.ends_with(".old") {
                names.push(name);
            }
        }
        names.sort();
        Ok(names)
    }

    pub fn is_installed(&self, name: &str) -> bool {
        self.dir.join(name).join("files.tsv").is_file()
    }

    /// The pkg.def text of an installed package.
    pub fn pkgdef(&self, name: &str) -> Result<String, String> {
        let p = self.dir.join(name).join("pkg.def");
        fs::read_to_string(&p).map_err(|e| format!("can't read {}: {e}", p.display()))
    }

    /// Every path an installed package owns.
    pub fn files(&self, name: &str) -> Result<Vec<Owned>, String> {
        let p = self.dir.join(name).join("files.tsv");
        let text = fs::read_to_string(&p).map_err(|e| format!("can't read {}: {e}", p.display()))?;
        let mut out = Vec::new();
        for line in text.lines() {
            let cols: Vec<&str> = line.split('\t').collect();
            let (Some(path), Some(kind)) = (cols.first(), cols.get(1)) else {
                return Err(format!("{}: bad line {line:?}", p.display()));
            };
            out.push(Owned {
                path: path.to_string(),
                kind: kind.chars().next().unwrap_or('?'),
                sum: cols.get(4).unwrap_or(&"").to_string(),
            });
        }
        Ok(out)
    }

    /// Who owns each file and symlink (directories are shared, so they're left out).
    pub fn owners(&self) -> Result<HashMap<String, String>, String> {
        let mut map = HashMap::new();
        for name in self.installed()? {
            for f in self.files(&name)? {
                if f.kind != 'd' {
                    map.insert(f.path, name.clone());
                }
            }
        }
        Ok(map)
    }

    /// Record a package as installed: write its entry as <name>.new, then swap
    /// it in with renames, so the database never holds a half-written entry.
    pub fn record(&self, name: &str, pkgdef: &str, files_tsv: &str, script: Option<&str>) -> Result<(), String> {
        let err = |e: std::io::Error| format!("database: {e}");
        let new = self.dir.join(format!("{name}.new"));
        let old = self.dir.join(format!("{name}.old"));
        let cur = self.dir.join(name);
        let _ = fs::remove_dir_all(&new);
        fs::create_dir(&new).map_err(err)?;
        fs::write(new.join("pkg.def"), pkgdef).map_err(err)?;
        fs::write(new.join("files.tsv"), files_tsv).map_err(err)?;
        if let Some(text) = script {
            fs::write(new.join(SCRIPT), text).map_err(err)?;
        }
        if cur.exists() {
            let _ = fs::remove_dir_all(&old);
            fs::rename(&cur, &old).map_err(err)?;
        }
        fs::rename(&new, &cur).map_err(err)?;
        let _ = fs::remove_dir_all(&old);
        Ok(())
    }
}
