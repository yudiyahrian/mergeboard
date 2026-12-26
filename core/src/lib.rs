//! A whiteboard that many people can change at the same time, even offline.
//!
//! Everybody has a whole [`Board`] of their own and changes it right away. When two of them talk
//! to each other over a [`Link`], both end up with the same board, no matter who was offline, for
//! how long, or in which order the changes arrive. Nobody has to be asked, and there is no server
//! that decides. This is called a CRDT.

mod abi;
mod board;
mod history;
mod item;
mod link;
mod news;
mod stamp;
mod text;
mod wire;

pub use board::Board;
pub use item::{COLORS, Item, Kind, Point};
pub use link::{Heard, Link, left};
pub use stamp::{Latest, Seen, Stamp};
pub use text::Text;
pub use wire::Trouble;
