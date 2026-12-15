# Tables in a narrow terminal

I read Claude Code on a vertical screen, about 105 columns wide. Claude Code wraps long text
inside a cell, but when any cell would need more than 4 lines it renders the whole table as a
list of "Header: value" blocks. I want tables, so keep every cell within 4 lines.

- Budget per cell, with margin: about 250 characters with 2 columns (one of them short), 110
  with 3 and 70 with 4. These are measured limits minus a safety margin, because the last
  test at 100 characters with 4 columns already wrapped to 5 lines. Paths do not matter, only
  the lines a cell needs. Aim for 3 lines and keep the 4th as margin
- When a cell would run longer, split it into more rows: one row per point, with the first
  cell left empty on the continuation rows. Do not cut the content to make it fit
- `<br>` does not work in a cell, it prints literally
- Use a code block instead of a table only when the content is code. For "current versus
  proposed" on lines of a file, a `diff` block is still the right tool
