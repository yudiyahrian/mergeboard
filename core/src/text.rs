//! Text that many people can write at the same time.

use crate::stamp::{Latest, Stamp};
use std::collections::HashMap;

/// A place in the list of letters. The first one is not a letter, it is where the text starts.
const START: usize = 0;

/// One letter. It never moves and it is never thrown away, because somebody who is offline may
/// just be writing next to it.
#[derive(Clone, Debug)]
pub(crate) struct Letter {
    pub id: Stamp,
    pub glyph: char,
    /// The letter next to which this one was written, and on which side of it.
    pub parent: usize,
    pub after: bool,
    pub gone: Latest<bool>,
    before_it: Vec<usize>,
    after_it: Vec<usize>,
}

/// A text is a tree of letters (the CRDT is called Fugue). Numbers like "the fifth letter" would
/// mean something else for everybody, but "right after this letter" is the same for all.
///
/// To read it, go through the tree: first what was written before a letter, then the letter, then
/// what was written after it. A word is a branch of its own, so when two people write at the same
/// place, their words stand next to each other and the letters are not mixed.
#[derive(Clone, Debug)]
pub struct Text {
    letters: Vec<Letter>,
    find: HashMap<Stamp, usize>,
    /// All letters in reading order, also the ones that are gone.
    order: Vec<usize>,
}

impl Default for Text {
    fn default() -> Self {
        let start = Letter {
            id: Stamp::NEVER,
            glyph: ' ',
            parent: START,
            after: true,
            gone: Latest::new(true, Stamp::NEVER),
            before_it: Vec::new(),
            after_it: Vec::new(),
        };
        Self { letters: vec![start], find: HashMap::from([(Stamp::NEVER, START)]), order: Vec::new() }
    }
}

impl Text {
    /// The letters that can be seen, in reading order.
    fn seen(&self) -> impl Iterator<Item = usize> + '_ {
        self.order.iter().copied().filter(|&at| !self.letters[at].gone.value)
    }

    pub fn read(&self) -> String {
        self.seen().map(|at| self.letters[at].glyph).collect()
    }

    pub fn is_empty(&self) -> bool {
        self.seen().next().is_none()
    }

    /// All letters. Every letter comes after the one next to which it was written.
    pub(crate) fn letters(&self) -> &[Letter] {
        &self.letters[1..]
    }

    pub(crate) fn letter(&self, at: usize) -> &Letter {
        &self.letters[at]
    }

    pub(crate) fn letter_mut(&mut self, at: usize) -> &mut Letter {
        &mut self.letters[at]
    }

    pub(crate) fn find(&self, id: Stamp) -> Option<usize> {
        self.find.get(&id).copied()
    }

    /// The letters from `at` on, `count` of them.
    pub(crate) fn part(&self, at: usize, count: usize) -> Vec<usize> {
        self.seen().skip(at).take(count).collect()
    }

    /// Writes a word after `left`, which is the start or a letter from [`Self::part`]. The new
    /// letters are gone until somebody says that they are not, so that undo knows what was there
    /// before.
    pub(crate) fn write(&mut self, left: usize, word: &[(char, Stamp)]) -> Vec<usize> {
        let Some((&(glyph, id), rest)) = word.split_first() else {
            return Vec::new();
        };
        let place = if left == START { 0 } else { 1 + self.order.iter().position(|&at| at == left).unwrap_or(0) };
        // If something was already written after the left letter, then the next letter stands at
        // the end of a branch, and there is room before it.
        let is_free = self.letters[left].after_it.is_empty();
        let (parent, after) = if is_free { (left, true) } else { (self.order[place], false) };
        let mut new = vec![self.hang(id, glyph, parent, after)];
        for &(glyph, id) in rest {
            new.push(self.hang(id, glyph, new[new.len() - 1], true));
        }
        for &at in &new {
            self.letters[at].gone = Latest::new(true, Stamp::NEVER);
        }
        self.order.splice(place..place, new.iter().copied());
        new
    }

    /// Adds a letter that somebody else wrote. [`Self::sort`] has to follow.
    pub(crate) fn add(&mut self, id: Stamp, glyph: char, parent: usize, after: bool) {
        if !self.find.contains_key(&id) {
            self.hang(id, glyph, parent, after);
        }
    }

    fn hang(&mut self, id: Stamp, glyph: char, parent: usize, after: bool) -> usize {
        let at = self.letters.len();
        let siblings = if after { &self.letters[parent].after_it } else { &self.letters[parent].before_it };
        // Two people wrote at the same place. The order does not matter, but it has to be the
        // same for everybody.
        let place = siblings.partition_point(|&other| self.letters[other].id < id);
        let siblings = if after { &mut self.letters[parent].after_it } else { &mut self.letters[parent].before_it };
        siblings.insert(place, at);
        let gone = Latest::new(false, id);
        self.letters.push(Letter { id, glyph, parent, after, gone, before_it: Vec::new(), after_it: Vec::new() });
        self.find.insert(id, at);
        at
    }

    /// Finds the reading order again. This is not a recursion, because a tree is as deep as the
    /// text is long.
    pub(crate) fn sort(&mut self) {
        self.order.clear();
        let mut path = vec![(START, false)];
        while let Some((at, is_left_done)) = path.pop() {
            let letter = &self.letters[at];
            if is_left_done {
                if at != START {
                    self.order.push(at);
                }
                path.extend(letter.after_it.iter().rev().map(|&next| (next, false)));
            } else {
                path.push((at, true));
                path.extend(letter.before_it.iter().rev().map(|&next| (next, false)));
            }
        }
    }

    /// The letter to the left of a cursor. It stays the same when others write somewhere else.
    pub fn anchor(&self, cursor: usize) -> Stamp {
        let left = cursor.checked_sub(1).and_then(|n| self.seen().nth(n));
        self.letters[left.unwrap_or(START)].id
    }

    /// Where the cursor is now.
    pub fn cursor(&self, anchor: Stamp) -> usize {
        let Some(left) = self.find(anchor).filter(|&at| at != START) else {
            return 0;
        };
        let end = self.order.iter().position(|&at| at == left).map_or(0, |n| n + 1);
        self.order[..end].iter().filter(|&&at| !self.letters[at].gone.value).count()
    }
}
