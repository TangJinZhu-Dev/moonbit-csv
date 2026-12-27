///|
/// Detected or specified character encoding of raw CSV bytes.
#derive(Eq, Debug)
pub(all) enum Encoding {
  /// Plain UTF-8 without BOM (including pure ASCII).
  Utf8
  /// UTF-8 with a leading BOM (`EF BB BF`).
  Utf8Bom
  /// GBK / GB18030 (decoded via WHATWG `gbk` / `gb18030` decoder from `LL728/moon_encoding`).
  Gbk
  /// UTF-16 Little Endian (typically with leading BOM `FF FE`).
  Utf16Le
  /// UTF-16 Big Endian (typically with leading BOM `FE FF`).
  Utf16Be
}

///|
pub impl Show for Encoding with fn output(self, logger) {
  match self {
    Utf8 => logger.write_string("UTF-8")
    Utf8Bom => logger.write_string("UTF-8-BOM")
    Gbk => logger.write_string("GBK")
    Utf16Le => logger.write_string("UTF-16LE")
    Utf16Be => logger.write_string("UTF-16BE")
  }
}

///|
/// Formats this `Encoding` as a human-readable label.
pub fn Encoding::to_string(self : Encoding) -> String {
  Show::to_string(self)
}

///|
/// Validates whether `bytes` is strictly valid UTF-8 according to RFC 3629
/// (rejecting overlong sequences, UTF-16 surrogate code points U+D800..U+DFFF,
/// code points above U+10FFFF, and truncated multi-byte sequences).
pub fn is_valid_utf8(bytes : Bytes) -> Bool {
  let len = bytes.length()
  let mut i = 0
  while i < len {
    let b0 = bytes[i].to_int()
    if b0 < 0x80 {
      i += 1
    } else if b0 >= 0xC2 && b0 <= 0xDF {
      if i + 1 >= len {
        return false
      }
      let b1 = bytes[i + 1].to_int()
      if b1 < 0x80 || b1 > 0xBF {
        return false
      }
      i += 2
    } else if b0 == 0xE0 {
      if i + 2 >= len {
        return false
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      if b1 < 0xA0 || b1 > 0xBF || b2 < 0x80 || b2 > 0xBF {
        return false
      }
      i += 3
    } else if (b0 >= 0xE1 && b0 <= 0xEC) || (b0 >= 0xEE && b0 <= 0xEF) {
      if i + 2 >= len {
        return false
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      if b1 < 0x80 || b1 > 0xBF || b2 < 0x80 || b2 > 0xBF {
        return false
      }
      i += 3
    } else if b0 == 0xED {
      if i + 2 >= len {
        return false
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      if b1 < 0x80 || b1 > 0x9F || b2 < 0x80 || b2 > 0xBF {
        return false
      }
      i += 3
    } else if b0 == 0xF0 {
      if i + 3 >= len {
        return false
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      let b3 = bytes[i + 3].to_int()
      if b1 < 0x90 ||
        b1 > 0xBF ||
        b2 < 0x80 ||
        b2 > 0xBF ||
        b3 < 0x80 ||
        b3 > 0xBF {
        return false
      }
      i += 4
    } else if b0 >= 0xF1 && b0 <= 0xF3 {
      if i + 3 >= len {
        return false
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      let b3 = bytes[i + 3].to_int()
      if b1 < 0x80 ||
        b1 > 0xBF ||
        b2 < 0x80 ||
        b2 > 0xBF ||
        b3 < 0x80 ||
        b3 > 0xBF {
        return false
      }
      i += 4
    } else if b0 == 0xF4 {
      if i + 3 >= len {
        return false
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      let b3 = bytes[i + 3].to_int()
      if b1 < 0x80 ||
        b1 > 0x8F ||
        b2 < 0x80 ||
        b2 > 0xBF ||
        b3 < 0x80 ||
        b3 > 0xBF {
        return false
      }
      i += 4
    } else {
      return false
    }
  }
  true
}

///|
/// Heuristic for BOM-less UTF-16LE / UTF-16BE containing ASCII/punctuation:
/// checks NUL-byte distribution on even vs odd byte positions across the sample.
/// Supports odd byte lengths (e.g. truncated UTF-16 streams) by inspecting
/// complete 2-byte pairs.
fn sniff_bomless_utf16(bytes : Bytes) -> Encoding? {
  let len = bytes.length()
  if len < 4 {
    return None
  }
  let capped = if len > 512 { 512 } else { len }
  let pairs = capped / 2
  let sample_len = pairs * 2
  let mut even_nul = 0
  let mut odd_nul = 0
  let mut i = 0
  while i < sample_len {
    if bytes[i].to_int() == 0 {
      even_nul += 1
    }
    if bytes[i + 1].to_int() == 0 {
      odd_nul += 1
    }
    i += 2
  }
  // Strong NUL asymmetry indicates UTF-16 encoding of ASCII characters (delimiters,
  // newlines, digits, headers). Normal UTF-8/GBK CSV never contains NUL bytes.
  if odd_nul > 0 && even_nul == 0 && odd_nul * 4 >= pairs {
    Some(Utf16Le)
  } else if even_nul > 0 && odd_nul == 0 && even_nul * 4 >= pairs {
    Some(Utf16Be)
  } else {
    None
  }
}

///|
/// Automatically detects the character encoding of raw `bytes`.
///
/// Detection order:
/// 1. BOM sniff (`EF BB BF` -> `Utf8Bom`, `FF FE` -> `Utf16Le`, `FE FF` -> `Utf16Be`).
/// 2. BOM-less UTF-16 NUL-byte pattern check (for UTF-16 CSV without BOM).
/// 3. Strict RFC 3629 UTF-8 validation (`Utf8` if valid, including pure ASCII).
/// 4. Fallback to `Gbk` (decoded with WHATWG GBK/GB18030).
pub fn detect_encoding(bytes : Bytes) -> Encoding {
  match @moon_encoding.bom_sniff(bytes) {
    Some("UTF-8") => return Utf8Bom
    Some("UTF-16LE") => return Utf16Le
    Some("UTF-16BE") => return Utf16Be
    _ => ()
  }
  match sniff_bomless_utf16(bytes) {
    Some(enc) => return enc
    None => ()
  }
  if is_valid_utf8(bytes) {
    Utf8
  } else {
    Gbk
  }
}

///|
/// Slices `bytes` starting at byte offset `start` to the end.
fn slice_bytes_from(bytes : Bytes, start : Int32) -> Bytes {
  if start <= 0 {
    return bytes
  }
  let len = bytes.length()
  if start >= len {
    return Bytes::make(0, b'\x00')
  }
  Bytes::makei(len - start, fn(i) { bytes[start + i] })
}

///|
/// Returns the byte length of the leading BOM matching `encoding`, if present.
fn bom_byte_len(bytes : Bytes, encoding : Encoding) -> Int32 {
  let n = bytes.length()
  match encoding {
    Utf8Bom =>
      if n >= 3 &&
        bytes[0].to_int() == 0xEF &&
        bytes[1].to_int() == 0xBB &&
        bytes[2].to_int() == 0xBF {
        3
      } else {
        0
      }
    Utf16Le =>
      if n >= 2 && bytes[0].to_int() == 0xFF && bytes[1].to_int() == 0xFE {
        2
      } else {
        0
      }
    Utf16Be =>
      if n >= 2 && bytes[0].to_int() == 0xFE && bytes[1].to_int() == 0xFF {
        2
      } else {
        0
      }
    Utf8 | Gbk => 0
  }
}

///|
/// Decodes `bytes` using an explicitly specified `encoding`, stripping any
/// matching leading BOM bytes.
///
/// Delegates character table decoding to `LL728/moon_encoding` (WHATWG Encoding
/// Standard: UTF-8, GBK/GB18030, UTF-16LE, UTF-16BE with full surrogate-pair
/// handling and U+FFFD replacement on malformed sequences).
pub fn decode_bytes_with(bytes : Bytes, encoding : Encoding) -> String {
  let skip = bom_byte_len(bytes, encoding)
  let payload = slice_bytes_from(bytes, skip)
  let label = match encoding {
    Utf8 | Utf8Bom => "utf-8"
    Gbk => "gbk"
    Utf16Le => "utf-16le"
    Utf16Be => "utf-16be"
  }
  match @moon_encoding.decode(payload, label) {
    Ok(text) => text
    Err(_) => ""
  }
}

///|
/// Automatically detects the encoding of `bytes`, strips any leading BOM, and
/// decodes the bytes into a MoonBit `String`.
///
/// Returns `(decoded_text, detected_encoding)`.
pub fn decode_bytes(bytes : Bytes) -> (String, Encoding) {
  let enc = detect_encoding(bytes)
  let text = decode_bytes_with(bytes, enc)
  (text, enc)
}

///|
/// Encodes `text` into raw bytes using `encoding` (including BOM for `Utf8Bom`,
/// `Utf16Le`, and `Utf16Be`).
///
/// Returns `None` if `encoding` is `Gbk` and `text` contains a character that
/// cannot be represented in GBK.
pub fn encode_bytes(text : String, encoding : Encoding) -> Bytes? {
  match encoding {
    Utf8 =>
      match @moon_encoding.encode(text, "utf-8") {
        Ok(b) => Some(b)
        Err(_) => None
      }
    Utf8Bom =>
      match @moon_encoding.encode(text, "utf-8") {
        Ok(body) => {
          let blen = body.length()
          Some(
            Bytes::makei(blen + 3, fn(i) {
              if i == 0 {
                b'\xEF'
              } else if i == 1 {
                b'\xBB'
              } else if i == 2 {
                b'\xBF'
              } else {
                body[i - 3]
              }
            }),
          )
        }
        Err(_) => None
      }
    Gbk =>
      match @moon_encoding.encode(text, "gbk") {
        Ok(b) => Some(b)
        Err(_) => None
      }
    Utf16Le => {
      let n = text.length()
      Some(
        Bytes::makei(n * 2 + 2, fn(i) {
          if i == 0 {
            b'\xFF'
          } else if i == 1 {
            b'\xFE'
          } else {
            let cu = text.at((i - 2) / 2).to_int()
            if (i - 2) % 2 == 0 {
              (cu & 0xFF).to_byte()
            } else {
              ((cu >> 8) & 0xFF).to_byte()
            }
          }
        }),
      )
    }
    Utf16Be => {
      let n = text.length()
      Some(
        Bytes::makei(n * 2 + 2, fn(i) {
          if i == 0 {
            b'\xFE'
          } else if i == 1 {
            b'\xFF'
          } else {
            let cu = text.at((i - 2) / 2).to_int()
            if (i - 2) % 2 == 0 {
              ((cu >> 8) & 0xFF).to_byte()
            } else {
              (cu & 0xFF).to_byte()
            }
          }
        }),
      )
    }
  }
}
