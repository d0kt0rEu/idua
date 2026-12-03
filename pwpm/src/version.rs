//! Comparing versions, pacman's way:
//!   1.0a < 1.0alpha < 1.0b < 1.0rc < 1.0 < 1.0.a < 1.0.1 < 1.1 < 1.10
//! Numbers compare as numbers, letters as text, a number beats letters, and
//! letters glued to the end ("rc1") mean "before", while a new part after a
//! dot means "after". Then the release decides.

use std::cmp::Ordering;

/// One run of digits or letters, and whether a separator (. - _ +) came before it.
#[derive(Debug)]
struct Part<'a> {
    text: &'a str,
    digits: bool,
    after_sep: bool,
}

fn parts(v: &str) -> Vec<Part<'_>> {
    let mut out = Vec::new();
    let b = v.as_bytes();
    let mut i = 0;
    let mut sep = false;
    while i < b.len() {
        if !b[i].is_ascii_alphanumeric() {
            sep = true;
            i += 1;
            continue;
        }
        let digits = b[i].is_ascii_digit();
        let start = i;
        while i < b.len() && b[i].is_ascii_alphanumeric() && b[i].is_ascii_digit() == digits {
            i += 1;
        }
        out.push(Part { text: &v[start..i], digits, after_sep: sep });
        sep = false;
    }
    out
}

pub fn vercmp(a: &str, b: &str) -> Ordering {
    if a == b {
        return Ordering::Equal;
    }
    let (pa, pb) = (parts(a), parts(b));
    for (x, y) in pa.iter().zip(pb.iter()) {
        let ord = match (x.digits, y.digits) {
            (true, true) => {
                let (x, y) = (x.text.trim_start_matches('0'), y.text.trim_start_matches('0'));
                x.len().cmp(&y.len()).then_with(|| x.cmp(y))
            }
            (false, false) => x.text.cmp(y.text),
            (true, false) => Ordering::Greater,
            (false, true) => Ordering::Less,
        };
        if ord != Ordering::Equal {
            return ord;
        }
    }
    // One ran out. The longer one is newer, unless what's left starts with
    // letters glued on (1.0rc1 is before 1.0).
    let longer_is_newer = |extra: &Part| extra.digits || extra.after_sep;
    match pa.len().cmp(&pb.len()) {
        Ordering::Greater => if longer_is_newer(&pa[pb.len()]) { Ordering::Greater } else { Ordering::Less },
        Ordering::Less => if longer_is_newer(&pb[pa.len()]) { Ordering::Less } else { Ordering::Greater },
        Ordering::Equal => Ordering::Equal,
    }
}

/// version, then release
pub fn cmp_full(va: &str, ra: u32, vb: &str, rb: u32) -> Ordering {
    vercmp(va, vb).then(ra.cmp(&rb))
}

#[cfg(test)]
mod tests {
    use super::*;
    use Ordering::*;

    #[test]
    fn order() {
        let chain = ["1.0a", "1.0b", "1.0rc", "1.0", "1.0.a", "1.0.1", "1.1", "1.9", "1.10", "2"];
        for w in chain.windows(2) {
            assert_eq!(vercmp(w[0], w[1]), Less, "{} < {}", w[0], w[1]);
            assert_eq!(vercmp(w[1], w[0]), Greater, "{} > {}", w[1], w[0]);
        }
        assert_eq!(vercmp("1.9.17p2", "1.9.17p1"), Greater);
        assert_eq!(vercmp("20261124", "20260101"), Greater);
        assert_eq!(vercmp("1.01", "1.1"), Equal);
        assert_eq!(cmp_full("1.0", 2, "1.0", 1), Greater);
    }
}
