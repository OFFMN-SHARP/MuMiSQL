# MuMi SQL

> Lightweight embedded SQL engine in Pascal.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

An embeddable SQL engine written in Object Pascal: one unit to `uses`, one file
on disk. No server, no daemon, no CLI. Optimized for reach, not speed — if a
feature would not survive a 16-bit DOS machine with half a megabyte of RAM, it
does not go in. **Pre-alpha: no API or file format is stable.**

**Constraints.** Single process, single writer, no threads, no `mmap`, no
assumed `fsync` (durability comes from a checksummed append-only log), fixed
page cache, exact integers and decimals, three-valued NULL everywhere.

**Not a goal.** Query optimizer, multi-user, permissions, replication, CLI/REPL,
bare metal, benchmarks.

**Targets.** `dos16` (real mode, experimental), `dos32` (go32v2 + DPMI),
`linux`, `nt`, `darwin`, `bsd` — x86_64 / i386 / aarch64 as applicable.

## Build

Free Pascal 3.2.0+, nothing else.

```sh
./build.sh dos32
./build.sh linux -64 -dbg
```

Units land in `build/<target>-<arch>-<profile>-<features>/units`. One config per
target lives in `fpc/`, merged with `fpc/common.cfg` by the script.

## Embedding

```pascal
uses mumi;

var Db: TMumiDatabase; Cur: TMumiCursor;
begin
  Db := TMumiOpen('demo.db');
  try
    Cur := Db.Query('select id, name from users where age > ?', [18]);
    try
      while Cur.Next do
        WriteLn(Cur.AsInt(0), ' ', Cur.AsText(1));
    finally Cur.Free; end;
  finally Db.Free; end;
end.
```

Prefer a single file? `uses mumi_amalgam;` brings in the whole engine.

## SQL

`SELECT / INSERT / UPDATE / DELETE`, `CREATE / DROP TABLE`, aggregates,
`GROUP BY`, `HAVING`, `ORDER BY`, `LIMIT`, primary key and `UNIQUE`.
No joins, subqueries, views, triggers, or secondary indexes yet.

Behaviour is specified by [`docs/compat.md`](docs/compat.md) (which dialect each
detail follows); deviations are recorded in [`docs/quirks.md`](docs/quirks.md),
never fixed silently. Also see `docs/grammar.ebnf` and `docs/storage.md`.

## License

MIT. See `LICENSE`.