// Package root. RESP2 codec plus a TCP Client over compiler virtual IO.
// Nested replies use an arena (named-module recursive Vec<Reply> does not unify).
use io::{
    Stream,
    IoError,
    close as close_stream,
    read,
    write_from,
    wait_readable,
    wait_writable,
};
use io::net::tcp::{connect as tcp_connect};
use string::{from_bytes, to_bytes, format};

/// RESP2 value. Arrays are ordered children (`first` / `next` indices).
class Reply {
    tags: Vec<int>,
    ints: Vec<int>,
    strs: Vec<string>,
    first: Vec<int>,
    next: Vec<int>,
    idx: int,
    tag: int,
    pub i: int,
    pub s: string,
}

/// Decode, IO, or Redis `-` error. Never panics on protocol or server errors.
enum RedisError {
    Incomplete,
    Protocol { message: string },
    Server { message: string },
    Io { message: string },
    Utf8,
}

class Decoder {
    bytes: Vec<byte>,
    i: int,
    tags: Vec<int>,
    ints: Vec<int>,
    strs: Vec<string>,
    first: Vec<int>,
    last: Vec<int>,
    next: Vec<int>,
}

class Client {
    stream: Stream,
}

impl Reply {
    pub static fn scratch() -> Reply {
        let tags: Vec<int> = Vec::new();
        let ints: Vec<int> = Vec::new();
        let strs: Vec<string> = Vec::new();
        let first: Vec<int> = Vec::new();
        let next: Vec<int> = Vec::new();
        tags.push(4);
        ints.push(0);
        strs.push("");
        first.push(-1);
        next.push(-1);
        return new Reply(tags, ints, strs, first, next, 0, 4, 0, "");
    }

    fn at_idx(int n) -> Reply {
        return new Reply(
            self.tags,
            self.ints,
            self.strs,
            self.first,
            self.next,
            n,
            self.tags[n],
            self.ints[n],
            self.strs[n],
        );
    }

    pub fn is_simple() -> bool {
        return self.tag == 0;
    }

    pub fn is_error() -> bool {
        return self.tag == 1;
    }

    pub fn is_int() -> bool {
        return self.tag == 2;
    }

    pub fn is_bulk() -> bool {
        return self.tag == 3;
    }

    pub fn is_nil() -> bool {
        return self.tag == 4;
    }

    pub fn is_array() -> bool {
        return self.tag == 5;
    }

    pub fn array_len() -> int {
        let n = 0;
        let c = self.first[self.idx];
        while c >= 0 {
            n = n + 1;
            c = self.next[c];
        }
        return n;
    }

    pub fn at(int n) -> Reply {
        let c = self.first[self.idx];
        let k = 0;
        while c >= 0 {
            if k == n {
                return self.at_idx(c);
            }
            k = k + 1;
            c = self.next[c];
        }
        return self.at_idx(self.idx);
    }
}

fn map_io(IoError e) -> RedisError {
    return match e {
        IoError::WouldBlock => RedisError::Io { message: "wouldblock" },
        IoError::NotFound => RedisError::Io { message: "notfound" },
        IoError::PermissionDenied => RedisError::Io { message: "denied" },
        IoError::AlreadyClosed => RedisError::Io { message: "closed" },
        IoError::InvalidInput => RedisError::Io { message: "invalid" },
        IoError::TimedOut => RedisError::Io { message: "timeout" },
        default => RedisError::Io { message: "io" },
    };
}

fn append_str(Vec<byte> out, string s) {
    let b = to_bytes(s);
    let i = 0;
    while i < b.len() {
        out.push(b[i]);
        i = i + 1;
    }
}

fn append_crlf(Vec<byte> out) {
    out.push("\r" as byte);
    out.push("\n" as byte);
}

fn append_bulk(Vec<byte> out, string s) {
    let b = to_bytes(s);
    out.push("$" as byte);
    append_str(out, format("%i", b.len()));
    append_crlf(out);
    let i = 0;
    while i < b.len() {
        out.push(b[i]);
        i = i + 1;
    }
    append_crlf(out);
}

/// Encode a Redis command as a RESP2 array of bulk strings.
fn encode_command(Vec<string> args) -> Vec<byte> {
    let out: Vec<byte> = Vec::new();
    out.push("*" as byte);
    append_str(out, format("%i", args.len()));
    append_crlf(out);
    let i = 0;
    while i < args.len() {
        append_bulk(out, args[i]);
        i = i + 1;
    }
    return out;
}

fn int_from_bytes(Vec<byte> b) -> Result<int, RedisError> {
    if b.len() == 0 {
        raise RedisError::Protocol { message: "int" };
    }
    let i = 0;
    let neg = false;
    if b[0] == "-" as byte {
        neg = true;
        i = 1;
        if b.len() == 1 {
            raise RedisError::Protocol { message: "int" };
        }
    }
    let n = 0;
    let saw = false;
    while i < b.len() {
        let d = (b[i] as int) - ("0" as byte as int);
        if d < 0 {
            raise RedisError::Protocol { message: "int" };
        }
        if d > 9 {
            raise RedisError::Protocol { message: "int" };
        }
        n = n * 10 + d;
        saw = true;
        i = i + 1;
    }
    if !saw {
        raise RedisError::Protocol { message: "int" };
    }
    if neg {
        return 0 - n;
    }
    return n;
}

fn utf8_string(Vec<byte> b) -> Result<string, RedisError> {
    return match from_bytes(b) {
        Result::Ok(s) => s,
        Result::Err(_) => raise RedisError::Utf8,
    };
}

impl Decoder {
    pub static fn open(Vec<byte> bytes) -> Decoder {
        let tags: Vec<int> = Vec::new();
        let ints: Vec<int> = Vec::new();
        let strs: Vec<string> = Vec::new();
        let first: Vec<int> = Vec::new();
        let last: Vec<int> = Vec::new();
        let next: Vec<int> = Vec::new();
        return new Decoder(bytes, 0, tags, ints, strs, first, last, next);
    }

    fn add(int tag, int n, string s) -> int {
        let idx = self.tags.len();
        self.tags.push(tag);
        self.ints.push(n);
        self.strs.push(s);
        self.first.push(-1);
        self.last.push(-1);
        self.next.push(-1);
        return idx;
    }

    fn attach(int parent, int child) {
        if self.first[parent] < 0 {
            self.first[parent] = child;
            self.last[parent] = child;
        } else {
            self.next[self.last[parent]] = child;
            self.last[parent] = child;
        }
    }

    pub fn finish(int idx) -> Reply {
        return new Reply(
            self.tags,
            self.ints,
            self.strs,
            self.first,
            self.next,
            idx,
            self.tags[idx],
            self.ints[idx],
            self.strs[idx],
        );
    }

    fn at_end() -> bool {
        return self.i >= self.bytes.len();
    }

    fn need() -> Result<(), RedisError> {
        if self.at_end() {
            raise RedisError::Incomplete;
        }
        return ();
    }

    fn bump() -> Result<byte, RedisError> {
        self.need()?;
        let c = self.bytes[self.i];
        self.i = self.i + 1;
        return c;
    }

    fn expect_crlf() -> Result<(), RedisError> {
        let a = self.bump()?;
        let b = self.bump()?;
        if a != "\r" as byte {
            raise RedisError::Protocol { message: "crlf" };
        }
        if b != "\n" as byte {
            raise RedisError::Protocol { message: "crlf" };
        }
        return ();
    }

    fn read_line_bytes() -> Result<Vec<byte>, RedisError> {
        let out: Vec<byte> = Vec::new();
        let done = false;
        while !done {
            let c = self.bump()?;
            if c == "\r" as byte {
                let d = self.bump()?;
                if d != "\n" as byte {
                    raise RedisError::Protocol { message: "crlf" };
                }
                done = true;
            }
            if !done {
                out.push(c);
            }
        }
        return out;
    }

    fn read_int_line() -> Result<int, RedisError> {
        let b = self.read_line_bytes()?;
        return int_from_bytes(b)?;
    }

    #[max_depth(64)]
    pub fn parse_value() -> Result<int, RedisError> {
        let prefix = self.bump()?;
        if prefix == "+" as byte {
            let raw = self.read_line_bytes()?;
            let s = utf8_string(raw)?;
            return self.add(0, 0, s);
        }
        if prefix == "-" as byte {
            let raw = self.read_line_bytes()?;
            let s = utf8_string(raw)?;
            return self.add(1, 0, s);
        }
        if prefix == ":" as byte {
            let n = self.read_int_line()?;
            return self.add(2, n, "");
        }
        if prefix == "$" as byte {
            let n = self.read_int_line()?;
            if n < 0 {
                if n != (0 - 1) {
                    raise RedisError::Protocol { message: "bulk" };
                }
                return self.add(4, 0, "");
            }
            let raw: Vec<byte> = Vec::new();
            let k = 0;
            while k < n {
                let c = self.bump()?;
                raw.push(c);
                k = k + 1;
            }
            self.expect_crlf()?;
            let s = utf8_string(raw)?;
            return self.add(3, 0, s);
        }
        if prefix == "*" as byte {
            let n = self.read_int_line()?;
            if n < 0 {
                if n != (0 - 1) {
                    raise RedisError::Protocol { message: "array" };
                }
                return self.add(4, 0, "");
            }
            let idx = self.add(5, 0, "");
            let k = 0;
            while k < n {
                let child = self.parse_value()?;
                self.attach(idx, child);
                k = k + 1;
            }
            return idx;
        }
        raise RedisError::Protocol { message: "type" };
    }
}

fn decode_maybe(Vec<byte> buf) -> Result<Reply, RedisError> {
    let d = Decoder::open(buf);
    let idx = d.parse_value()?;
    return d.finish(idx);
}

/// Decode one RESP2 value from `buf`. Truncated input is `Protocol`, not a panic.
fn decode(Vec<byte> buf) -> Result<Reply, RedisError> {
    return match decode_maybe(buf) {
        Result::Ok(r) => r,
        Result::Err(e) => match e {
            RedisError::Incomplete => raise RedisError::Protocol { message: "truncated" },
            default => raise e,
        },
    };
}

impl Client {
    /// Connect to a RESP2 server. Uses language TCP (`io::net::tcp::connect`).
    pub static fn connect(string host, int port) -> Result<Client, RedisError> {
        let s = match tcp_connect(host, port) {
            Result::Ok(sock) => sock,
            Result::Err(e) => raise map_io(e),
        };
        return new Client(s);
    }

    fn write_all(Vec<byte> buf) -> Result<(), RedisError> {
        let offset = 0;
        let total = buf.len();
        while offset < total {
            match write_from(self.stream, buf, offset) {
                Result::Ok(n) => {
                    if n == 0 {
                        match wait_writable(self.stream) {
                            Result::Ok(_) => 0,
                            Result::Err(e) => raise map_io(e),
                        };
                    }
                    if n != 0 {
                        offset = offset + n;
                    }
                },
                Result::Err(IoError::WouldBlock) => {
                    match wait_writable(self.stream) {
                        Result::Ok(_) => 0,
                        Result::Err(e) => raise map_io(e),
                    };
                },
                Result::Err(e) => raise map_io(e),
            };
        }
        return ();
    }

    fn read_one() -> Result<byte, RedisError> {
        let z: byte = 0;
        let buf = Vec::from([z]);
        let filled = false;
        while !filled {
            match read(self.stream, buf) {
                Result::Ok(opt) => match opt {
                    Option::None => raise RedisError::Io { message: "eof" },
                    Option::Some(n) => {
                        if n == 0 {
                            match wait_readable(self.stream) {
                                Result::Ok(_) => 0,
                                Result::Err(e) => raise map_io(e),
                            };
                        }
                        if n != 0 {
                            filled = true;
                        }
                    },
                },
                Result::Err(IoError::WouldBlock) => {
                    match wait_readable(self.stream) {
                        Result::Ok(_) => 0,
                        Result::Err(e) => raise map_io(e),
                    };
                },
                Result::Err(e) => raise map_io(e),
            };
        }
        return buf[0];
    }

    fn read_reply() -> Result<Reply, RedisError> {
        let acc: Vec<byte> = Vec::new();
        let n = 0;
        let cap = 1048576;
        let done = false;
        let out = Reply::scratch();
        while n < cap && !done {
            let b = self.read_one()?;
            acc.push(b);
            n = n + 1;
            match decode_maybe(acc) {
                Result::Ok(r) => {
                    out = r;
                    done = true;
                    0
                },
                Result::Err(e) => match e {
                    RedisError::Incomplete => 0,
                    default => raise e,
                },
            };
        }
        if !done {
            raise RedisError::Protocol { message: "too large" };
        }
        return out;
    }

    /// Send `args` as one RESP2 command and decode the reply.
    pub fn command(Vec<string> args) -> Result<Reply, RedisError> {
        if args.len() == 0 {
            raise RedisError::Protocol { message: "empty command" };
        }
        let payload = encode_command(args);
        self.write_all(payload)?;
        let r = self.read_reply()?;
        if r.is_error() {
            raise RedisError::Server { message: r.s };
        }
        return r;
    }

    pub fn ping() -> Result<string, RedisError> {
        let args: Vec<string> = Vec::new();
        args.push("PING");
        let r = self.command(args)?;
        if r.is_simple() {
            return r.s;
        }
        raise RedisError::Protocol { message: "PING" };
    }

    pub fn get(string key) -> Result<Option<string>, RedisError> {
        let args: Vec<string> = Vec::new();
        args.push("GET");
        args.push(key);
        let r = self.command(args)?;
        if r.is_nil() {
            return Option::None;
        }
        if r.is_bulk() {
            return Option::Some(r.s);
        }
        raise RedisError::Protocol { message: "GET" };
    }

    pub fn set(string key, string value) -> Result<(), RedisError> {
        let args: Vec<string> = Vec::new();
        args.push("SET");
        args.push(key);
        args.push(value);
        let r = self.command(args)?;
        if r.is_simple() {
            if r.s == "OK" {
                return ();
            }
        }
        raise RedisError::Protocol { message: "SET" };
    }

    pub fn del(string key) -> Result<int, RedisError> {
        let args: Vec<string> = Vec::new();
        args.push("DEL");
        args.push(key);
        let r = self.command(args)?;
        if r.is_int() {
            return r.i;
        }
        raise RedisError::Protocol { message: "DEL" };
    }

    pub fn close() -> Result<(), RedisError> {
        match close_stream(self.stream) {
            Result::Ok(_) => 0,
            Result::Err(e) => raise map_io(e),
        };
        return ();
    }
}
