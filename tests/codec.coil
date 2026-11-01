// RESP2 codec round-trips on byte buffers (no Redis process).
use tests::assert;
use redis::{encode_command, decode, Reply, RedisError};
use string::{to_bytes, from_bytes};

fn must_decode(string s) -> Reply {
    return match decode(to_bytes(s)) {
        Result::Ok(v) => v,
        Result::Err(_) => panic "decode failed",
    };
}

fn bytes_eq(Vec<byte> a, Vec<byte> b) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let i = 0;
    let ok = true;
    while ok && i < a.len() {
        if a[i] != b[i] {
            ok = false;
        }
        if ok {
            i = i + 1;
        }
    }
    return ok;
}

fn is_protocol(Result<Reply, RedisError> r) -> bool {
    return match r {
        Result::Ok(_) => false,
        Result::Err(e) => match e {
            RedisError::Protocol { message } => to_bytes(message).len() > 0,
            default => false,
        },
    };
}

test("simple string") {
    let v = must_decode("+OK\r\n");
    assert!(v.is_simple() && v.s == "OK", "simple");
}

test("error reply") {
    let v = must_decode("-ERR unknown\r\n");
    assert!(v.is_error() && v.s == "ERR unknown", "error");
}

test("integer") {
    let v = must_decode(":42\r\n");
    assert!(v.is_int() && v.i == 42, "int");
    let n = must_decode(":-3\r\n");
    assert!(n.is_int() && n.i == (0 - 3), "neg");
}

test("bulk and nil") {
    let v = must_decode("$5\r\nhello\r\n");
    assert!(v.is_bulk() && v.s == "hello", "bulk");
    let z = must_decode("$0\r\n\r\n");
    assert!(z.is_bulk() && z.s == "", "empty bulk");
    let n = must_decode("$-1\r\n");
    assert!(n.is_nil(), "nil bulk");
}

test("array of bulks") {
    let v = must_decode("*2\r\n$3\r\nGET\r\n$1\r\nk\r\n");
    assert!(v.is_array() && v.array_len() == 2, "len");
    let a = v.at(0);
    let b = v.at(1);
    assert!(a.is_bulk() && a.s == "GET", "cmd");
    assert!(b.is_bulk() && b.s == "k", "key");
}

test("empty and null array") {
    let e = must_decode("*0\r\n");
    assert!(e.is_array() && e.array_len() == 0, "empty");
    let n = must_decode("*-1\r\n");
    assert!(n.is_nil(), "null array");
}

test("command encode round-trip") {
    let args: Vec<string> = Vec::new();
    args.push("SET");
    args.push("k");
    args.push("v");
    let enc = encode_command(args);
    assert!(bytes_eq(enc, to_bytes("*3\r\n$3\r\nSET\r\n$1\r\nk\r\n$1\r\nv\r\n")), "wire");
    let v = match decode(enc) {
        Result::Ok(r) => r,
        Result::Err(_) => panic "cmd decode",
    };
    assert!(v.is_array() && v.array_len() == 3, "argc");
    assert!(v.at(0).s == "SET" && v.at(1).s == "k" && v.at(2).s == "v", "argv");
}

test("truncated is protocol error") {
    assert!(is_protocol(decode(to_bytes("+OK"))), "no crlf");
    assert!(is_protocol(decode(to_bytes("$4\r\nab"))), "short bulk");
    assert!(is_protocol(decode(to_bytes(""))), "empty");
}

test("bad type is protocol error") {
    assert!(is_protocol(decode(to_bytes("xOK\r\n"))), "prefix");
}
