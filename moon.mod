name = "TangJinZhu-Dev/moonbit-csv"

version = "0.1.0"

readme = "README.md"

repository = "https://github.com/TangJinZhu-Dev/moonbit-csv"

license = "MIT"

keywords = [ "csv", "gbk", "encoding", "dialect", "schema-inference", "diff" ]

preferred_target = "wasm"

description = "Zero-config MoonBit CSV toolkit: auto encoding (UTF-8/BOM/GBK/UTF-16) & dialect sniffing, schema-free type inference, streaming line/col/field diagnostics, primary-key diff, and typed filter/select."

import {
  "LL728/moon_encoding@0.3.0",
}
