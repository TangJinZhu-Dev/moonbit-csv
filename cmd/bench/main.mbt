///|
/// Benchmark: generate a 1,000,000-row log CSV in memory, then stream-parse
/// it row by row with CsvReader (no full table materialization).
/// Run: moon run cmd/bench   (time it externally, e.g. `time moon run cmd/bench`)
fn main {
  let rows = 1000000
  let buf = StringBuilder()
  buf.write_string("ts,level,service,latency_ms,msg\n")
  for i in 0..<rows {
    buf.write_string(
      "2026-12-24T10:00:00,INFO,api,\{i % 900 + 10},request \{i} ok\n",
    )
  }
  let text = buf.to_string()
  println("generated \{rows} rows, \{text.length()} chars")
  let reader = @moonbit-csv.CsvReader::new(text)
  let mut count = 0
  let mut checksum = 0
  while true {
    match reader.next_row() {
      Some(row) => {
        count += 1
        checksum += row[0].length()
      }
      None => break
    }
  }
  println("stream-parsed \{count} rows (incl. header), checksum=\{checksum}")
}
