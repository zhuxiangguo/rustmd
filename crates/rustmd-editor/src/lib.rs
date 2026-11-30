use ropey::Rope;
use std::{
    io::{self, Write},
    ops::Range,
    str::Utf8Error,
};

pub const MAX_BYTES: usize = 50 * 1024 * 1024;
const BOM: &[u8] = b"\xef\xbb\xbf";

#[derive(Debug, PartialEq, Eq)]
pub enum EditError {
    InvalidEncoding(Utf8Error),
    TooLarge,
    StaleRevision,
    InvalidRange,
}

#[derive(Clone)]
pub struct Snapshot {
    text: Rope,
    bom: bool,
    revision: u64,
}

impl Snapshot {
    pub fn text(&self) -> &Rope {
        &self.text
    }

    pub fn byte_len(&self) -> usize {
        self.text.len_bytes() + if self.bom { BOM.len() } else { 0 }
    }

    pub fn revision(&self) -> u64 {
        self.revision
    }

    pub fn write_to(&self, mut out: impl Write) -> io::Result<()> {
        if self.bom {
            out.write_all(BOM)?;
        }
        self.text.write_to(out)
    }

    pub fn utf16_to_byte(&self, offset: usize) -> Option<usize> {
        let character = self.text.try_utf16_cu_to_char(offset).ok()?;
        (self.text.char_to_utf16_cu(character) == offset).then(|| self.text.char_to_byte(character))
    }
}

pub struct Document(Snapshot);

impl Document {
    pub fn from_bytes(mut bytes: &[u8]) -> Result<Self, EditError> {
        if bytes.len() > MAX_BYTES {
            return Err(EditError::TooLarge);
        }
        let bom = bytes.starts_with(BOM);
        if bom {
            bytes = &bytes[BOM.len()..];
        }
        let text = str::from_utf8(bytes).map_err(EditError::InvalidEncoding)?;
        Ok(Self(Snapshot {
            text: Rope::from_str(text),
            bom,
            revision: 0,
        }))
    }

    pub fn snapshot(&self) -> Snapshot {
        self.0.clone()
    }

    pub fn replace(
        &mut self,
        revision: u64,
        range: Range<usize>,
        replacement: &str,
    ) -> Result<u64, EditError> {
        if revision != self.0.revision {
            return Err(EditError::StaleRevision);
        }
        let text = &mut self.0.text;
        let start = edit_boundary(text, range.start).ok_or(EditError::InvalidRange)?;
        let end = edit_boundary(text, range.end).ok_or(EditError::InvalidRange)?;
        if start > end {
            return Err(EditError::InvalidRange);
        }
        let bom_len = if self.0.bom { BOM.len() } else { 0 };
        let remaining = text.len_bytes() - range.len() + bom_len;
        if replacement.len() > MAX_BYTES - remaining {
            return Err(EditError::TooLarge);
        }
        if text.slice(start..end) != replacement {
            text.remove(start..end);
            text.insert(start, replacement);
            self.0.revision += 1;
        }
        Ok(self.0.revision)
    }
}

fn edit_boundary(text: &Rope, byte: usize) -> Option<usize> {
    let character = text.try_byte_to_char(byte).ok()?;
    if text.char_to_byte(character) != byte
        || (byte > 0
            && text.get_byte(byte - 1) == Some(b'\r')
            && text.get_byte(byte) == Some(b'\n'))
    {
        return None;
    }
    Some(character)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_bom_and_mixed_line_endings() {
        let bytes = b"\xef\xbb\xbf# Heading  \r\nold\rnext\n";
        let mut document = Document::from_bytes(bytes).unwrap();
        let original = document.snapshot();
        document.replace(0, 13..16, "new").unwrap();
        let mut saved = Vec::new();
        document.snapshot().write_to(&mut saved).unwrap();
        assert_eq!(saved, b"\xef\xbb\xbf# Heading  \r\nnew\rnext\n");
        saved.clear();
        original.write_to(&mut saved).unwrap();
        assert_eq!(saved, bytes);
    }

    #[test]
    fn rejects_split_characters_crlf_and_stale_edits() {
        let mut document = Document::from_bytes("😀\r\n".as_bytes()).unwrap();
        assert_eq!(document.snapshot().utf16_to_byte(1), None);
        assert_eq!(document.snapshot().utf16_to_byte(2), Some(4));
        assert_eq!(document.replace(0, 1..1, "x"), Err(EditError::InvalidRange));
        assert_eq!(document.replace(0, 5..5, "x"), Err(EditError::InvalidRange));
        assert_eq!(document.replace(0, 0..4, "x"), Ok(1));
        assert_eq!(
            document.replace(0, 0..0, "x"),
            Err(EditError::StaleRevision)
        );
    }
}
