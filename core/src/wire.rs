//! How changes travel: as few bytes as possible, and nothing in them is trusted.

use crate::item::{COLORS, Kind, Point};
use crate::stamp::{Seen, Stamp};

/// Times stay below this, so they are exact in JavaScript as well and never overflow.
pub(crate) const END_OF_TIME: u64 = 1 << 52;

/// Why a message could not be used.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Trouble {
    /// It is cut off or damaged.
    Broken,
    /// Another message that came before this one got lost. Saying hello again helps.
    Gap,
}

#[derive(Debug, Default)]
pub(crate) struct Writer(pub Vec<u8>);

impl Writer {
    pub fn byte(&mut self, value: u8) {
        self.0.push(value);
    }

    /// Seven bits per byte, so small numbers are short.
    pub fn num(&mut self, mut value: u64) {
        while value >= 0x80 {
            self.byte(value as u8 | 0x80);
            value >>= 7;
        }
        self.byte(value as u8);
    }

    /// The same for numbers around zero: 0, -1, 1, -2, 2 ...
    pub fn int(&mut self, value: i64) {
        self.num(((value << 1) ^ (value >> 63)) as u64);
    }

    pub fn point(&mut self, point: Point) {
        self.int(point.x.into());
        self.int(point.y.into());
    }

    pub fn text(&mut self, text: &str) {
        self.num(text.len() as u64);
        self.0.extend(text.as_bytes());
    }

    pub fn seen(&mut self, seen: &Seen) {
        self.num(seen.iter().count() as u64);
        for Stamp { time, by } in seen.iter() {
            self.0.extend(by.to_le_bytes());
            self.num(time);
        }
    }
}

#[derive(Clone, Debug)]
pub(crate) struct Reader<'a>(pub &'a [u8]);

impl<'a> Reader<'a> {
    pub fn bytes(&mut self, count: usize) -> Result<&'a [u8], Trouble> {
        let (start, rest) = self.0.split_at_checked(count).ok_or(Trouble::Broken)?;
        self.0 = rest;
        Ok(start)
    }

    pub fn byte(&mut self) -> Result<u8, Trouble> {
        Ok(self.bytes(1)?[0])
    }

    pub fn num(&mut self) -> Result<u64, Trouble> {
        let mut value = 0;
        for shift in (0..64).step_by(7) {
            let byte = self.byte()?;
            value |= u64::from(byte & 0x7F) << shift;
            if byte < 0x80 {
                return Ok(value);
            }
        }
        Err(Trouble::Broken)
    }

    pub fn int(&mut self) -> Result<i64, Trouble> {
        let value = self.num()?;
        Ok((value >> 1) as i64 ^ -((value & 1) as i64))
    }

    /// How many things follow. Each needs a byte at least, so a broken message cannot ask for more
    /// memory than it is long.
    pub fn count(&mut self) -> Result<usize, Trouble> {
        let count = self.num()?;
        if count <= self.0.len() as u64 { Ok(count as usize) } else { Err(Trouble::Broken) }
    }

    pub fn point(&mut self) -> Result<Point, Trouble> {
        let mut number = || i32::try_from(self.int()?).map_err(|_| Trouble::Broken);
        Ok(Point::new(number()?, number()?))
    }

    pub fn flag(&mut self) -> Result<bool, Trouble> {
        match self.byte()? {
            0 => Ok(false),
            1 => Ok(true),
            _ => Err(Trouble::Broken),
        }
    }

    pub fn kind(&mut self) -> Result<Kind, Trouble> {
        Kind::ALL.get(usize::from(self.byte()?)).copied().ok_or(Trouble::Broken)
    }

    pub fn color(&mut self) -> Result<u8, Trouble> {
        self.byte().and_then(|color| if color < COLORS { Ok(color) } else { Err(Trouble::Broken) })
    }

    pub fn text(&mut self) -> Result<&'a str, Trouble> {
        let count = self.count()?;
        str::from_utf8(self.bytes(count)?).map_err(|_| Trouble::Broken)
    }

    pub fn person(&mut self) -> Result<u64, Trouble> {
        let bytes = self.bytes(8)?;
        Ok(u64::from_le_bytes(bytes.try_into().expect("eight bytes")))
    }

    pub fn time(&mut self) -> Result<u64, Trouble> {
        self.num().and_then(|time| if time < END_OF_TIME { Ok(time) } else { Err(Trouble::Broken) })
    }

    pub fn seen(&mut self) -> Result<Seen, Trouble> {
        let count = self.count()?;
        (0..count).map(|_| Ok(Stamp { by: self.person()?, time: self.time()? })).collect()
    }

    pub fn end(self) -> Result<(), Trouble> {
        if self.0.is_empty() { Ok(()) } else { Err(Trouble::Broken) }
    }
}
