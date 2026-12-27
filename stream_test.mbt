///|
test "stream: basic next_row iteration and EOF state" {
  let reader = @moonbit-csv.CsvReader::new("a,b\n1,2\n3,4\n")
  @test.assert_eq(reader.is_eof(), false)
  @test.assert_eq(reader.rows_read(), 0)
  @test.assert_eq(reader.current_line(), 1)
  @test.assert_eq(reader.next_row(), Some(["a", "b"]))
  @test.assert_eq(reader.rows_read(), 1)
  @test.assert_eq(reader.current_line(), 2)
  @test.assert_eq(reader.next_row(), Some(["1", "2"]))
  @test.assert_eq(reader.next_row(), Some(["3", "4"]))
  @test.assert_eq(reader.is_eof(), true)
  @test.assert_eq(reader.next_row(), None)
  @test.assert_eq(reader.rows_read(), 3)
}

///|
test "stream: empty and BOM-only inputs return None immediately" {
  let r1 = @moonbit-csv.CsvReader::new("")
  @test.assert_eq(r1.is_eof(), true)
  @test.assert_eq(r1.next_row(), None)

  let r2 = @moonbit-csv.CsvReader::new("\u{FEFF}")
  @test.assert_eq(r2.is_eof(), true)
  @test.assert_eq(r2.next_row(), None)
}

///|
test "stream: strips leading UTF-8 BOM without affecting first field" {
  let reader = @moonbit-csv.CsvReader::new("\u{FEFF}id,msg\n1,hello")
  @test.assert_eq(reader.next_row(), Some(["id", "msg"]))
  @test.assert_eq(reader.next_row(), Some(["1", "hello"]))
  @test.assert_eq(reader.next_row(), None)
}

///|
test "stream: quoted fields with embedded LF and CRLF stay in one row" {
  let input = "id,body\n1,\"line 1\nline 2\nline 3\"\n2,\"crlf\r\ninside\"\n3,tail"
  let reader = @moonbit-csv.CsvReader::new(input)
  @test.assert_eq(reader.next_row(), Some(["id", "body"]))
  @test.assert_eq(reader.current_line(), 2)
  @test.assert_eq(reader.next_row(), Some(["1", "line 1\nline 2\nline 3"]))
  @test.assert_eq(reader.current_line(), 5)
  @test.assert_eq(reader.next_row(), Some(["2", "crlf\r\ninside"]))
  @test.assert_eq(reader.current_line(), 7)
  @test.assert_eq(reader.next_row(), Some(["3", "tail"]))
  @test.assert_eq(reader.next_row(), None)
}

///|
test "stream: escaped quotes and empty fields" {
  let input = "\"say \"\"hi\"\"\",,\"\"\na,\n"
  let reader = @moonbit-csv.CsvReader::new(input)
  @test.assert_eq(reader.next_row(), Some(["say \"hi\"", "", ""]))
  @test.assert_eq(reader.next_row(), Some(["a", ""]))
  @test.assert_eq(reader.next_row(), None)
}

///|
test "stream: custom delimiter and quote" {
  let input = "k;v\n1;'a;b''c'\n2;'multi\nline'"
  let reader = @moonbit-csv.CsvReader::new(input, delimiter=';', quote='\'')
  @test.assert_eq(reader.next_row(), Some(["k", "v"]))
  @test.assert_eq(reader.next_row(), Some(["1", "a;b'c"]))
  @test.assert_eq(reader.next_row(), Some(["2", "multi\nline"]))
  @test.assert_eq(reader.next_row(), None)
}

///|
test "stream: CsvReader::from_dialect pairs with sniff_dialect" {
  let input = "ts|level|msg\n10:00|INFO|\"ok | ready\"\n10:01|ERR|\"fail\nretry\""
  let dialect = @moonbit-csv.sniff_dialect(input)
  let reader = @moonbit-csv.CsvReader::from_dialect(input, dialect)
  @test.assert_eq(reader.next_row(), Some(["ts", "level", "msg"]))
  @test.assert_eq(reader.next_row(), Some(["10:00", "INFO", "ok | ready"]))
  @test.assert_eq(reader.next_row(), Some(["10:01", "ERR", "fail\nretry"]))
  @test.assert_eq(reader.next_row(), None)
}

///|
test "stream: early stop reads only requested prefix rows" {
  let buf = StringBuilder()
  buf.write_string("n,val\n")
  for i in 1..<=100 {
    buf.write_string("\{i},item_\{i}\n")
  }
  let reader = @moonbit-csv.CsvReader::new(buf.to_string())
  let header = reader.next_row().unwrap()
  let first = reader.next_row().unwrap()
  @test.assert_eq(header, ["n", "val"])
  @test.assert_eq(first, ["1", "item_1"])
  @test.assert_eq(reader.rows_read(), 2)
  @test.assert_eq(reader.is_eof(), false)
}

///|
test "stream: large 2000-row streaming consumption with multiline and unicode" {
  let buf = StringBuilder()
  buf.write_string("id,label,note\n")
  for i in 1..<=2000 {
    if i % 100 == 0 {
      buf.write_string("\{i},月兔\{i},\"lineA\nlineB\"\n")
    } else {
      buf.write_string("\{i},item_\{i},ok\n")
    }
  }
  let reader = @moonbit-csv.CsvReader::new(buf.to_string())
  let mut count = 0
  let mut multiline_count = 0
  let mut last_id = ""
  while true {
    match reader.next_row() {
      Some(row) => {
        count += 1
        if row[2] == "lineA\nlineB" {
          multiline_count += 1
        }
        last_id = row[0]
      }
      None => break
    }
  }
  @test.assert_eq(count, 2001)
  @test.assert_eq(multiline_count, 20)
  @test.assert_eq(last_id, "2000")
}

///|
test "stream: collect drains remaining rows after partial iteration" {
  let reader = @moonbit-csv.CsvReader::new("h1,h2\n1,2\n3,4\n5,6")
  @test.assert_eq(reader.next_row(), Some(["h1", "h2"]))
  let rest = reader.collect()
  @test.assert_eq(rest, [["1", "2"], ["3", "4"], ["5", "6"]])
  @test.assert_eq(reader.is_eof(), true)
}

///|
test "stream: error on malformed row reports exact physical line after multiline row" {
  let input = "id,msg\n1,\"row2\nstill row2\"\n2,bad\"quote"
  let reader = @moonbit-csv.CsvReader::new(input)
  @test.assert_eq(reader.next_row(), Some(["id", "msg"]))
  @test.assert_eq(reader.next_row(), Some(["1", "row2\nstill row2"]))
  let err = @test.expect_error(() => reader.next_row())
  match err {
    BareQuoteInUnquotedField(line~, col~) => {
      @test.assert_eq(line, 4)
      @test.assert_eq(col, 6)
    }
    _ => fail("expected BareQuoteInUnquotedField on line 4")
  }
}

///|
test "recover: clean input returns all rows and zero errors" {
  let input = "a,b\n1,2\n3,4\n"
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [["a", "b"], ["1", "2"], ["3", "4"]])
  @test.assert_eq(errors.length(), 0)
}

///|
test "recover: skips bare quote bad row and continues" {
  let input = "id,name\n1,Alice\n2,Bo\"b\n3,Charlie"
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [["id", "name"], ["1", "Alice"], ["3", "Charlie"]])
  @test.assert_eq(errors.length(), 1)
  @test.assert_eq(errors[0].line, 3)
  @test.assert_eq(errors[0].col, 5)
  @test.assert_eq(errors[0].raw_line, "2,Bo\"b")
  assert_true(errors[0].error is BareQuoteInUnquotedField(line=3, col=5))
  assert_true(errors[0].to_string().contains("line=3"))
}

///|
test "recover: skips unexpected char after closing quote and continues" {
  let input = "id,val\n1,\"ok\"bad\n2,\"good\""
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [["id", "val"], ["2", "good"]])
  @test.assert_eq(errors.length(), 1)
  @test.assert_eq(errors[0].line, 2)
  @test.assert_eq(errors[0].col, 7)
  @test.assert_eq(errors[0].raw_line, "1,\"ok\"bad")
  assert_true(
    errors[0].error is UnexpectedCharAfterQuote(line=2, col=7, found='b'),
  )
}

///|
test "recover: skips unterminated quote and recovers later unquoted and quoted rows" {
  let input = "id,msg\n1,ok\n2,\"unclosed quote\n3,plain\n4,\"properly quoted\"\n5,end"
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [
    ["id", "msg"],
    ["1", "ok"],
    ["3", "plain"],
    ["4", "properly quoted"],
    ["5", "end"],
  ])
  @test.assert_eq(errors.length(), 1)
  @test.assert_eq(errors[0].line, 3)
  @test.assert_eq(errors[0].raw_line, "2,\"unclosed quote")
  assert_true(errors[0].error is UnterminatedQuote(line=3, col=3))
}

///|
test "recover: unterminated quote at end of file without later quotes recovers middle rows" {
  let input = "id,msg\n1,\"unclosed\n2,recovered_a\n3,recovered_b"
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [
    ["id", "msg"],
    ["2", "recovered_a"],
    ["3", "recovered_b"],
  ])
  @test.assert_eq(errors.length(), 1)
  @test.assert_eq(errors[0].line, 2)
  @test.assert_eq(errors[0].col, 3)
}

///|
test "recover: preserves valid multiline quoted rows alongside broken rows" {
  let input = "id,msg\n1,\"line 1\nline 2\"\n2,bad\"row\n3,ok"
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [["id", "msg"], ["1", "line 1\nline 2"], ["3", "ok"]])
  @test.assert_eq(errors.length(), 1)
  @test.assert_eq(errors[0].line, 4)
}

///|
test "recover: strict_columns rejects ragged rows with ColumnCountMismatch" {
  let input = "\u{FEFF}id;name;role\n1;Alice;dev\n2;Bob\n3;Cara;ops;extra\n4;Dan;qa"
  let (rows, errors) = @moonbit-csv.parse_recovering(
    input,
    delimiter=';',
    strict_columns=true,
  )
  @test.assert_eq(rows, [
    ["id", "name", "role"],
    ["1", "Alice", "dev"],
    ["4", "Dan", "qa"],
  ])
  @test.assert_eq(errors.length(), 2)
  @test.assert_eq(errors[0].line, 3)
  assert_true(
    errors[0].error is ColumnCountMismatch(line=3, expected=3, actual=2),
  )
  @test.assert_eq(errors[1].line, 4)
  assert_true(
    errors[1].error is ColumnCountMismatch(line=4, expected=3, actual=4),
  )
}

///|
test "stream: mixed CRLF, CR, and LF between rows and inside quoted fields" {
  let input = "id,body\r\n1,\"a\r\nb\rc\nd\"\r2,plain\n3,\"tail\r\"\r\n"
  let reader = @moonbit-csv.CsvReader::new(input)
  @test.assert_eq(reader.next_row(), Some(["id", "body"]))
  @test.assert_eq(reader.current_line(), 2)
  @test.assert_eq(reader.next_row(), Some(["1", "a\r\nb\rc\nd"]))
  // Row 1 spanned physical lines 2, 3, 4, 5 -> next row starts at line 6
  @test.assert_eq(reader.current_line(), 6)
  @test.assert_eq(reader.next_row(), Some(["2", "plain"]))
  @test.assert_eq(reader.current_line(), 7)
  @test.assert_eq(reader.next_row(), Some(["3", "tail\r"]))
  @test.assert_eq(reader.current_line(), 9)
  @test.assert_eq(reader.next_row(), None)
}

///|
test "stream: very long unquoted and quoted fields (>64KB) roundtrip cleanly" {
  let big_plain = String::make(70000, 'x')
  let big_quoted = String::make(40000, 'y') +
    "\",with\nnewline," +
    String::make(40000, 'z')
  let rows = [["id", "plain", "quoted"], ["1", big_plain, big_quoted]]
  let encoded = @moonbit-csv.stringify_csv(rows)
  let decoded = @moonbit-csv.parse_csv(encoded)
  @test.assert_eq(decoded.length(), 2)
  @test.assert_eq(decoded[1][1].length(), 70000)
  @test.assert_eq(decoded[1][1], big_plain)
  @test.assert_eq(decoded[1][2], big_quoted)
}

///|
test "recover: unterminated quote after multiline quoted field skips cleanly without cascading error" {
  let input = "id,a,b\n1,\"multi\nline\",\"unclosed\n2,ok_a,ok_b\n3,tail_a,tail_b"
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [
    ["id", "a", "b"],
    ["2", "ok_a", "ok_b"],
    ["3", "tail_a", "tail_b"],
  ])
  @test.assert_eq(errors.length(), 1)
  @test.assert_eq(errors[0].line, 3)
  @test.assert_eq(errors[0].col, 7)
  assert_true(errors[0].error is UnterminatedQuote(line=3, col=7))
}

///|
test "recover: unclosed quote after earlier valid quoted field reports exact opening column" {
  let input = "id,a,b\n1,\"good\",\"unclosed\n2,\"next\",\"ok\""
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [["id", "a", "b"], ["2", "next", "ok"]])
  @test.assert_eq(errors.length(), 1)
  @test.assert_eq(errors[0].line, 2)
  // Exact column of opening quote of `"unclosed` (col 10), not `"good"` (col 3)
  @test.assert_eq(errors[0].col, 10)
  assert_true(errors[0].error is UnterminatedQuote(line=2, col=10))
}

///|
test "recover: BOM on line 1 excluded from raw_line and column on syntax error" {
  let input = "\u{FEFF}a,\"unclosed\n1,2"
  let (rows, errors) = @moonbit-csv.parse_recovering(input)
  @test.assert_eq(rows, [["1", "2"]])
  @test.assert_eq(errors.length(), 1)
  @test.assert_eq(errors[0].line, 1)
  @test.assert_eq(errors[0].col, 3)
  @test.assert_eq(errors[0].raw_line, "a,\"unclosed")
}
