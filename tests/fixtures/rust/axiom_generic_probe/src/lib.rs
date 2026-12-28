pub trait Marker {
    fn tag(&self) -> u8;
}

pub struct Dog;

impl Marker for Dog {
    fn tag(&self) -> u8 {
        7
    }
}

pub fn add_one(x: u8) -> u8 {
    x + 1
}

pub fn wrap_add_one(x: u8) -> u8 {
    add_one(x)
}

pub fn id<T>(x: T) -> T {
    x
}

pub fn use_id(x: u8) -> u8 {
    id(x)
}
