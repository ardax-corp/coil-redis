// RedisError derives Show and Eq (record variants share `message`, coil-lang#2033).
use tests::assert;
use redis::RedisError;
use string::format;

test("RedisError derives Show") {
    assert!(format("%v", RedisError::Incomplete) == "RedisError::Incomplete");
    assert!(
        format("%v", RedisError::Protocol { message: "bad" }) ==
        "RedisError::Protocol { message: bad }",
    );
    assert!(
        format("%v", RedisError::Server { message: "ERR" }) == "RedisError::Server { message: ERR }",
    );
    assert!(
        format("%v", RedisError::Io(IoError::AlreadyClosed)) == "RedisError::Io(AlreadyClosed)",
    );
}

test("RedisError derives Eq") {
    assert!(RedisError::Protocol { message: "a" } == RedisError::Protocol { message: "a" });
    assert!(RedisError::Protocol { message: "a" } != RedisError::Server { message: "a" });
    assert!(RedisError::Server { message: "a" } != RedisError::Server { message: "b" });
    assert!(RedisError::Io(IoError::AlreadyClosed) == RedisError::Io(IoError::AlreadyClosed));
    assert!(RedisError::Incomplete != RedisError::Utf8);
}
