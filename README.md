# moonbit-csv

> **中文简介**：`moonbit-csv` 是一个基于 MoonBit 编写、零外部依赖（仅使用 `moonbitlang/core`）的轻量级 CSV 与 INI 解析及序列化库。支持 RFC 4180 引号转义、自定义分隔符、表头列名查询、行号报错定位，以及 INI 分节、注释、空白裁剪、重复键覆盖（后者优先）与双向序列化，并附带可运行的 CLI 示例与完整的单元测试套件。

A lightweight, zero-dependency CSV and INI parser & serializer library written in [MoonBit](https://www.moonbitlang.com/), built exclusively on `moonbitlang/core`.

## Features

### CSV (`csv.mbt`)
- **RFC 4180 parsing**: quoted fields (`"..."`), escaped double quotes (`""`), and quoted fields containing delimiters or embedded newlines (`\n` / `\r\n`).
- **Flexible delimiters & line endings**: custom single-character delimiters (e.g. `,`, `;`, `\t`), both LF and CRLF line endings, trailing newline handling without phantom rows, and empty fields (`a,,c`, `,`).
- **Header-aware table (`CsvTable`)**: parse with a header row and look up cells by column name (`get`), extract entire columns (`column`), or convert rows to `Map[String, String]` (`row_as_map`).
- **Round-trip serialization**: `stringify_csv` and `CsvTable::to_csv` automatically quote and escape fields when needed.
- **Structured errors with line & column info**: checked `CsvError` (`raise CsvError`) reporting 1-based line and column positions for unterminated quotes, unexpected trailing characters after a closing quote, bare quotes in unquoted fields, and invalid delimiters.

### INI (`ini.mbt`)
- **Sections & global keys**: `[section]` headers (with whitespace trimming and section merging if re-opened) plus global keys before any section under `""`.
- **Comments & values**: ignores full-line `;` and `#` comments and trailing `;`/`#` comments after `[section]`; splits on the first `=` so values containing `=`, `#` (e.g. hex colors), or `;` stay intact.
- **Whitespace trimming**: trims leading/trailing spaces and tabs around section names, keys, and values.
- **Duplicate keys**: **last wins** — re-defining a key in the same section overwrites the previous value.
- **Lookup & serialization**: `get(section, key)`, `get_or(section, key, default)`, `set`, `sections`, `keys`, `has_section`, `section`, and deterministic order-preserving serialization (`stringify_ini` / `IniDoc::to_ini`).
- **Structured errors with line info**: checked `IniError` (`raise IniError`) with 1-based line numbers.

## Installation & Usage

Add `TangJinZhu-Dev/moonbit-csv` to your MoonBit module (`moon.mod` / `moon.pkg`):

```text
// moon.pkg
import {
  "TangJinZhu-Dev/moonbit-csv",
}
```

### Error Handling Convention

Both parsers use idiomatic MoonBit checked errors (`raise CsvError` / `raise IniError`). Handle them with `try ... catch`:

```moonbit
try {
  let rows = @moonbit-csv.parse_csv(input)
  // use rows...
} catch {
  err => println("Failed to parse CSV: \{err}")
}
```

## API Examples

### Parsing and Querying CSV

```moonbit
let csv_text =
  #|id,project,language,stars,notes
  #|1,moonbit-csv,MoonBit,128,"Fast, zero-dep CSV & INI parser"
  #|2,tiny-http,MoonBit,256,"Handles ""quoted"" headers cleanly"

// 1. Parse raw rows: Array[Array[String]]
let rows = @moonbit-csv.parse_csv(csv_text)

// 2. Parse with custom delimiter (e.g. semicolon or tab)
let tsv_rows = @moonbit-csv.parse_csv("a\tb\n1\t2", delimiter='\t')

// 3. Parse with header row and look up by column name
let table = @moonbit-csv.parse_csv_with_header(csv_text)
let proj = table.get(0, "project")     // Some("moonbit-csv")
let langs = table.column("language")   // Some(["MoonBit", "MoonBit"])
let row0 = table.row_as_map(0)         // Some({"id": "1", ...})

// 4. Serialize back to CSV (with automatic quoting)
let out = @moonbit-csv.stringify_csv(rows, delimiter=';')
```

### Parsing and Serializing INI

```moonbit
let ini_text =
  #|; Global settings
  #|app = moonbit-csv-demo
  #|
  #|[server]
  #|host = 127.0.0.1
  #|port = 8080
  #|
  #|[logging]
  #|level = info
  #|level = debug

let doc = @moonbit-csv.parse_ini(ini_text)
let app = doc.get("", "app")                   // Some("moonbit-csv-demo")
let port = doc.get_or("server", "port", "80")  // "8080"
let level = doc.get("logging", "level")        // Some("debug") (last wins)

// Mutate and serialize back
doc.set("server", "port", "9090")
let serialized = @moonbit-csv.stringify_ini(doc)
```

## Examples

Sample data files matching the CLI demo are provided in the [`examples/`](examples/) directory:
- [`examples/sample.csv`](examples/sample.csv)
- [`examples/sample.ini`](examples/sample.ini)

## Running Tests & Demo

Make sure the MoonBit toolchain (`moon`) is on your `PATH`:

```bash
# Type-check the library and CLI
moon check

# Run the full test suite (44 tests covering CSV & INI edge cases)
moon test

# Run the built-in CLI demo (uses embedded deterministic samples)
moon run cmd/main

# Format source files
moon fmt
```

## License

Licensed under the [MIT License](LICENSE). Copyright (c) 2026 Tang Jinzhu.

## How this differs from existing MoonBit packages

Mooncakes already has mature single-format packages such as
`moonbit-community/NyaCSV` (CSV) and `moonbit-community/ini` (INI).
`moonbit-csv` is an independent implementation aimed at a different
niche: one zero-dependency package that reads both tabular data (CSV)
and settings (INI) for small games and CLI tools, with header-name
record access, line-numbered structured errors, round-trip
serialization for both formats, a runnable demo, and bilingual
(Chinese/English) documentation. It does not copy code from those
projects; behavior follows RFC 4180 for CSV and common INI conventions.
