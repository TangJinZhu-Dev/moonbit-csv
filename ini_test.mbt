///|
test "ini: empty and whitespace-only input" {
  let doc1 = @moonbit-csv.parse_ini("")
  @test.assert_eq(doc1.sections(), [])
  @test.assert_eq(doc1.to_ini(), "")

  let doc2 = @moonbit-csv.parse_ini("   \n\t\r\n   ")
  @test.assert_eq(doc2.sections(), [])
}

///|
test "ini: basic sections and key-value lookup" {
  let input =
    #|[server]
    #|host = 127.0.0.1
    #|port = 8080
    #|
    #|[database]
    #|name = app_db
    #|pool_size = 16
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.get("server", "host"), Some("127.0.0.1"))
  @test.assert_eq(doc.get("server", "port"), Some("8080"))
  @test.assert_eq(doc.get("database", "name"), Some("app_db"))
  @test.assert_eq(doc.get("database", "pool_size"), Some("16"))
  @test.assert_eq(doc.get("database", "missing"), None)
  @test.assert_eq(doc.get("unknown", "host"), None)
}

///|
test "ini: global keys before any section" {
  let input =
    #|app = moonbit-csv
    #|version = 0.1.0
    #|
    #|[author]
    #|name = Tang Jinzhu
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.get("", "app"), Some("moonbit-csv"))
  @test.assert_eq(doc.get("", "version"), Some("0.1.0"))
  @test.assert_eq(doc.get("author", "name"), Some("Tang Jinzhu"))
  @test.assert_eq(doc.sections(), ["", "author"])
}

///|
test "ini: semicolon and hash comments ignored" {
  let input =
    #|; Top-level semicolon comment
    #|# Top-level hash comment
    #|   ; Indented semicolon comment
    #|   # Indented hash comment
    #|[app] ; trailing semicolon comment
    #|mode = production
    #|[ui] # trailing hash comment
    #|theme = dark
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.sections(), ["app", "ui"])
  @test.assert_eq(doc.get("app", "mode"), Some("production"))
  @test.assert_eq(doc.get("ui", "theme"), Some("dark"))
}

///|
test "ini: whitespace trimming around section key and value" {
  let input = "  [  my section  ]  \n  \t key_one \t = \t  value one  \t \nkey_two=compact"
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.get("my section", "key_one"), Some("value one"))
  @test.assert_eq(doc.get("my section", "key_two"), Some("compact"))
}

///|
test "ini: values containing equals hash and semicolon stay intact" {
  let input =
    #|[web]
    #|callback = https://example.com/auth?a=1&b=2
    #|token = abc==
    #|accent = #3b82f6
    #|path = /usr/bin;/usr/local/bin
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(
    doc.get("web", "callback"),
    Some("https://example.com/auth?a=1&b=2"),
  )
  @test.assert_eq(doc.get("web", "token"), Some("abc=="))
  @test.assert_eq(doc.get("web", "accent"), Some("#3b82f6"))
  @test.assert_eq(doc.get("web", "path"), Some("/usr/bin;/usr/local/bin"))
}

///|
test "ini: empty value is allowed" {
  let input = "[env]\nEMPTY=\nSPACES =   "
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.get("env", "EMPTY"), Some(""))
  @test.assert_eq(doc.get("env", "SPACES"), Some(""))
}

///|
test "ini: duplicate keys last wins" {
  let input =
    #|[cache]
    #|ttl = 60
    #|backend = memory
    #|ttl = 300
    #|ttl = 600
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.get("cache", "ttl"), Some("600"))
  @test.assert_eq(doc.get("cache", "backend"), Some("memory"))
}

///|
test "ini: reopened section merges keys with last wins" {
  let input =
    #|[db]
    #|host = localhost
    #|port = 5432
    #|
    #|[other]
    #|flag = true
    #|
    #|[db]
    #|port = 6432
    #|ssl = require
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.sections(), ["db", "other"])
  @test.assert_eq(doc.get("db", "host"), Some("localhost"))
  @test.assert_eq(doc.get("db", "port"), Some("6432"))
  @test.assert_eq(doc.get("db", "ssl"), Some("require"))
}

///|
test "ini: CRLF line endings" {
  let input = "[a]\r\nx = 1\r\n; comment\r\n[b]\r\ny = 2\r\n"
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.get("a", "x"), Some("1"))
  @test.assert_eq(doc.get("b", "y"), Some("2"))
}

///|
test "ini: empty section preserved across roundtrip" {
  let input = "[empty]\n\n[filled]\nk = v\n"
  let doc = @moonbit-csv.parse_ini(input)
  assert_true(doc.has_section("empty"))
  @test.assert_eq(doc.keys("empty"), Some([]))
  @test.assert_eq(@moonbit-csv.parse_ini(@moonbit-csv.stringify_ini(doc)), doc)
}

///|
test "ini: helper methods get_or has_section keys and section copy" {
  let doc = @moonbit-csv.parse_ini("[net]\nhost = 0.0.0.0\nport = 9000\n")
  @test.assert_eq(doc.get_or("net", "port", "80"), "9000")
  @test.assert_eq(doc.get_or("net", "timeout", "30"), "30")
  assert_true(doc.has_section("net"))
  assert_true(!doc.has_section("missing"))
  @test.assert_eq(doc.keys("net"), Some(["host", "port"]))
  @test.assert_eq(doc.keys("missing"), None)
  let copy = doc.section("net").unwrap()
  copy["host"] = "mutated"
  // Mutating the returned copy must not affect the document
  @test.assert_eq(doc.get("net", "host"), Some("0.0.0.0"))
}

///|
test "ini: unicode keys and values" {
  let input = "[配置]\n语言 = 月兔 MoonBit\n欢迎 = 你好世界"
  let doc = @moonbit-csv.parse_ini(input)
  @test.assert_eq(doc.get("配置", "语言"), Some("月兔 MoonBit"))
  @test.assert_eq(doc.get("配置", "欢迎"), Some("你好世界"))
}

///|
test "ini: programmatic build and serialize" {
  let doc = @moonbit-csv.IniDoc::new()
  doc.set("", "title", "Demo")
  doc.set("server", "host", "localhost")
  doc.set("server", "port", "8080")
  doc.set("server", "port", "9090")
  let expected = "title = Demo\n\n[server]\nhost = localhost\nport = 9090\n"
  @test.assert_eq(@moonbit-csv.stringify_ini(doc), expected)
  @test.assert_eq(doc.to_ini(), expected)
}

///|
test "ini: roundtrip parse and stringify" {
  let input =
    #|env = dev
    #|
    #|[server]
    #|host = 127.0.0.1
    #|port = 3000
    #|
    #|[logging]
    #|level = debug
    #|format = json
  let doc = @moonbit-csv.parse_ini(input)
  let serialized = @moonbit-csv.stringify_ini(doc)
  let reparsed = @moonbit-csv.parse_ini(serialized)
  @test.assert_eq(reparsed, doc)
}

///|
test "ini: error unclosed section reports line number" {
  let err = @test.expect_error(() => {
    @moonbit-csv.parse_ini("; ok\n[broken\nkey = val")
  })
  match err {
    UnclosedSection(line~) => {
      @test.assert_eq(line, 2)
      assert_true(err.to_string().contains("line 2"))
    }
    _ => fail("expected UnclosedSection error")
  }
}

///|
test "ini: error empty section name reports line number" {
  let err = @test.expect_error(() => @moonbit-csv.parse_ini("[   ]\nk = v"))
  match err {
    EmptySectionName(line~) => {
      @test.assert_eq(line, 1)
      assert_true(err.to_string().contains("empty section"))
    }
    _ => fail("expected EmptySectionName error")
  }
}

///|
test "ini: error unexpected trailing chars after section" {
  let err = @test.expect_error(() => @moonbit-csv.parse_ini("[server] junk"))
  match err {
    UnexpectedTrailingChars(line~, content~) => {
      @test.assert_eq(line, 1)
      @test.assert_eq(content, "junk")
      assert_true(err.to_string().contains("unexpected trailing"))
    }
    _ => fail("expected UnexpectedTrailingChars error")
  }
}

///|
test "ini: error missing equals reports line number" {
  let err = @test.expect_error(() => @moonbit-csv.parse_ini("[app]\nnot_a_pair"))
  match err {
    MissingEquals(line~, content~) => {
      @test.assert_eq(line, 2)
      @test.assert_eq(content, "not_a_pair")
      assert_true(err.to_string().contains("line 2"))
    }
    _ => fail("expected MissingEquals error")
  }
}

///|
test "ini: error empty key reports line number" {
  let err = @test.expect_error(() => {
    @moonbit-csv.parse_ini("[app]\n\n  = orphan_value")
  })
  match err {
    EmptyKey(line~) => {
      @test.assert_eq(line, 3)
      assert_true(err.to_string().contains("empty key"))
    }
    _ => fail("expected EmptyKey error")
  }
}
