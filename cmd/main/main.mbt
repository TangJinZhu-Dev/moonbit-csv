///|
let sample_csv : String =
  #|id,project,language,stars,notes
  #|1,moonbit-csv,MoonBit,128,"Fast, zero-dep CSV & INI parser"
  #|2,tiny-http,MoonBit,256,"Handles ""quoted"" headers cleanly"
  #|3,wasm-notes,Rust,512,"Supports Unicode: 月兔 & emoji 🚀"
  #|

///|
let sample_ini : String =
  #|; Sample configuration for moonbit-csv demo
  #|# Global metadata (section "")
  #|app = moonbit-csv-demo
  #|version = 0.1.0
  #|
  #|[server] ; HTTP endpoint settings
  #|host = 127.0.0.1
  #|port = 8080
  #|accent = #4f46e5
  #|
  #|[database]
  #|dsn = postgres://localhost:5432/demo?sslmode=disable
  #|pool_size = 8
  #|
  #|[logging]
  #|# Duplicate keys follow last-wins semantics
  #|level = info
  #|level = debug
  #|format = pretty
  #|

///|
fn pad_right(s : String, width : Int32) -> String {
  let len = s.char_length()
  if len >= width {
    s
  } else {
    s + String::make(width - len, ' ')
  }
}

///|
fn print_csv_demo() -> Unit {
  println("=== CSV Parser Demo ===")
  try {
    let table = @moonbit-csv.parse_csv_with_header(sample_csv)
    println(
      "Parsed \{table.row_count()} rows x \{table.column_count()} columns",
    )
    println("")
    // Compute column widths for aligned ASCII output (first 4 columns + notes)
    let headers = table.headers()
    let rows = table.rows()
    let widths : Array[Int32] = []
    for h in headers {
      widths.push(h.char_length())
    }
    for row in rows {
      for i, cell in row {
        if i < widths.length() && cell.char_length() > widths[i] {
          widths[i] = cell.char_length()
        }
      }
    }
    let header_line = StringBuilder()
    let sep_line = StringBuilder()
    for i, h in headers {
      if i > 0 {
        header_line.write_string(" | ")
        sep_line.write_string("-+-")
      }
      header_line.write_string(pad_right(h, widths[i]))
      sep_line.write_string(String::make(widths[i], '-'))
    }
    println(header_line.to_string())
    println(sep_line.to_string())
    for row in rows {
      let line = StringBuilder()
      for i in 0..<headers.length() {
        if i > 0 {
          line.write_string(" | ")
        }
        let cell = row.get(i).unwrap_or("")
        line.write_string(pad_right(cell, widths[i]))
      }
      println(line.to_string())
    }
    println("")
    let second_project = table.get(1, "project").unwrap_or("?")
    let second_notes = table.get(1, "notes").unwrap_or("?")
    println("Lookup row[1][\"project\"]: \{second_project}")
    println("Lookup row[1][\"notes\"]:   \{second_notes}")
    println("")
    println("Serialized as semicolon-delimited CSV (first 2 rows):")
    let subset = [headers, rows[0]]
    println(@moonbit-csv.stringify_csv(subset, delimiter=';'))
  } catch {
    err => println("CSV parse error: \{err}")
  }
}

///|
fn print_ini_demo() -> Unit {
  println("")
  println("=== INI Parser Demo ===")
  try {
    let doc = @moonbit-csv.parse_ini(sample_ini)
    let app = doc.get_or("", "app", "unknown")
    let ver = doc.get_or("", "version", "0.0.0")
    let host = doc.get_or("server", "host", "0.0.0.0")
    let port = doc.get_or("server", "port", "80")
    let accent = doc.get_or("server", "accent", "#000000")
    let dsn = doc.get_or("database", "dsn", "")
    let level = doc.get_or("logging", "level", "warn")
    let section_names : Array[String] = []
    for s in doc.sections() {
      if s.is_empty() {
        section_names.push("(global)")
      } else {
        section_names.push(s)
      }
    }
    let sections_summary = section_names.join(", ")
    println("App:      \{app} v\{ver}")
    println("Endpoint: http://\{host}:\{port} (accent=\{accent})")
    println("Database: \{dsn}")
    println("LogLevel: \{level} (duplicate key resolved: last wins)")
    println("Sections: \{sections_summary}")
    println("")
    println("Serialized back to INI:")
    println(@moonbit-csv.stringify_ini(doc))
  } catch {
    err => println("INI parse error: \{err}")
  }
}

///|
fn main {
  print_csv_demo()
  print_ini_demo()
}
