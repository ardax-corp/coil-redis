# Consuming coil-redis

This package is `redis`. `use redis::{Client, Reply, RedisError, encode_command, decode}` resolves from `src/redis.hy`. RESP2 encode/decode and a TCP `Client` ship here. Not hiredis. Do not add `[ffi] allow` for connect; host grants are CLI-only if a later compiler requires them.

This GitHub repo is **private**. Clone with credentials. Coil-to-Coil deps will be spool-owned once a public `spool` CLI exists. Until then `{ git }` parses and the pin is `coil.lock` `rev` + `content_hash`.

## Sibling checkout

Clone this repo next to your project (and coil-lang). In the consumer `coil.toml`:

```toml
[module]
roots = ["./src", "../coil-redis/src"]
```

`roots` is what loads `src/redis.hy`. The compiler language path does not follow path deps for discovery; pass `--root ../coil-redis/src` if you are not relying on packaging.

`io::net::tcp` / `io::{read, write_from, close}` are compiler virtuals. coil-stdlib is not required to resolve this package. Echo's `io::sync` helpers live in stdlib; this client inlines blocking loops so a standalone `coil test` works.

## Git dep and coil.lock

`{ git }` is the parseable form. `version` is optional schema, not a tag. `rev` on the dep is stored only. Do not run `spool add`. There is no public spool CLI.

```toml
[dependencies]
redis = { git = "https://github.com/ardax-corp/coil-redis.git" }

[module]
roots = ["./src", "./.spool/deps/redis/src"]
```

This repo has no tags. The pin is `coil.lock` `rev` + `content_hash`. Omit `tag`. Use sibling checkout until spool materializes `.spool/deps`. The compiler does not read `coil.lock` and does not inject roots.

```
# spool lockfile v1
[[package]]
name = 'redis'
git = 'https://github.com/ardax-corp/coil-redis.git'
rev = '<commit SHA>'
content_hash = '<tree SHA>'
```

`rev` is the commit. `content_hash` is that commit's git tree (`git rev-parse 'HEAD^{tree}'`). Replace both when you move the pin.

## Codec

`encode_command(Vec<string>)` writes a RESP2 array of bulk strings (`*`, `$`). `decode(Vec<byte>)` reads one value: `+` simple, `-` error, `:` integer, `$` bulk (including `$-1` nil), `*` arrays (including `*-1` nil). Truncated input is `RedisError::Protocol`, not a hang or panic.

```coil
use redis::{encode_command, decode, Reply, RedisError};

let args: Vec<string> = Vec::new();
args.push("GET");
args.push("k");
let wire = encode_command(args);
let v = decode(wire)?;
```

`Reply` is a class plus arena handle, not an enum. Nested `Vec<Reply>` does not unify (`Reply` vs `redis::Reply`). Predicates: `is_simple`, `is_error`, `is_int`, `is_bulk`, `is_nil`, `is_array`. Payloads: `s`, `i`. Arrays: `array_len`, `at(i)`.

A RESP `-` value decodes as `is_error()`. `Client` maps that to `RedisError::Server`.

## Client

```coil
use redis::{Client, RedisError};

let c = Client::connect("127.0.0.1", 6379)?;
let pong = c.ping()?;
let _ = c.set("k", "v")?;
let got = c.get("k")?;
let n = c.del("k")?;
let r = c.command(args)?;
c.close()?;
```

`connect` is language TCP (`io::net::tcp::connect`). Connection errors are `RedisError::Io`, not panics. Live tests skip when connect fails so CI does not wait on a Redis server.

If a future compiler gates `connect` at typecheck, pass the same CLI grant echo/docs use (`coil test --allow-…`). Do not put grants in `coil.toml`.
