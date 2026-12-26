//! The board of one person.

use crate::history::{Change, History, Property, Step};
use crate::item::{COLORS, Item, Kind, Point};
use crate::news::{ItemNews, News};
use crate::stamp::{Latest, Seen, Stamp};
use crate::wire::{Reader, Trouble, Writer};
use std::collections::{BTreeSet, HashMap, HashSet};
use std::mem::replace;

/// A whole board, with everything that ever happened to it that still matters.
///
/// Things are known by their place in [`Self::items`]. It never changes, but it is a different one
/// for everybody. For all people together, a thing has its [`Item::id`].
#[derive(Clone, Debug)]
pub struct Board {
    me: u64,
    time: u64,
    seen: Seen,
    items: Vec<Item>,
    find: HashMap<Stamp, usize>,
    history: History,
    changed: BTreeSet<usize>,
}

impl Board {
    /// `me` has to be a number that nobody else uses, a random one will do.
    pub fn new(me: u64) -> Self {
        Self {
            me,
            time: 0,
            seen: Seen::default(),
            items: Vec::new(),
            find: HashMap::new(),
            history: History::default(),
            changed: BTreeSet::new(),
        }
    }

    pub fn me(&self) -> u64 {
        self.me
    }

    pub fn items(&self) -> &[Item] {
        &self.items
    }

    pub fn find(&self, id: Stamp) -> Option<usize> {
        self.find.get(&id).copied()
    }

    pub fn seen(&self) -> &Seen {
        &self.seen
    }

    /// The things that changed since the last time somebody asked.
    pub fn take_changed(&mut self) -> BTreeSet<usize> {
        std::mem::take(&mut self.changed)
    }

    // ---- changes by me

    fn tick(&mut self) -> Stamp {
        self.time += 1;
        let stamp = Stamp { time: self.time, by: self.me };
        self.seen.add(stamp);
        stamp
    }

    fn swap(&mut self, item: usize, new: Property) -> Property {
        self.changed.insert(item);
        let item = &mut self.items[item];
        match new {
            Property::Place(new) => Property::Place(replace(&mut item.place, new)),
            Property::Size(new) => Property::Size(replace(&mut item.size, new)),
            Property::Color(new) => Property::Color(replace(&mut item.color, new)),
            Property::Order(new) => Property::Order(replace(&mut item.order, new)),
            Property::Gone(new) => Property::Gone(replace(&mut item.gone, new)),
            Property::Letter(at, new) => Property::Letter(at, replace(&mut item.text.letter_mut(at).gone, new)),
        }
    }

    fn change(&mut self, item: usize, new: Property) {
        let before = self.swap(item, new);
        self.history.note(Change { item, before, wrote: new.stamp() });
    }

    /// Puts a new thing in front of all others.
    pub fn add(&mut self, kind: Kind, color: u8, place: Point, size: Point) -> usize {
        let id = self.tick();
        let mut item = Item::new(id, kind);
        item.place = Latest::new(place, id);
        item.size = Latest::new(size, id);
        item.color = Latest::new(color.min(COLORS - 1), id);
        item.order = Latest::new(self.front(), id);
        // To undo this means that the thing is gone.
        item.gone = Latest::new(true, Stamp::NEVER);
        let at = self.items.len();
        self.items.push(item);
        self.find.insert(id, at);
        self.change(at, Property::Gone(Latest::new(false, id)));
        at
    }

    fn front(&self) -> i64 {
        let there = self.items.iter().filter(|item| !item.gone.value);
        there.map(|item| item.order.value).max().map_or(0, |order| order.saturating_add(1))
    }

    /// Makes the line of my own pen longer.
    pub fn draw(&mut self, item: usize, points: &[Point]) {
        if self.items[item].id.by == self.me && self.items[item].kind == Kind::Pen && !points.is_empty() {
            let time = self.tick().time;
            self.items[item].path.extend(points.iter().map(|&point| (time, point)));
            self.changed.insert(item);
        }
    }

    pub fn place(&mut self, item: usize, place: Point) {
        if self.items[item].place.value != place {
            let stamp = self.tick();
            self.change(item, Property::Place(Latest::new(place, stamp)));
        }
    }

    pub fn resize(&mut self, item: usize, size: Point) {
        if self.items[item].size.value != size {
            let stamp = self.tick();
            self.change(item, Property::Size(Latest::new(size, stamp)));
        }
    }

    pub fn paint(&mut self, item: usize, color: u8) {
        if self.items[item].color.value != color && color < COLORS {
            let stamp = self.tick();
            self.change(item, Property::Color(Latest::new(color, stamp)));
        }
    }

    pub fn to_front(&mut self, item: usize) {
        let front = self.front();
        if self.items[item].order.value.saturating_add(1) < front || self.is_shared(item) {
            let stamp = self.tick();
            self.change(item, Property::Order(Latest::new(front, stamp)));
        }
    }

    /// Whether another thing has the same order, because two people put something to the front at
    /// the same time.
    fn is_shared(&self, item: usize) -> bool {
        let order = self.items[item].order.value;
        self.items.iter().enumerate().any(|(at, other)| at != item && !other.gone.value && other.order.value == order)
    }

    pub fn remove(&mut self, item: usize) {
        if !self.items[item].gone.value {
            let stamp = self.tick();
            self.change(item, Property::Gone(Latest::new(true, stamp)));
        }
    }

    /// Takes `cut` letters away at a place in the text, and writes others there.
    pub fn write(&mut self, item: usize, at: usize, cut: usize, text: &str) {
        let old = self.items[item].text.part(at, cut);
        if !old.is_empty() {
            let stamp = self.tick();
            for letter in old {
                self.change(item, Property::Letter(letter, Latest::new(true, stamp)));
            }
        }
        let left = at.checked_sub(1).and_then(|at| self.items[item].text.part(at, 1).first().copied());
        let word: Vec<_> = text.chars().map(|glyph| (glyph, self.tick())).collect();
        for letter in self.items[item].text.write(left.unwrap_or(0), &word) {
            let id = self.items[item].text.letter(letter).id;
            self.change(item, Property::Letter(letter, Latest::new(false, id)));
        }
    }

    // ---- undo

    /// What I do next can be undone on its own.
    pub fn finish_step(&mut self) {
        self.history.finish_step();
    }

    pub fn can_undo(&self) -> bool {
        !self.history.undo.is_empty()
    }

    pub fn can_redo(&self) -> bool {
        !self.history.redo.is_empty()
    }

    /// Takes back my own last step. What others did stays, also if they changed the same thing
    /// after me.
    pub fn undo(&mut self) -> bool {
        self.history.finish_step();
        while let Some(step) = self.history.undo.pop() {
            let back = self.reverse(&step);
            if !back.is_empty() {
                self.history.redo.push(back);
                return true;
            }
        }
        false
    }

    pub fn redo(&mut self) -> bool {
        self.history.finish_step();
        while let Some(step) = self.history.redo.pop() {
            let back = self.reverse(&step);
            if !back.is_empty() {
                self.history.undo.push(back);
                return true;
            }
        }
        false
    }

    /// Writes the old values again and returns how to reverse that.
    fn reverse(&mut self, step: &Step) -> Step {
        let mut back = Step::default();
        // If somebody else has changed something since, it stays as they want it.
        let mine: Vec<_> = step.changes().filter(|change| self.stamp_of(change) == change.wrote).copied().collect();
        if mine.is_empty() {
            return back;
        }
        let stamp = self.tick();
        for Change { item, before, .. } in mine {
            let now = self.swap(item, before.again(stamp));
            self.history.rename(item, &before, stamp);
            back.add(Change { item, before: now, wrote: stamp });
        }
        back
    }

    fn stamp_of(&self, change: &Change) -> Stamp {
        let item = &self.items[change.item];
        match change.before {
            Property::Place(_) => item.place.stamp,
            Property::Size(_) => item.size.stamp,
            Property::Color(_) => item.color.stamp,
            Property::Order(_) => item.order.stamp,
            Property::Gone(_) => item.gone.stamp,
            Property::Letter(at, _) => item.text.letter(at).gone.stamp,
        }
    }

    // ---- changes by others

    /// Everything on this board that somebody else does not know yet. For somebody who knows
    /// nothing this is the whole board, so it is also how a board is saved.
    pub fn changes_since(&self, theirs: &Seen) -> Vec<u8> {
        let mut writer = Writer::default();
        self.news_since(theirs).write(&mut writer);
        writer.0
    }

    /// How many things somebody else does not know yet, or not as they are now.
    pub fn count_since(&self, theirs: &Seen) -> usize {
        self.news_since(theirs).items.len()
    }

    pub(crate) fn news_since(&self, theirs: &Seen) -> News {
        News::gather(&self.items, &self.seen, theirs)
    }

    /// Adds what comes from [`Self::changes_since`] on another board. If there is any trouble,
    /// nothing changes.
    pub fn merge(&mut self, changes: &[u8]) -> Result<(), Trouble> {
        let mut reader = Reader(changes);
        let news = News::read(&mut reader)?;
        reader.end()?;
        self.merge_news(news).map(|_| ())
    }

    /// Returns what the others know now, at least.
    pub(crate) fn merge_news(&mut self, news: News) -> Result<Seen, Trouble> {
        if news.spans.iter().any(|span| self.seen.up_to(span.by) < span.from) {
            return Err(Trouble::Gap);
        }
        if !news.items.iter().all(|item| self.makes_sense(item)) {
            return Err(Trouble::Broken);
        }
        for item in news.items {
            self.merge_item(item);
        }
        let seen: Seen = news.spans.iter().map(|span| Stamp { by: span.by, time: span.to }).collect();
        self.seen.add_all(&seen);
        // My next change has to be newer than everything I know.
        self.time = seen.iter().map(|stamp| stamp.time).fold(self.time, u64::max);
        Ok(seen)
    }

    /// Whether everything is there that these changes are about.
    fn makes_sense(&self, news: &ItemNews) -> bool {
        let known = self.find(news.id).map(|at| &self.items[at]);
        let Some(kind) = known.map(|item| item.kind).or(news.kind) else {
            return false;
        };
        let mut new = HashSet::from([Stamp::NEVER]);
        let is_there = |new: &HashSet<Stamp>, letter: Stamp| {
            new.contains(&letter) || known.is_some_and(|item| item.text.find(letter).is_some())
        };
        let are_letters_fine = news.letters.iter().all(|letter| {
            let is_fine = is_there(&new, letter.parent);
            new.insert(letter.id);
            is_fine
        });
        are_letters_fine
            && news.marks.iter().all(|&(letter, _)| letter != Stamp::NEVER && is_there(&new, letter))
            && (news.path.is_empty() || kind == Kind::Pen)
    }

    fn merge_item(&mut self, news: ItemNews) {
        let at = self.find(news.id).unwrap_or_else(|| {
            let kind = news.kind.expect("checked in makes_sense");
            self.items.push(Item::new(news.id, kind));
            self.find.insert(news.id, self.items.len() - 1);
            self.items.len() - 1
        });
        self.changed.insert(at);
        let item = &mut self.items[at];
        news.place.map(|new| item.place.merge(new));
        news.size.map(|new| item.size.merge(new));
        news.color.map(|new| item.color.merge(new));
        news.order.map(|new| item.order.merge(new));
        news.gone.map(|new| item.gone.merge(new));

        let last = item.path.last().map_or(0, |&(time, _)| time);
        item.path.extend(news.path.into_iter().filter(|&(time, _)| time > last));

        let has_letters = !news.letters.is_empty();
        for letter in news.letters {
            let parent = item.text.find(letter.parent).expect("checked in makes_sense");
            item.text.add(letter.id, letter.glyph, parent, letter.after);
        }
        if has_letters {
            item.text.sort();
        }
        for (letter, gone) in news.marks {
            let letter = item.text.find(letter).expect("checked in makes_sense");
            item.text.letter_mut(letter).gone.merge(gone);
        }
    }
}
