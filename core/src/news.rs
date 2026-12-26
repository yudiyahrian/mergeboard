//! What one board knows and another one does not.

use crate::item::{Item, Kind, Point};
use crate::stamp::{Latest, Seen, Stamp};
use crate::wire::{Reader, Trouble, Writer};

/// Everything from one author after `from`, up to `to`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Span {
    pub by: u64,
    pub from: u64,
    pub to: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct NewLetter {
    pub id: Stamp,
    pub glyph: char,
    pub parent: Stamp,
    pub after: bool,
}

/// The new properties of one thing.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct ItemNews {
    pub id: Stamp,
    /// Only if the thing itself is new.
    pub kind: Option<Kind>,
    pub place: Option<Latest<Point>>,
    pub size: Option<Latest<Point>>,
    pub color: Option<Latest<u8>>,
    pub order: Option<Latest<i64>>,
    pub gone: Option<Latest<bool>>,
    pub path: Vec<(u64, Point)>,
    pub letters: Vec<NewLetter>,
    /// Letters that were removed or brought back.
    pub marks: Vec<(Stamp, Latest<bool>)>,
}

impl ItemNews {
    fn gather(item: &Item, theirs: &Seen) -> Option<Self> {
        fn new<T: Copy>(value: &Latest<T>, theirs: &Seen) -> Option<Latest<T>> {
            (!theirs.knows(value.stamp)).then_some(*value)
        }
        let known = theirs.up_to(item.id.by);
        let first = item.path.partition_point(|&(time, _)| time <= known);
        let letters = item.text.letters();
        let new_letter = |letter: &&crate::text::Letter| !theirs.knows(letter.id);
        let new_mark =
            |letter: &&crate::text::Letter| letter.gone.stamp != letter.id && !theirs.knows(letter.gone.stamp);
        let news = Self {
            id: item.id,
            kind: (!theirs.knows(item.id)).then_some(item.kind),
            place: new(&item.place, theirs),
            size: new(&item.size, theirs),
            color: new(&item.color, theirs),
            order: new(&item.order, theirs),
            gone: new(&item.gone, theirs),
            path: item.path[first..].to_vec(),
            letters: letters
                .iter()
                .filter(new_letter)
                .map(|letter| NewLetter {
                    id: letter.id,
                    glyph: letter.glyph,
                    parent: item.text.letter(letter.parent).id,
                    after: letter.after,
                })
                .collect(),
            marks: letters.iter().filter(new_mark).map(|letter| (letter.id, letter.gone)).collect(),
        };
        (news.parts() != 0).then_some(news)
    }

    /// One bit for each part that is there.
    fn parts(&self) -> u8 {
        [
            self.kind.is_some(),
            self.place.is_some(),
            self.size.is_some(),
            self.color.is_some(),
            self.order.is_some(),
            self.gone.is_some(),
            !self.path.is_empty(),
            !(self.letters.is_empty() && self.marks.is_empty()),
        ]
        .into_iter()
        .rev()
        .fold(0, |bits, is_there| bits << 1 | u8::from(is_there))
    }
}

/// Everything that `theirs` does not cover.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct News {
    pub spans: Vec<Span>,
    pub items: Vec<ItemNews>,
}

impl News {
    pub fn gather(items: &[Item], mine: &Seen, theirs: &Seen) -> Self {
        let span = |stamp: Stamp| Span { by: stamp.by, from: theirs.up_to(stamp.by), to: stamp.time };
        Self {
            spans: mine.iter().map(span).filter(|span| span.to > span.from).collect(),
            items: items.iter().filter_map(|item| ItemNews::gather(item, theirs)).collect(),
        }
    }

    /// The number of an author is long, so a message has a list of them, and everything else only
    /// says which one it is.
    pub fn write(&self, to: &mut Writer) {
        let mut body = Body { spans: self.spans.clone(), writer: Writer::default() };
        body.writer.num(self.items.len() as u64);
        for item in &self.items {
            body.item(item);
        }
        to.num(body.spans.len() as u64);
        for Span { by, from, to: end } in body.spans {
            to.0.extend(by.to_le_bytes());
            to.num(from);
            to.num(end.saturating_sub(from));
        }
        to.0.extend(body.writer.0);
    }

    pub fn read(from: &mut Reader<'_>) -> Result<Self, Trouble> {
        let mut spans = Vec::new();
        for _ in 0..from.count()? {
            let (by, start, length) = (from.person()?, from.time()?, from.time()?);
            let to = Some(start + length).filter(|&to| to < crate::wire::END_OF_TIME).ok_or(Trouble::Broken)?;
            spans.push(Span { by, from: start, to });
        }
        let count = from.count()?;
        let mut body = BodyReader { spans: &spans, from };
        let items = (0..count).map(|_| body.item()).collect::<Result<_, _>>()?;
        // The others were only in the list for their number.
        spans.retain(|span| span.to > span.from);
        Ok(Self { spans, items })
    }
}

struct Body {
    spans: Vec<Span>,
    writer: Writer,
}

impl Body {
    fn stamp(&mut self, stamp: Stamp) {
        let place = self.spans.iter().position(|span| span.by == stamp.by).unwrap_or_else(|| {
            self.spans.push(Span { by: stamp.by, from: 0, to: 0 });
            self.spans.len() - 1
        });
        self.writer.num(place as u64 + 1);
        self.writer.num(stamp.time);
    }

    /// Something that is new usually has the stamp of the thing it belongs to. That is one byte.
    fn stamp_in(&mut self, stamp: Stamp, item: Stamp) {
        if stamp == item { self.writer.num(0) } else { self.stamp(stamp) }
    }

    fn item(&mut self, item: &ItemNews) {
        self.stamp(item.id);
        self.writer.byte(item.parts());
        if let Some(kind) = item.kind {
            self.writer.byte(kind as u8);
        }
        for Latest { value, stamp } in [item.place, item.size].into_iter().flatten() {
            self.stamp_in(stamp, item.id);
            self.writer.point(value);
        }
        if let Some(Latest { value, stamp }) = item.color {
            self.stamp_in(stamp, item.id);
            self.writer.byte(value);
        }
        if let Some(Latest { value, stamp }) = item.order {
            self.stamp_in(stamp, item.id);
            self.writer.int(value);
        }
        if let Some(Latest { value, stamp }) = item.gone {
            self.stamp_in(stamp, item.id);
            self.writer.byte(value.into());
        }
        if !item.path.is_empty() {
            self.path(item);
        }
        if !(item.letters.is_empty() && item.marks.is_empty()) {
            self.text(item);
        }
    }

    /// The points of a line are close to each other, so only the way from one to the next is sent.
    fn path(&mut self, item: &ItemNews) {
        self.writer.num(item.path.len() as u64);
        let (mut time, mut last) = (item.id.time, Point::default());
        for &(next, point) in &item.path {
            self.writer.num(next - time);
            self.writer.int(i64::from(point.x) - i64::from(last.x));
            self.writer.int(i64::from(point.y) - i64::from(last.y));
            (time, last) = (next, point);
        }
    }

    /// Letters that were written one after the other become one word.
    fn text(&mut self, item: &ItemNews) {
        let words = item.letters.chunk_by(|a, b| b.parent == a.id && b.after && b.id == next(a.id));
        self.writer.num(words.clone().count() as u64);
        for word in words {
            self.stamp(word[0].id);
            self.stamp_in(word[0].parent, Stamp::NEVER);
            self.writer.byte(word[0].after.into());
            self.writer.text(&word.iter().map(|letter| letter.glyph).collect::<String>());
        }
        let mut marks = item.marks.clone();
        marks.sort_by_key(|&(letter, gone)| (gone.stamp, letter.by, letter.time));
        let runs = marks.chunk_by(|a, b| a.1 == b.1 && b.0 == next(a.0));
        self.writer.num(runs.clone().count() as u64);
        for run in runs {
            let (letter, gone) = run[0];
            self.stamp(gone.stamp);
            self.writer.byte(gone.value.into());
            self.stamp(letter);
            self.writer.num(run.len() as u64);
        }
    }
}

fn next(stamp: Stamp) -> Stamp {
    Stamp { time: stamp.time + 1, by: stamp.by }
}

struct BodyReader<'a, 'b> {
    spans: &'a [Span],
    from: &'a mut Reader<'b>,
}

impl<'b> BodyReader<'_, 'b> {
    /// `None` if it is the stamp of the thing itself.
    fn maybe_stamp(&mut self) -> Result<Option<Stamp>, Trouble> {
        let place = self.from.num()?;
        if place == 0 {
            return Ok(None);
        }
        let place = usize::try_from(place - 1).map_err(|_| Trouble::Broken)?;
        let by = self.spans.get(place).ok_or(Trouble::Broken)?.by;
        Ok(Some(Stamp { time: self.from.time()?, by }))
    }

    fn stamp(&mut self) -> Result<Stamp, Trouble> {
        self.maybe_stamp()?.ok_or(Trouble::Broken)
    }

    /// The stamp of a change in this message. It cannot be newer than what the message promises.
    fn new_stamp(&mut self, item: Stamp) -> Result<Stamp, Trouble> {
        let stamp = self.maybe_stamp()?.unwrap_or(item);
        if self.is_new(stamp) { Ok(stamp) } else { Err(Trouble::Broken) }
    }

    fn is_new(&self, stamp: Stamp) -> bool {
        self.spans.iter().any(|span| span.by == stamp.by && stamp.time > span.from && stamp.time <= span.to)
    }

    fn property<T>(
        &mut self,
        is_there: bool,
        item: Stamp,
        read: impl FnOnce(&mut Reader<'b>) -> Result<T, Trouble>,
    ) -> Result<Option<Latest<T>>, Trouble> {
        if !is_there {
            return Ok(None);
        }
        let stamp = self.new_stamp(item)?;
        Ok(Some(Latest::new(read(self.from)?, stamp)))
    }

    fn item(&mut self) -> Result<ItemNews, Trouble> {
        let id = self.stamp()?;
        let parts = self.from.byte()?;
        let has = |part: u8| parts >> part & 1 == 1;
        if has(0) && !self.is_new(id) {
            return Err(Trouble::Broken);
        }
        let mut news = ItemNews {
            id,
            kind: if has(0) { Some(self.from.kind()?) } else { None },
            place: self.property(has(1), id, Reader::point)?,
            size: self.property(has(2), id, Reader::point)?,
            color: self.property(has(3), id, Reader::color)?,
            order: self.property(has(4), id, Reader::int)?,
            gone: self.property(has(5), id, Reader::flag)?,
            path: Vec::new(),
            letters: Vec::new(),
            marks: Vec::new(),
        };
        if has(6) {
            news.path = self.path(id)?;
        }
        if has(7) {
            self.text(&mut news)?;
        }
        Ok(news)
    }

    fn path(&mut self, id: Stamp) -> Result<Vec<(u64, Point)>, Trouble> {
        let (mut time, mut last) = (id.time, Point::default());
        let mut path = Vec::new();
        for _ in 0..self.from.count()? {
            time += self.from.time()?;
            let mut coordinate = |last: i32| {
                let way = self.from.int()?;
                way.checked_add(last.into()).and_then(|x| i32::try_from(x).ok()).ok_or(Trouble::Broken)
            };
            last = Point::new(coordinate(last.x)?, coordinate(last.y)?);
            if !self.is_new(Stamp { time, by: id.by }) {
                return Err(Trouble::Broken);
            }
            path.push((time, last));
        }
        Ok(path)
    }

    fn text(&mut self, news: &mut ItemNews) -> Result<(), Trouble> {
        for _ in 0..self.from.count()? {
            let mut id = self.stamp()?;
            let mut parent = self.maybe_stamp()?.unwrap_or(Stamp::NEVER);
            let mut after = self.from.flag()?;
            for glyph in self.from.text()?.chars() {
                if !self.is_new(id) {
                    return Err(Trouble::Broken);
                }
                news.letters.push(NewLetter { id, glyph, parent, after });
                (parent, after, id) = (id, true, next(id));
            }
        }
        for _ in 0..self.from.count()? {
            let stamp = self.stamp()?;
            let gone = Latest::new(self.from.flag()?, stamp);
            let mut letter = self.stamp()?;
            let count = self.from.num()?;
            // A run of letters is short in a message, however long it is. So the limit is how many
            // letters there can be at all.
            if !self.is_new(stamp) || count > MOST_LETTERS {
                return Err(Trouble::Broken);
            }
            for _ in 0..count {
                news.marks.push((letter, gone));
                letter = next(letter);
            }
        }
        Ok(())
    }
}

/// A single change cannot remove more letters than this.
const MOST_LETTERS: u64 = 100_000;
