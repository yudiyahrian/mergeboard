//! How two boards talk to each other.
//!
//! It is the same between two apps and between an app and the server, because the server just has
//! a board of its own. Both sides say hello first and tell what they know. From then on, each one
//! sends whatever the other one is missing. After a break they simply say hello again.

use crate::board::Board;
use crate::news::News;
use crate::stamp::Seen;
use crate::wire::{Reader, Trouble, Writer};

/// The first byte of a message.
const HELLO: u8 = 1;
const CHANGES: u8 = 2;
/// What does not belong to the board: where somebody points at right now. Nobody has to remember
/// it, so it is only passed on.
const PERSON: u8 = 3;
const LEFT: u8 = 4;

/// What was in a message.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Heard {
    /// They told what they know. [`Link::tell`] has something for them, probably.
    Hello,
    /// The board has changed.
    Changes,
    /// Where somebody points at. The rest of the message is up to the app.
    Person(u64),
    /// Somebody has closed their board.
    Left(u64),
}

/// One end of the connection to another board.
#[derive(Clone, Debug, Default)]
pub struct Link {
    /// What the other side knows, as far as we know. `None` until they said hello.
    theirs: Option<Seen>,
}

impl Link {
    /// The first message, and also the one after something got lost.
    pub fn hello(board: &Board) -> Vec<u8> {
        let mut message = Writer(vec![HELLO]);
        message.seen(board.seen());
        message.0
    }

    pub fn hear(&mut self, board: &mut Board, message: &[u8]) -> Result<Heard, Trouble> {
        let mut reader = Reader(message);
        let kind = reader.byte()?;
        let heard = match kind {
            HELLO => {
                self.theirs = Some(reader.seen()?);
                Heard::Hello
            }
            CHANGES => {
                let news = News::read(&mut reader)?;
                reader.clone().end()?;
                let seen = board.merge_news(news)?;
                if let Some(theirs) = &mut self.theirs {
                    theirs.add_all(&seen);
                }
                Heard::Changes
            }
            PERSON => return Ok(Heard::Person(reader.person()?)),
            LEFT => Heard::Left(reader.person()?),
            _ => return Err(Trouble::Broken),
        };
        reader.end()?;
        Ok(heard)
    }

    /// A message with everything the other side does not know yet, or `None` if they know it all.
    pub fn tell(&mut self, board: &Board) -> Option<Vec<u8>> {
        let theirs = self.theirs.as_mut().filter(|theirs| !theirs.knows_all(board.seen()))?;
        let mut message = Writer(vec![CHANGES]);
        board.news_since(theirs).write(&mut message);
        theirs.add_all(board.seen());
        Some(message.0)
    }

    /// How many things are waiting to be told.
    pub fn waiting(&self, board: &Board) -> usize {
        self.theirs.as_ref().map_or(0, |theirs| board.count_since(theirs))
    }
}

/// The message that somebody has closed their board.
pub fn left(person: u64) -> Vec<u8> {
    let mut message = vec![LEFT];
    message.extend(person.to_le_bytes());
    message
}
