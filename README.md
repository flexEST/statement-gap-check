# Statement Gap Check

An offline Perl CLI for checking that an archive of monthly statements or periodic reports covers the months you expect. It reads only a TSV manifest of opaque source IDs, export IDs, and inclusive month ranges. It never opens the archived statements or their transactions.

## Quick start

Requires Perl 5.14 or newer with the standard core modules. No installation or internet access is needed.

```sh
perl statement-gap-check.pl --from 2025-01 --to 2025-06 examples/manifest.tsv
```

The included synthetic manifest exits 1 and reports four findings for `team-a`: a late-arriving export, a repeated export ID, a February–March gap, and two exports covering May. `team-b` is clean. Omit the window to check only between each source's first and last covered months.

## Make a manifest

Use these four tab-separated columns in this order:

```tsv
source	start_month	end_month	export_id
store-001	2025-01	2025-01	R001
store-001	2025-02	2025-04	R002
store-002	2025-01	2025-04	R001
```

- Supply rows in observed arrival order, not sorted by start month. For each source, a new export is out of order if its start is earlier than the highest start already seen. Equal starts do not solely imply late arrival.
- Months are inclusive `YYYY-MM` with years `0001`–`9999`. With `--from` and `--to`, coverage intervals are clipped to that inclusive window. Arrival and duplicate findings still describe the full manifest. Only sources present in the manifest can be audited.
- Use opaque IDs (letters, digits, dots, dashes, and underscores; 1–80 characters starting with a letter or digit). IDs are case-sensitive. Output echoes IDs; avoid account numbers or other identifying values. An exact repeat of the same ID within a source is reported once per repeated row, but does not count toward coverage. Reusing the ID for a different range is invalid.
- Bursts of overlapping exports are reported as contiguous periods with the same coverage count. Two exports touching the same calendar month overlap; exports ending January and starting February do not.

Pass `-` instead of a path to read stdin. Findings are ordered by source, then arrival findings in manifest order and coverage findings in calendar order. Output is JSON on stdout. Exit codes: **0** no findings, **1** relevant findings, **2** invalid input or invocation (diagnostic on stderr).

## Tests

```sh
prove -v t/check.t
```

Tests run the real CLI against synthetic inputs, including cross-year coverage, nested overlaps, windows that fall outside exported months, duplicate and reused IDs, and invalid input.

[MIT license](LICENSE)
