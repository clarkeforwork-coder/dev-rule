# frozen_string_literal: true

module JavaExampleImports
  IMPORTS = <<~JAVA
    import java.util.*; import java.util.concurrent.*; import java.util.concurrent.atomic.*;
    import java.util.concurrent.locks.*; import java.util.function.*; import java.util.stream.*;
    import java.time.*; import java.time.format.*; import java.math.*; import java.io.*;
    import java.nio.file.*; import java.nio.charset.*; import java.util.regex.*; import java.text.*;
  JAVA
  # 格式範例必須保留作者提供的 import，以便驗證排序、移除與萬用字元。
  def self.for_file(file)
    File.basename(file) == 'formatting.md' ? '' : IMPORTS
  end
end
