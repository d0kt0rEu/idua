//! pkg.def: reading it, and checking it and the .pwpm/ folder around it.
//! The same rules run when packing (-b) and, later, when installing (-i),
//! so a package that packs always installs.

use serde::Deserialize;
use std::fs;
use std::path::Path;

/// The whole pkg.def file. Every field must be present,
/// except ones wrapped in Option or marked #[serde(default)].
#[allow(dead_code)] // some fields are only read by pwpm -i, which comes next
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)] // an unknown key = rejected
pub struct PkgDef {
    pub format: u32,
    pub package: Package,
    #[serde(default)]
    pub depends: Depends,
    pub meta: Meta,
    #[serde(default)]
    pub install: Install,
}

#[allow(dead_code)] // some fields are only read by pwpm -i, which comes next
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Package {
    pub name: String,
    pub version: String,
    pub release: u32,
    pub arch: String,
    pub system: bool,
    pub license: String,
}

#[allow(dead_code)] // some fields are only read by pwpm -i, which comes next
#[derive(Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Depends {
    #[serde(default)]
    pub runtime: Vec<String>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Meta {
    pub files: String,
    pub triggers: Option<String>,
    /// A bash script pwpm runs after installing or upgrading the package
    /// (users, generated files, ldconfig): what pacman's .install files do.
    /// It must be safe to run again.
    pub script: Option<String>,
}

#[allow(dead_code)] // some fields are only read by pwpm -i, which comes next
#[derive(Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Install {
    /// Config files to create in /etc, shipped under usr/share/factory/etc/.
    #[serde(default)]
    pub config: Vec<String>,
    /// Programs allowed to be setuid/setgid, like "usr/bin/passwd".
    #[serde(default)]
    pub setuid: Vec<String>,
}

/// The only pkg.def format this pwpm understands.
const FORMAT: u32 = 1;

impl PkgDef {
    /// Read and check a pkg.def file: parse it, then check the format and name.
    pub fn load(path: &Path) -> Result<PkgDef, String> {
        let text = fs::read_to_string(path).map_err(|e| format!("can't read {}: {e}", path.display()))?;
        PkgDef::parse(&text, &path.display().to_string())
    }

    /// Parse and check pkg.def text; `what` names it in errors.
    pub fn parse(text: &str, what: &str) -> Result<PkgDef, String> {
        let def: PkgDef = toml::from_str(text).map_err(|e| format!("{what} is not a valid pkg.def:\n{e}"))?;
        if def.format != FORMAT {
            return Err(format!("pkg.def format {} is not one this pwpm knows ({FORMAT})", def.format));
        }
        if !valid_pkg_name(&def.package.name) {
            return Err(format!(
                "package name {:?} must be lowercase a-z 0-9, then + . _ -",
                def.package.name
            ));
        }
        Ok(def)
    }

    /// The .pwpm/ files in a fixed order: pkg.def, then the declared ones sorted.
    pub fn meta_files(&self) -> Vec<&str> {
        let mut names = vec![self.meta.files.as_str()];
        if let Some(t) = &self.meta.triggers {
            names.push(t.as_str());
        }
        if let Some(t) = &self.meta.script {
            names.push(t.as_str());
        }
        names.sort();
        names.insert(0, "pkg.def");
        names
    }

    /// name-version-release-arch.pkg.tar.zst
    pub fn archive_name(&self) -> String {
        let p = &self.package;
        format!("{}-{}-{}-{}.pkg.tar.zst", p.name, p.version, p.release, p.arch)
    }

    /// "hello 1.0-1": how the package is named in messages.
    pub fn label(&self) -> String {
        format!("{} {}-{}", self.package.name, self.package.version, self.package.release)
    }
}

/// Package names: lowercase a-z or 0-9 first, then also + . _ -
fn valid_pkg_name(name: &str) -> bool {
    let mut chars = name.chars();
    match chars.next() {
        Some(c) if c.is_ascii_lowercase() || c.is_ascii_digit() => {}
        _ => return false,
    }
    chars.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || "+._-".contains(c))
}

/// Metadata file names: only A-Z a-z 0-9 . _ + -, and never "." or ".."
/// No '/' is allowed, so a name can't point outside .pwpm/
fn valid_meta_name(name: &str) -> bool {
    !name.is_empty()
        && name != "."
        && name != ".."
        && name.chars().all(|c| c.is_ascii_alphanumeric() || "._+-".contains(c))
}

/// .pwpm/ must hold pkg.def plus exactly the files pkg.def declares.
/// While packing (-b), the file list may be missing: -b generates it.
pub fn check_meta_dir(meta_dir: &Path, def: &PkgDef) -> Result<(), String> {
    // 1. Collect the names pkg.def declares, checking each one.
    let mut declared = vec![def.meta.files.as_str()];
    if let Some(t) = &def.meta.triggers {
        declared.push(t.as_str());
    }
    if let Some(t) = &def.meta.script {
        declared.push(t.as_str());
    }
    for name in &declared {
        if !valid_meta_name(name) {
            return Err(format!("[meta] name {name:?} has characters that aren't allowed"));
        }
        if *name == "pkg.def" {
            return Err("[meta] can't declare pkg.def itself".to_string());
        }
    }

    // 2. Everything in .pwpm/ must be pkg.def or declared, and a plain file.
    let entries = fs::read_dir(meta_dir).map_err(|e| format!("can't read {}: {e}", meta_dir.display()))?;
    for entry in entries {
        let entry = entry.map_err(|e| e.to_string())?;
        let name = entry.file_name().to_string_lossy().into_owned();
        // symlink_metadata looks at the entry itself, not where a symlink points
        let kind = entry.path().symlink_metadata().map_err(|e| e.to_string())?.file_type();
        if !kind.is_file() {
            return Err(format!(".pwpm/{name} is not a plain file"));
        }
        if name != "pkg.def" && !declared.contains(&name.as_str()) {
            return Err(format!(".pwpm/{name} is not declared in pkg.def [meta]"));
        }
    }

    // 3. Every declared file must exist (except the file list, which -b writes).
    for name in &declared {
        if *name == def.meta.files {
            continue;
        }
        if !meta_dir.join(name).is_file() {
            return Err(format!("pkg.def declares {name} but .pwpm/{name} is missing"));
        }
    }
    Ok(())
}

/// What write_or_verify did, so main can say it.
pub enum ListResult {
    Wrote,
    Matches,
}

/// Write the file list, or, if it's already there, check it still matches.
pub fn write_or_verify(list_path: &Path, tsv: &str) -> Result<ListResult, String> {
    if !list_path.exists() {
        fs::write(list_path, tsv).map_err(|e| format!("can't write {}: {e}", list_path.display()))?;
        return Ok(ListResult::Wrote);
    }
    let old = fs::read_to_string(list_path).map_err(|e| e.to_string())?;
    if old == tsv {
        return Ok(ListResult::Matches);
    }
    // Show the first line that differs, so it's clear what changed.
    let mut old_lines = old.lines();
    let mut new_lines = tsv.lines();
    loop {
        match (old_lines.next(), new_lines.next()) {
            (Some(a), Some(b)) if a == b => continue,
            (a, b) => {
                return Err(format!(
                    "{} doesn't match the payload\n  list says: {}\n  folder has: {}\n(delete it to regenerate)",
                    list_path.display(),
                    a.unwrap_or("(nothing)"),
                    b.unwrap_or("(nothing)")
                ))
            }
        }
    }
}
