# Recorded AT-SPI trees

`tree-ja.json` is the **real** accessibility tree of bekoedit, read by
`scripts/a11y-observer.py` on the GitHub runner in the first manual run of
`a11y-tree.yml` (run 43329691852, 2026-11-13, commit `b39bbca`), in Japanese,
with the workspace open and **no document open**. Only the `ref` keys the
observer adds while reading were dropped, and the `pid` was set to a fixed
value. It holds names, roles, states, actions and attributes, no document
text and no local paths.

`SHA256SUMS` pins it; `scripts/test-a11y-observer.py` checks the file against
it, so a fixture is never edited by hand without that being seen.
