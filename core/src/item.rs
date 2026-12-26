//! The things on a board.

use crate::stamp::{Latest, Stamp};
use crate::text::Text;

/// How many colors there are. Which ones is up to the app.
pub const COLORS: u8 = 6;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Kind {
    Pen,
    Note,
    Box,
    Circle,
    Arrow,
}

impl Kind {
    pub const ALL: [Self; 5] = [Self::Pen, Self::Note, Self::Box, Self::Circle, Self::Arrow];
}

/// Whole numbers, so nothing is ever rounded in two different ways. The app uses eighths of a
/// pixel.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct Point {
    pub x: i32,
    pub y: i32,
}

impl Point {
    pub const fn new(x: i32, y: i32) -> Self {
        Self { x, y }
    }
}

/// One thing on the board. Every property is a [`Latest`] value of its own. So when one person
/// moves a note while another one gives it a new color, both happen.
#[derive(Clone, Debug)]
pub struct Item {
    /// The change that made it. Nobody else ever uses the same stamp, so this is its name as well.
    pub id: Stamp,
    pub kind: Kind,
    pub place: Latest<Point>,
    /// Not used by a pen. For an arrow this is the way from its start to its tip.
    pub size: Latest<Point>,
    pub color: Latest<u8>,
    /// Higher is further in front. If two are the same, the newer thing is in front.
    pub order: Latest<i64>,
    /// Things that are gone stay in the list. If somebody who was offline still sends a change,
    /// there is a place for it, and undo can bring them back.
    pub gone: Latest<bool>,
    /// The line of a pen, seen from `place`, with the time when every point was added. Only the
    /// one who draws it adds points, so there is nothing to merge.
    pub path: Vec<(u64, Point)>,
    pub text: Text,
}

impl Item {
    pub(crate) fn new(id: Stamp, kind: Kind) -> Self {
        Self {
            id,
            kind,
            place: Latest::new(Point::default(), Stamp::NEVER),
            size: Latest::new(Point::default(), Stamp::NEVER),
            color: Latest::new(0, Stamp::NEVER),
            order: Latest::new(0, Stamp::NEVER),
            gone: Latest::new(false, Stamp::NEVER),
            path: Vec::new(),
            text: Text::default(),
        }
    }

    /// To sort things from the back to the front.
    pub fn depth(&self) -> (i64, Stamp) {
        (self.order.value, self.id)
    }
}
