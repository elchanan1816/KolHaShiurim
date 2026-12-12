## Windows and Hebrew text

Use explicit UTF-8 for project source text reads, writes and console output on Windows.
In PowerShell set `[Console]::OutputEncoding=[System.Text.UTF8Encoding]::new()`
and read with `Get-Content -LiteralPath $path -Encoding UTF8`. Use `-Raw` for a
single string. Preserve the file's BOM and line endings when editing. Check edited
Hebrew for encoding corruption before delivery.