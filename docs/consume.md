# Consuming coil-redis

This package is `redis`. `use redis::{Client, Reply, RedisError, encode_command, decode}` resolves from `src/redis.coil`. RESP2 encode/decode and a TCP `Client` ship here. Not hiredis. Connecting needs `--allow-net` (spool: `[permissions] net = true`). Do not add `[ffi] allow`; this package does not `dload`.

This GitHub repo is **private**. Clone with credentials.

## Depend on it

With [spool](https://github.com/ardax-corp/spool) (git needs credentials that can read the repo):

```bash
spool add redis --git https://github.com/ardax-corp/coil-redis.git --rev <commit SHA>
```

This repo has no tags, so pin a commit with `--rev`. spool records the dep in `coil.toml`, writes `coil.lock` (`rev` + `content_hash`), links `.spool/deps/redis`, and passes `--root` for it to `coil`.

Without spool, clone this repo next to your project and pass the root yourself. coil reads no `coil.toml` and no `coil.lock`.

```bash
coil --allow-net --root ../coil-redis/src main.coil
```

`io::net::tcp` / `io::{read, write_from, close}` are compiler virtuals. coil-stdlib is not required to resolve this package. Echo's `io::sync` helpers live in stdlib; this client inlines blocking loops so a standalone `coil test` works.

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

`connect` is language TCP (`io::net::tcp::connect`). Connection errors are `RedisError::Io(IoError)` (the socket error is kept), not panics. Live tests skip when connect fails so CI does not wait on a Redis server.

If a future compiler gates `connect` at typecheck, pass the same CLI grant echo/docs use (`coil test --allow-…`). Do not put grants in `coil.toml`.
