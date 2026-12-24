///|
test "encoding: detect plain ASCII and UTF-8 bytes" {
  let ascii = @moonbit-csv.encode_bytes("id,name\n1,Alice\n", Utf8).unwrap()
  @test.assert_eq(@moonbit-csv.detect_encoding(ascii), Utf8)
  let (text1, enc1) = @moonbit-csv.decode_bytes(ascii)
  @test.assert_eq(enc1, Utf8)
  @test.assert_eq(text1, "id,name\n1,Alice\n")

  let utf8_zh = @moonbit-csv.encode_bytes(
    "订单号,客户,备注\n1,张三,🚀快速\n",
    Utf8,
  ).unwrap()
  @test.assert_eq(@moonbit-csv.detect_encoding(utf8_zh), Utf8)
  let (text2, enc2) = @moonbit-csv.decode_bytes(utf8_zh)
  @test.assert_eq(enc2, Utf8)
  @test.assert_eq(text2, "订单号,客户,备注\n1,张三,🚀快速\n")
}

///|
test "encoding: detect UTF-8 BOM and strip BOM prefix" {
  let bom_bytes = @moonbit-csv.encode_bytes("id,城市\n1,北京\n", Utf8Bom).unwrap()
  @test.assert_eq(bom_bytes[0].to_int(), 0xEF)
  @test.assert_eq(bom_bytes[1].to_int(), 0xBB)
  @test.assert_eq(bom_bytes[2].to_int(), 0xBF)
  @test.assert_eq(@moonbit-csv.detect_encoding(bom_bytes), Utf8Bom)
  let (decoded, enc) = @moonbit-csv.decode_bytes(bom_bytes)
  @test.assert_eq(enc, Utf8Bom)
  @test.assert_eq(decoded, "id,城市\n1,北京\n")
}

///|
test "encoding: detect and decode hand-crafted raw GBK Chinese bytes" {
  // Hand-verified GBK bytes for "中文,姓名\n张三,北京":
  // 中=D6 D0, 文=CE C4, 姓=D0 D5, 名=C3 FB, 张=D5 C5, 三=C8 FD, 北=B1 B1, 京=BE A9
  let raw_gbk = Bytes::from_array([
    b'\xD6', b'\xD0', b'\xCE', b'\xC4', b',', b'\xD0', b'\xD5', b'\xC3', b'\xFB',
    b'\n', b'\xD5', b'\xC5', b'\xC8', b'\xFD', b',', b'\xB1', b'\xB1', b'\xBE', b'\xA9',
  ])
  @test.assert_eq(@moonbit-csv.is_valid_utf8(raw_gbk), false)
  @test.assert_eq(@moonbit-csv.detect_encoding(raw_gbk), Gbk)
  let (decoded, enc) = @moonbit-csv.decode_bytes(raw_gbk)
  @test.assert_eq(enc, Gbk)
  @test.assert_eq(decoded, "中文,姓名\n张三,北京")
}

///|
test "encoding: GBK full Chinese business vocabulary and punctuation round-trip" {
  let sample = "编号;部门;负责人;金额（元）;说明\r\n101;财务部;欧阳娜娜;1288.50;增值税专用发票——已核销\r\n102;研发中心;诸葛亮;9999.00;季度结算、报销单\r\n"
  let gbk_bytes = @moonbit-csv.encode_bytes(sample, Gbk).unwrap()
  @test.assert_eq(@moonbit-csv.is_valid_utf8(gbk_bytes), false)
  let (decoded, enc) = @moonbit-csv.decode_bytes(gbk_bytes)
  @test.assert_eq(enc, Gbk)
  @test.assert_eq(decoded, sample)
}

///|
test "encoding: UTF-16LE BOM with ASCII, Chinese, and surrogate-pair emoji" {
  let sample = "id,城市,标记\n1,上海,🚀\n2,深圳,测试"
  let bytes = @moonbit-csv.encode_bytes(sample, Utf16Le).unwrap()
  @test.assert_eq(bytes[0].to_int(), 0xFF)
  @test.assert_eq(bytes[1].to_int(), 0xFE)
  @test.assert_eq(@moonbit-csv.detect_encoding(bytes), Utf16Le)
  let (decoded, enc) = @moonbit-csv.decode_bytes(bytes)
  @test.assert_eq(enc, Utf16Le)
  @test.assert_eq(decoded, sample)
}

///|
test "encoding: UTF-16BE BOM with ASCII, Chinese, and surrogate-pair emoji" {
  let sample = "id,城市,标记\n1,广州,🎉\n2,杭州,完成"
  let bytes = @moonbit-csv.encode_bytes(sample, Utf16Be).unwrap()
  @test.assert_eq(bytes[0].to_int(), 0xFE)
  @test.assert_eq(bytes[1].to_int(), 0xFF)
  @test.assert_eq(@moonbit-csv.detect_encoding(bytes), Utf16Be)
  let (decoded, enc) = @moonbit-csv.decode_bytes(bytes)
  @test.assert_eq(enc, Utf16Be)
  @test.assert_eq(decoded, sample)
}

///|
test "encoding: BOM-less UTF-16LE and UTF-16BE detection heuristic" {
  // "id,a\n1,b" in UTF-16LE without BOM
  let le_no_bom = Bytes::from_array([
    b'i', b'\x00', b'd', b'\x00', b',', b'\x00', b'a', b'\x00', b'\n', b'\x00', b'1',
    b'\x00', b',', b'\x00', b'b', b'\x00',
  ])
  let (t1, e1) = @moonbit-csv.decode_bytes(le_no_bom)
  @test.assert_eq(e1, Utf16Le)
  @test.assert_eq(t1, "id,a\n1,b")

  // "id,a\n1,b" in UTF-16BE without BOM
  let be_no_bom = Bytes::from_array([
    b'\x00', b'i', b'\x00', b'd', b'\x00', b',', b'\x00', b'a', b'\x00', b'\n', b'\x00',
    b'1', b'\x00', b',', b'\x00', b'b',
  ])
  let (t2, e2) = @moonbit-csv.decode_bytes(be_no_bom)
  @test.assert_eq(e2, Utf16Be)
  @test.assert_eq(t2, "id,a\n1,b")
}

///|
test "encoding: is_valid_utf8 rejects overlong, surrogates, truncated, >U+10FFFF" {
  // Overlong '/' (C0 AF)
  @test.assert_eq(
    @moonbit-csv.is_valid_utf8(Bytes::from_array([b'\xC0', b'\xAF'])),
    false,
  )
  // UTF-16 surrogate U+D800 (ED A0 80)
  @test.assert_eq(
    @moonbit-csv.is_valid_utf8(Bytes::from_array([b'\xED', b'\xA0', b'\x80'])),
    false,
  )
  // Truncated 3-byte sequence (E4 B8)
  @test.assert_eq(
    @moonbit-csv.is_valid_utf8(Bytes::from_array([b'\xE4', b'\xB8'])),
    false,
  )
  // Above U+10FFFF (F4 90 80 80)
  @test.assert_eq(
    @moonbit-csv.is_valid_utf8(
      Bytes::from_array([b'\xF4', b'\x90', b'\x80', b'\x80']),
    ),
    false,
  )
  // Valid 4-byte emoji 🚀 (F0 9F 9A 80)
  @test.assert_eq(
    @moonbit-csv.is_valid_utf8(
      Bytes::from_array([b'\xF0', b'\x9F', b'\x9A', b'\x80']),
    ),
    true,
  )
}

///|
test "encoding: encode_bytes unmappable GBK returns None and empty bytes edge case" {
  // Emoji cannot be encoded in GBK (fatal mode)
  @test.assert_eq(@moonbit-csv.encode_bytes("hello 🚀", Gbk), None)
  let empty = Bytes::make(0, b'\x00')
  let (t, enc) = @moonbit-csv.decode_bytes(empty)
  @test.assert_eq(enc, Utf8)
  @test.assert_eq(t, "")
  @test.assert_eq(enc.to_string(), "UTF-8")
  @test.assert_eq(@moonbit-csv.Encoding::Gbk.to_string(), "GBK")
  @test.assert_eq(@moonbit-csv.Encoding::Utf8Bom.to_string(), "UTF-8-BOM")
  @test.assert_eq(@moonbit-csv.Encoding::Utf16Le.to_string(), "UTF-16LE")
  @test.assert_eq(@moonbit-csv.Encoding::Utf16Be.to_string(), "UTF-16BE")
}

///|
test "encoding: decode_bytes_with explicit override" {
  // Pure ASCII bytes decoded explicitly as GBK
  let ascii = Bytes::from_array([b'a', b',', b'b'])
  @test.assert_eq(@moonbit-csv.decode_bytes_with(ascii, Gbk), "a,b")
  @test.assert_eq(@moonbit-csv.decode_bytes_with(ascii, Utf8), "a,b")
}
