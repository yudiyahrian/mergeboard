//! Who changed what, and in which order.

use std::collections::BTreeMap;

/// Belongs to one change. It says when it happened and who did it.
///
/// The time is not the one on the wall, because the clocks of two computers never agree. It is a
/// number that is always higher than every other one its author has seen (a Lamport clock). So if
/// you change something that I changed, yours is newer. If we did not know of each other, the time
/// can be the same, and then the higher number of the author wins. That is not fair, but everybody
/// comes to the same result without asking.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Stamp {
    pub time: u64,
    /// One person with two windows counts as two, everybody just picks a random number.
    pub by: u64,
}

impl Stamp {
    /// Older than everything.
    pub const NEVER: Self = Self { time: 0, by: 0 };
}

/// A value for which the newest change wins.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Latest<T> {
    pub value: T,
    pub stamp: Stamp,
}

impl<T> Latest<T> {
    pub fn new(value: T, stamp: Stamp) -> Self {
        Self { value, stamp }
    }

    /// Takes the other value if it is newer.
    pub fn merge(&mut self, other: Self) -> bool {
        let newer = other.stamp > self.stamp;
        if newer {
            *self = other;
        }
        newer
    }
}

/// What somebody knows: the time of the newest change from every author. They know everything
/// older as well, so one number for each author is enough (a version vector).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Seen(BTreeMap<u64, u64>);

impl Seen {
    pub fn up_to(&self, by: u64) -> u64 {
        self.0.get(&by).copied().unwrap_or(0)
    }

    pub fn knows(&self, stamp: Stamp) -> bool {
        stamp.time <= self.up_to(stamp.by)
    }

    pub fn add(&mut self, stamp: Stamp) {
        if !self.knows(stamp) {
            self.0.insert(stamp.by, stamp.time);
        }
    }

    pub fn iter(&self) -> impl Iterator<Item = Stamp> + '_ {
        self.0.iter().map(|(&by, &time)| Stamp { time, by })
    }

    pub fn add_all(&mut self, other: &Self) {
        for stamp in other.iter() {
            self.add(stamp);
        }
    }

    /// Whether there is nothing in `other` that is missing here.
    pub fn knows_all(&self, other: &Self) -> bool {
        other.iter().all(|stamp| self.knows(stamp))
    }
}

impl FromIterator<Stamp> for Seen {
    fn from_iter<I: IntoIterator<Item = Stamp>>(stamps: I) -> Self {
        let mut seen = Self::default();
        stamps.into_iter().for_each(|stamp| seen.add(stamp));
        seen
    }
}
