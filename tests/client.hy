// Live TCP tests. Skip when Redis is not listening (CI must not hang).
use tests::assert;
use redis::{Client, RedisError};
use string::{to_bytes};

fn ping_or_zero(Client c) -> int {
    let pong = match c.ping() {
        Result::Ok(s) => s,
        Result::Err(_) => "",
    };
    match c.close() {
        Result::Ok(_) => 0,
        Result::Err(_) => 0,
    };
    if pong == "PONG" {
        return 1;
    }
    return 0;
}

fn try_live() -> int {
    return match Client::connect("127.0.0.1", 6379) {
        Result::Ok(c) => ping_or_zero(c),
        Result::Err(_) => 2,
    };
}

test("connect skip or ping") {
    let r = try_live();
    assert!(r == 1 || r == 2, "live redis");
}

test("connect failure is RedisError") {
    match Client::connect("127.0.0.1", 1) {
        Result::Ok(_) => {
            assert!(false, "port 1 should fail");
        },
        Result::Err(e) => match e {
            RedisError::Io { message } => {
                assert!(to_bytes(message).len() > 0, "io");
            },
            default => {
                assert!(false, "expected Io");
            },
        },
    };
}
