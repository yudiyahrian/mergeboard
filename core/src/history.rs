//! Undo and redo for one person, while others change the same board.

use crate::item::Point;
use crate::stamp::{Latest, Stamp};
use std::collections::BTreeMap;

/// So many steps can be undone.
const MOST_STEPS: usize = 200;

/// One property of a thing, with its value.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Property {
    Place(Latest<Point>),
    Size(Latest<Point>),
    Color(Latest<u8>),
    Order(Latest<i64>),
    Gone(Latest<bool>),
    /// Whether a letter is gone, with its place in the list of letters.
    Letter(usize, Latest<bool>),
}

impl Property {
    pub fn stamp(&self) -> Stamp {
        match self {
            Self::Place(value) | Self::Size(value) => value.stamp,
            Self::Color(value) => value.stamp,
            Self::Order(value) => value.stamp,
            Self::Gone(value) | Self::Letter(_, value) => value.stamp,
        }
    }

    /// The same value, but written now.
    pub fn again(self, stamp: Stamp) -> Self {
        match self {
            Self::Place(old) => Self::Place(Latest::new(old.value, stamp)),
            Self::Size(old) => Self::Size(Latest::new(old.value, stamp)),
            Self::Color(old) => Self::Color(Latest::new(old.value, stamp)),
            Self::Order(old) => Self::Order(Latest::new(old.value, stamp)),
            Self::Gone(old) => Self::Gone(Latest::new(old.value, stamp)),
            Self::Letter(at, old) => Self::Letter(at, Latest::new(old.value, stamp)),
        }
    }

    /// Which property of which thing this is, no matter which value it has.
    fn name(&self, item: usize) -> Name {
        let (property, letter) = match self {
            Self::Place(_) => (0, 0),
            Self::Size(_) => (1, 0),
            Self::Color(_) => (2, 0),
            Self::Order(_) => (3, 0),
            Self::Gone(_) => (4, 0),
            Self::Letter(at, _) => (5, *at),
        };
        (item, property, letter)
    }
}

type Name = (usize, u8, usize);

/// What one of my changes replaced.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Change {
    pub item: usize,
    pub before: Property,
    /// The stamp of my change. If the property has another one by now, somebody else has changed
    /// it since, and undo must not take that away from them.
    pub wrote: Stamp,
}

/// What is undone at once.
#[derive(Clone, Debug, Default)]
pub(crate) struct Step(BTreeMap<Name, Change>);

impl Step {
    pub fn add(&mut self, new: Change) {
        // While something is dragged it gets a hundred new places. Only what was there before the
        // first one matters.
        let change = self.0.entry(new.before.name(new.item)).or_insert(new);
        change.wrote = new.wrote;
    }

    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }

    pub fn changes(&self) -> impl Iterator<Item = &Change> {
        self.0.values()
    }
}

/// The steps of one person. The steps of others are not in here.
#[derive(Clone, Debug, Default)]
pub(crate) struct History {
    pub undo: Vec<Step>,
    pub redo: Vec<Step>,
    /// The next change belongs to the last step.
    open: bool,
}

impl History {
    /// Remembers a change.
    pub fn note(&mut self, change: Change) {
        self.redo.clear();
        if !self.open || self.undo.is_empty() {
            self.undo.push(Step::default());
            if self.undo.len() > MOST_STEPS {
                self.undo.remove(0);
            }
            self.open = true;
        }
        self.undo.last_mut().expect("there is a step now").add(change);
    }

    /// The next change starts a new step.
    pub fn finish_step(&mut self) {
        self.open = false;
    }

    /// Undo and redo write an old value again, with a new stamp. All other steps that wait for the
    /// old stamp have to know.
    pub fn rename(&mut self, item: usize, property: &Property, new: Stamp) {
        let (name, old) = (property.name(item), property.stamp());
        for step in self.undo.iter_mut().chain(&mut self.redo) {
            if let Some(change) = step.0.get_mut(&name).filter(|change| change.wrote == old) {
                change.wrote = new;
            }
        }
    }
}
