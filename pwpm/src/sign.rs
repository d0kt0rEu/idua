//! Signing the repo index with ed25519, and checking it.
//!
//! Keys are plain text files holding 64 hex digits (32 bytes):
//!   ppr.key   the secret key; stays on the machine that publishes the repo
//!   ppr.pub   the public key; ships in idua-base as
//!             /usr/share/pwpm/keys/ppr.pub (and /etc/pwpm/keys/*.pub for
//!             keys you trust yourself)
//!
//! A signed file is the signature line, then the text it signs:
//!   # pwpm-signature ed25519 <key id> <128 hex digits>
//!   format = 1
//!   ...
//! The signature covers every byte after that first line. Keeping both in one
//! file means a download can't pair a new index with an old signature (raw
//! GitHub files are cached for minutes, each file on its own).
//! The key id is the public key's first 16 hex digits: it only picks which
//! key to check with; the check itself uses the whole key.

use ed25519_dalek::{Signature, Signer, SigningKey, VerifyingKey};
use std::fs;
use std::io::Read;
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;

const PREFIX: &str = "# pwpm-signature ed25519 ";

/// Where trusted public keys live, under the system root.
const KEY_DIRS: [&str; 2] = ["usr/share/pwpm/keys", "etc/pwpm/keys"];

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

pub fn unhex<const N: usize>(text: &str) -> Option<[u8; N]> {
    let text = text.trim();
    if text.len() != N * 2 || !text.is_ascii() {
        return None;
    }
    let mut out = [0u8; N];
    for (i, byte) in out.iter_mut().enumerate() {
        *byte = u8::from_str_radix(&text[i * 2..i * 2 + 2], 16).ok()?;
    }
    Some(out)
}

pub fn key_id(key: &VerifyingKey) -> String {
    hex(&key.to_bytes())[..16].to_string()
}

/// pwpm --keygen <file>: write a new secret key to <file> (mode 0600, never
/// overwriting one) and its public key to <file>.pub.
pub fn keygen(path: &Path) -> Result<(), String> {
    let mut seed = [0u8; 32];
    fs::File::open("/dev/urandom")
        .and_then(|mut f| f.read_exact(&mut seed))
        .map_err(|e| format!("can't read /dev/urandom: {e}"))?;
    let key = SigningKey::from_bytes(&seed);
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create_new(true) // refuse to replace a key
        .mode(0o600)
        .open(path)
        .map_err(|e| format!("can't create {}: {e}", path.display()))?;
    std::io::Write::write_all(&mut file, format!("{}\n", hex(&seed)).as_bytes()).map_err(|e| e.to_string())?;
    let public = path.with_extension("pub");
    let public = if public == path { path.with_file_name(format!("{}.pub", path.display())) } else { public };
    fs::write(&public, format!("{}\n", hex(&key.verifying_key().to_bytes()))).map_err(|e| e.to_string())?;
    println!("secret key: {} (keep it private, and back it up)", path.display());
    println!("public key: {} (id {})", public.display(), key_id(&key.verifying_key()));
    Ok(())
}

pub fn load_secret(path: &Path) -> Result<SigningKey, String> {
    let text = fs::read_to_string(path).map_err(|e| format!("can't read {}: {e}", path.display()))?;
    let seed = unhex::<32>(&text).ok_or_else(|| format!("{} is not a pwpm secret key", path.display()))?;
    Ok(SigningKey::from_bytes(&seed))
}

/// The signature line plus the text.
pub fn sign(key: &SigningKey, text: &str) -> String {
    let sig = key.sign(text.as_bytes());
    format!("{PREFIX}{} {}\n{text}", key_id(&key.verifying_key()), hex(&sig.to_bytes()))
}

/// Every public key the system trusts.
pub fn trusted_keys(root: &Path) -> Vec<VerifyingKey> {
    let mut keys = Vec::new();
    for dir in KEY_DIRS {
        let Ok(rd) = fs::read_dir(root.join(dir)) else { continue };
        let mut paths: Vec<_> = rd.flatten().map(|e| e.path()).collect();
        paths.sort();
        for p in paths {
            if p.extension().is_some_and(|x| x == "pub")
                && let Some(k) = fs::read_to_string(&p).ok().and_then(|t| unhex::<32>(&t)).and_then(|b| VerifyingKey::from_bytes(&b).ok()) {
                    keys.push(k);
                }
        }
    }
    keys
}

/// Check a signed file against the trusted keys; return the text it signs.
pub fn verify<'a>(signed: &'a str, keys: &[VerifyingKey]) -> Result<&'a str, String> {
    let (first, text) = signed.split_once('\n').ok_or("the index is empty")?;
    let rest = first.strip_prefix(PREFIX).ok_or("the index isn't signed")?;
    let (id, sig) = rest.split_once(' ').ok_or("the index's signature line is damaged")?;
    let sig = unhex::<64>(sig).ok_or("the index's signature line is damaged")?;
    if keys.is_empty() {
        return Err("no trusted keys: /usr/share/pwpm/keys/ is empty (it comes with idua-base)".into());
    }
    let key = keys
        .iter()
        .find(|k| key_id(k) == id)
        .ok_or_else(|| format!("the index is signed by key {id}, which this system doesn't trust"))?;
    key.verify_strict(text.as_bytes(), &Signature::from_bytes(&sig))
        .map_err(|_| "the index's signature doesn't match: refusing it (damaged, or not from the repo's key)".to_string())?;
    Ok(text)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sign_and_verify() {
        let key = SigningKey::from_bytes(&[7u8; 32]);
        let keys = vec![key.verifying_key()];
        let signed = sign(&key, "format = 1\n");
        assert_eq!(verify(&signed, &keys).unwrap(), "format = 1\n");
        // one changed byte in the text
        assert!(verify(&signed.replace("= 1", "= 2"), &keys).is_err());
        // a different key with the same text
        let other = SigningKey::from_bytes(&[8u8; 32]);
        assert!(verify(&signed, &[other.verifying_key()]).is_err());
        assert!(verify("format = 1\n", &keys).is_err());
    }

    #[test]
    fn hex_round_trip() {
        assert_eq!(unhex::<2>(&hex(&[0, 255])), Some([0, 255]));
        assert_eq!(unhex::<2>("zz00"), None);
        assert_eq!(unhex::<2>("00"), None);
    }
}
