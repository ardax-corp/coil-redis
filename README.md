# coil-redis

Userland RESP2 Redis client for [coil](https://github.com/ardax-corp/coil-lang). Package name is `redis`, so `use redis::{Client, Reply, RedisError, encode_command, decode}` resolves here.

Pure Coil. Not hiredis. TCP is `io::net::tcp::connect` (compiler virtual), plus L0 `read` / `write_from`. No native FFI. This repo is private.

## API

```coil
use redis::{Client, encode_command, decode};

let wire = encode_command(args);
let reply = decode(wire)?;

let c = Client::connect("127.0.0.1", 6379)?;
let _ = c.ping()?;
let _ = c.set("k", "v")?;
let v = c.get("k")?;
let n = c.del("k")?;
c.close()?;
```

Malformed RESP and Redis `-` errors are `RedisError` (`Protocol`, `Server`, `Io`, `Utf8`, `Incomplete`), not panics.

| Method | Role |
|--------|------|
| `encode_command` | RESP2 `*` array of `$` bulk strings |
| `decode` | One RESP2 value from a byte buffer |
| `Client::connect` | Language TCP `connect(host, port)` |
| `command` | Generic `Vec<string>` argv |
| `ping` / `get` / `set` / `del` | Common commands |

Live Redis is optional. Codec tests are byte buffers. `Client::connect` failures skip live ping (CI does not start Redis).

## Layout

| Path | Role |
|------|------|
| `src/redis.coil` | `Reply`, `RedisError`, codec, `Client` |
| `coil.toml` | spool manifest (`[package] name = "redis"`); coil does not read it |

## Consume

```bash
spool add redis --git https://github.com/ardax-corp/coil-redis.git --rev <commit SHA>
```

Private repo, no tags yet, so pin a commit. Without spool, pass `--root ../coil-redis/src` to `coil`. Connecting needs `--allow-net`. `io::net::tcp` is a compiler virtual; this package does not need coil-stdlib on `--root`. See [docs/consume.md](docs/consume.md).

## License

MIT. See [LICENSE](LICENSE).
