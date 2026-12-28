pub fn scan_byte(limit: u8, needle: u8) -> u8 {
    let mut i = 0u8;
    while i < limit && i != needle {
        i = i + 1;
    }
    i
}

pub fn count_zeros(limit: u8, byte: u8) -> u8 {
    let mut i = 0u8;
    let mut acc = 0u8;
    while i < limit {
        if byte == 0 {
            acc = acc + 1;
        }
        i = i + 1;
    }
    acc
}

pub fn remaining_depth(n: u32) -> u32 {
    if n == 0 {
        128
    } else {
        let r = remaining_depth(n - 1);
        if r == 0 {
            0
        } else {
            r - 1
        }
    }
}

pub fn count_down(n: u32) -> u32 {
    if n == 0 {
        0
    } else {
        count_down(n - 1) + 1
    }
}

pub fn error_at_zero(n: u32) -> u32 {
    if n == 0 {
        1
    } else {
        error_at_zero(n - 1)
    }
}

pub fn unbounded_loop(x: u8) -> u8 {
    let mut i = x;
    loop {
        i = i + 1;
    }
}

pub fn loop_forever(mut x: u8) -> u8 {
    loop {
        if x == 0 {
            break;
        }
        x = x - 1;
    }
    x
}

pub fn always_recurses(n: u32) -> u32 {
    always_recurses(n)
}
