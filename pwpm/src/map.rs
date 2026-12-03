//! The map view, built the same way as the pwpm mockup.
//!
//! The grid is a little picture of a disk, 40 squares wide: dim "system"
//! squares already in use, dark "free" squares, and a run of free squares
//! where the package will end up. Each of the package's squares is a slice of
//! its bytes. While hashing, the slices show up scattered in free spaces
//! (white while being read, blue once hashed). While packing, they move one
//! by one into the solid run (yellow as a slice leaves, amber once it's in).
//!
//! The layout is fixed per package (same name, same picture), and every
//! colour comes from real progress, so the picture never runs ahead of or
//! behind the work.

use crate::ui::Work;

pub const MAP_W: usize = 40; // squares per row
const MAX_SQUARES: u64 = 110; // the package's own squares, at most
/// Square sizes to pick from, in MiB: the smallest that keeps the package
/// under MAX_SQUARES squares.
const UNITS: [f64; 15] = [0.05, 0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0, 5000.0];

#[derive(Clone, Copy, PartialEq)]
pub enum Cell {
    Free,    // nothing here
    System,  // already in use by something else
    Reading, // a slice being hashed right now
    Hashed,  // a hashed slice, waiting to be packed
    Moving,  // a slice leaving its spot to be packed
    Writing, // a slice landing in the run
    New,     // a packed slice, in the run
}

pub struct Layout {
    pub unit: f64,       // MiB per square
    unit_bytes: u64,
    pub squares: usize,  // the package's squares
    base: Vec<Cell>,     // the picture before anything happens
    from: Vec<usize>,    // where slice k shows up while hashing
    run: usize,          // where the solid run starts
}

/// The mockup's random numbers: the same seed always gives the same sequence.
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> f64 {
        self.0 = (self.0 * 1664525 + 1013904223) % 4294967296;
        self.0 as f64 / 4294967296.0
    }
}

impl Layout {
    pub fn new(total: u64, seed: u64) -> Layout {
        let mib = total as f64 / (1024.0 * 1024.0);
        let unit = UNITS
            .into_iter()
            .find(|u| (mib / u).ceil() as u64 <= MAX_SQUARES)
            .unwrap_or(UNITS[UNITS.len() - 1]);
        let squares = ((mib / unit).ceil() as usize).max(1);

        // About 3.5 squares of disk per package square, at least 4 rows,
        // and always an even number: two rows share one line of text.
        let mut rows = (squares * 7).div_ceil(2 * MAP_W).max(4);
        if rows % 2 == 1 {
            rows += 1;
        }

        loop {
            let mut rng = Rng(seed % 4294967296);
            let cells = MAP_W * rows;
            // The run sits a little before the middle. Before it the disk is
            // mostly full (80% system), after it mostly empty (10% system).
            let run = (cells - squares) * 45 / 100;
            let mut base = Vec::with_capacity(cells);
            for i in 0..cells {
                let full = if i < run { 0.8 } else { 0.1 };
                base.push(if rng.next() < full { Cell::System } else { Cell::Free });
            }
            for cell in base.iter_mut().skip(run).take(squares) {
                *cell = Cell::Free;
            }
            // Free spots outside the run: that's where the slices show up.
            let mut free: Vec<usize> = (0..cells)
                .filter(|&i| base[i] == Cell::Free && (i < run || i >= run + squares))
                .collect();
            if free.len() < squares {
                rows += 2; // not enough room: make the disk bigger and try again
                continue;
            }
            // Shuffle them (Fisher–Yates, as in the mockup) and take the first ones.
            for i in (1..free.len()).rev() {
                let j = (rng.next() * (i + 1) as f64) as usize;
                free.swap(i, j);
            }
            free.truncate(squares);
            return Layout {
                unit,
                unit_bytes: (unit * 1024.0 * 1024.0) as u64,
                squares,
                base,
                from: free,
                run,
            };
        }
    }

    /// Every square's state right now, row by row.
    /// (Only called when the package has at least one byte, so no slice is empty.)
    pub fn cells(&self, w: &Work) -> Vec<Cell> {
        let mut cells = self.base.clone();
        for k in 0..self.squares {
            // Slice k covers bytes a..b. The last slice runs to the very end.
            let a = k as u64 * self.unit_bytes;
            let b = if k + 1 == self.squares { w.total } else { a + self.unit_bytes };
            let hashed = w.hashed_in(a, b);

            cells[self.from[k]] = if w.packed >= b {
                Cell::Free // the slice has moved into the run
            } else if w.packed > a {
                Cell::Moving
            } else if hashed >= b - a {
                Cell::Hashed
            } else if hashed > 0 {
                Cell::Reading
            } else {
                Cell::Free // not read yet
            };
            cells[self.run + k] = if w.packed >= b {
                Cell::New
            } else if w.packed > a {
                Cell::Writing
            } else {
                Cell::Free
            };
        }
        cells
    }
}

/// A number from the package name, so each package gets its own picture.
pub fn seed(name: &str) -> u64 {
    name.bytes().fold(7, |h, b| (h * 31 + b as u64) % 4294967296)
}