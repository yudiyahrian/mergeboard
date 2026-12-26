//! The door for the app, which is written in Dart.
//!
//! There is only one thing to do here: ask. A request goes in as bytes and the answer comes out as
//! bytes. So it is the same in a browser (WebAssembly) and on a computer or a phone (FFI). The
//! other side of the door is `app/lib/core/`.

use crate::board::Board;
use crate::link::{Heard, Link};
use crate::stamp::{Seen, Stamp};
use crate::wire::{Reader, Trouble, Writer};

/// The first byte of a request.
mod ask {
    pub const ADD: u8 = 1;
    pub const DRAW: u8 = 2;
    pub const PLACE: u8 = 3;
    pub const RESIZE: u8 = 4;
    pub const PAINT: u8 = 5;
    pub const FRONT: u8 = 6;
    pub const REMOVE: u8 = 7;
    pub const WRITE: u8 = 8;
    pub const CURSOR: u8 = 9;
    pub const FINISH_STEP: u8 = 10;
    pub const UNDO: u8 = 11;
    pub const REDO: u8 = 12;
    pub const LOOK: u8 = 13;
    pub const HELLO: u8 = 14;
    pub const HEAR: u8 = 15;
    pub const TELL: u8 = 16;
    pub const SAVE: u8 = 17;
    pub const LOAD: u8 = 18;
}

/// The first byte of an answer.
const FINE: u8 = 0;
const BROKEN: u8 = 1;
const GAP: u8 = 2;

/// Where I am writing. A cursor belongs to the letter on its left, so it stays there when others
/// write in the same text.
#[derive(Clone, Copy, Debug)]
struct Cursor {
    item: usize,
    from: Stamp,
    to: Stamp,
}

/// Everything that belongs to one person in the app.
#[derive(Debug)]
pub struct Desk {
    board: Board,
    link: Link,
    cursor: Option<Cursor>,
    /// Holds the request first and then the answer.
    paper: Vec<u8>,
}

impl Desk {
    fn new(me: u64) -> Self {
        Self { board: Board::new(me), link: Link::default(), cursor: None, paper: Vec::new() }
    }

    fn ask(&mut self) {
        let request = std::mem::take(&mut self.paper);
        let mut answer = Writer(vec![FINE]);
        match self.answer(&mut Reader(&request), &mut answer) {
            Ok(()) => self.paper = answer.0,
            Err(Trouble::Broken) => self.paper = vec![BROKEN],
            Err(Trouble::Gap) => self.paper = vec![GAP],
        }
    }

    /// Everything that can be asked for. Lengths and places in a text are counted in Unicode
    /// characters.
    fn answer(&mut self, from: &mut Reader<'_>, to: &mut Writer) -> Result<(), Trouble> {
        let board = &mut self.board;
        match from.byte()? {
            ask::ADD => {
                let (kind, color) = (from.kind()?, from.color()?);
                to.num(board.add(kind, color, from.point()?, from.point()?) as u64);
            }
            ask::DRAW => {
                let item = item(board, from)?;
                let points = (0..from.count()?).map(|_| from.point()).collect::<Result<Vec<_>, _>>()?;
                board.draw(item, &points);
            }
            ask::PLACE => board.place(item(board, from)?, from.point()?),
            ask::RESIZE => board.resize(item(board, from)?, from.point()?),
            ask::PAINT => board.paint(item(board, from)?, from.color()?),
            ask::FRONT => board.to_front(item(board, from)?),
            ask::REMOVE => board.remove(item(board, from)?),
            ask::WRITE => {
                let item = item(board, from)?;
                let (at, cut) = (number(from)?, number(from)?);
                board.write(item, at, cut, from.text()?);
            }
            ask::CURSOR => {
                self.cursor = if from.flag()? {
                    let item = item(board, from)?;
                    let text = &board.items()[item].text;
                    Some(Cursor { item, from: text.anchor(number(from)?), to: text.anchor(number(from)?) })
                } else {
                    None
                };
            }
            ask::FINISH_STEP => board.finish_step(),
            ask::UNDO => to.byte(board.undo().into()),
            ask::REDO => to.byte(board.redo().into()),
            ask::LOOK => self.look(to),
            ask::HELLO => {
                self.link = Link::default();
                to.0.extend(Link::hello(board));
            }
            ask::HEAR => match self.link.hear(board, from.0)? {
                Heard::Hello => to.byte(0),
                Heard::Changes => to.byte(1),
                Heard::Person(person) => {
                    to.byte(2);
                    to.0.extend(person.to_le_bytes());
                }
                Heard::Left(person) => {
                    to.byte(3);
                    to.0.extend(person.to_le_bytes());
                }
            },
            ask::TELL => to.0.extend(self.link.tell(board).unwrap_or_default()),
            ask::SAVE => to.0.extend(board.changes_since(&Seen::default())),
            ask::LOAD => board.merge(from.0)?,
            _ => return Err(Trouble::Broken),
        }
        Ok(())
    }

    /// What there is to see: only the things that changed since the last look.
    fn look(&mut self, to: &mut Writer) {
        to.byte(self.board.can_undo().into());
        to.byte(self.board.can_redo().into());
        to.num(self.link.waiting(&self.board) as u64);
        let changed = self.board.take_changed();
        to.num(changed.len() as u64);
        for at in changed {
            let item = &self.board.items()[at];
            to.num(at as u64);
            to.num(item.id.time);
            to.0.extend(item.id.by.to_le_bytes());
            to.byte(item.kind as u8);
            to.byte(item.gone.value.into());
            to.byte(item.color.value);
            to.int(item.order.value);
            to.point(item.place.value);
            to.point(item.size.value);
            to.num(item.path.len() as u64);
            for &(_, point) in &item.path {
                to.point(point);
            }
            to.text(&item.text.read());
            let cursor = self.cursor.filter(|cursor| cursor.item == at);
            to.byte(cursor.is_some().into());
            if let Some(cursor) = cursor {
                to.num(item.text.cursor(cursor.from) as u64);
                to.num(item.text.cursor(cursor.to) as u64);
            }
        }
    }
}

fn number(from: &mut Reader<'_>) -> Result<usize, Trouble> {
    from.num().and_then(|number| usize::try_from(number).map_err(|_| Trouble::Broken))
}

fn item(board: &Board, from: &mut Reader<'_>) -> Result<usize, Trouble> {
    number(from).and_then(|item| if item < board.items().len() { Ok(item) } else { Err(Trouble::Broken) })
}

/// The functions that Dart calls. All of them want the pointer that `mergeboard_open` returned.
#[allow(unsafe_code)]
mod door {
    use super::Desk;

    /// The two halves of a random number, because JavaScript has no numbers this long.
    #[unsafe(no_mangle)]
    pub extern "C" fn mergeboard_open(high: u32, low: u32) -> *mut Desk {
        Box::into_raw(Box::new(Desk::new(u64::from(high) << 32 | u64::from(low))))
    }

    /// # Safety
    /// The pointer comes from `mergeboard_open` and is not used again.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn mergeboard_close(desk: *mut Desk) {
        // SAFETY: the caller promises it.
        drop(unsafe { Box::from_raw(desk) });
    }

    /// Where to write a request of this length.
    ///
    /// # Safety
    /// The pointer comes from `mergeboard_open`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn mergeboard_paper(desk: *mut Desk, length: usize) -> *mut u8 {
        // SAFETY: the caller promises it.
        let desk = unsafe { &mut *desk };
        desk.paper.clear();
        desk.paper.resize(length, 0);
        desk.paper.as_mut_ptr()
    }

    /// Reads the request and returns the length of the answer.
    ///
    /// # Safety
    /// The pointer comes from `mergeboard_open`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn mergeboard_ask(desk: *mut Desk) -> usize {
        // SAFETY: the caller promises it.
        let desk = unsafe { &mut *desk };
        desk.ask();
        desk.paper.len()
    }

    /// Where the answer is, until the next request.
    ///
    /// # Safety
    /// The pointer comes from `mergeboard_open`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn mergeboard_answer(desk: *const Desk) -> *const u8 {
        // SAFETY: the caller promises it.
        unsafe { &*desk }.paper.as_ptr()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ask(desk: &mut Desk, request: &[u8]) -> Vec<u8> {
        desk.paper = request.to_vec();
        desk.ask();
        desk.paper.clone()
    }

    #[test]
    fn a_note_is_added_and_can_be_looked_at() {
        let mut desk = Desk::new(7);
        // A note with color 2 at (1, -1), and the size (2, 3).
        assert_eq!(ask(&mut desk, &[ask::ADD, 1, 2, 2, 1, 4, 6]), [FINE, 0]);
        assert_eq!(ask(&mut desk, &[ask::WRITE, 0, 0, 0, 2, b'H', b'i']), [FINE]);
        assert_eq!(ask(&mut desk, &[ask::CURSOR, 1, 0, 1, 2]), [FINE]);
        let me = 7_u64.to_le_bytes();
        let seen = [&[FINE, 1, 0, 0, 1, 0, 1], &me[..], &[1, 0, 2, 0, 2, 1, 4, 6, 0, 2, b'H', b'i', 1, 1, 2]].concat();
        assert_eq!(ask(&mut desk, &[ask::LOOK]), seen);
        assert_eq!(ask(&mut desk, &[ask::LOOK]), [FINE, 1, 0, 0, 0], "nothing new");
    }

    #[test]
    fn strange_requests_are_refused() {
        let mut desk = Desk::new(7);
        assert_eq!(ask(&mut desk, &[]), [BROKEN]);
        assert_eq!(ask(&mut desk, &[99]), [BROKEN]);
        assert_eq!(ask(&mut desk, &[ask::PLACE, 3, 0, 0]), [BROKEN], "there is no such thing");
        assert_eq!(ask(&mut desk, &[ask::ADD, 9, 0, 0, 0, 0, 0]), [BROKEN], "there is no such kind");
        assert_eq!(ask(&mut desk, &[ask::HEAR, 77]), [BROKEN]);
    }

    #[test]
    fn two_desks_can_talk() {
        let (mut ana, mut ben) = (Desk::new(1), Desk::new(2));
        ask(&mut ana, &[ask::ADD, 2, 0, 0, 0, 8, 8]);
        let hello = ask(&mut ben, &[ask::HELLO]);
        assert_eq!(ask(&mut ana, &[&[ask::HEAR], &hello[1..]].concat()), [FINE, 0]);
        let news = ask(&mut ana, &[ask::TELL]);
        assert_eq!(ask(&mut ben, &[&[ask::HEAR], &news[1..]].concat()), [FINE, 1]);
        assert_eq!(ask(&mut ana, &[ask::TELL]), [FINE], "there is nothing else to tell");
        assert_eq!(ask(&mut ben, &[ask::SAVE]), ask(&mut ana, &[ask::SAVE]));
    }
}
