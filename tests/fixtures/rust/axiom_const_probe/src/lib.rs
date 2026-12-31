pub const SCALE_SHIFT: u32 = 16;
pub const SIGN_SHIFT: u32 = 31;
pub const BOOL_TRUE: bool = true;
pub const COMPUTED: u32 = 1 + 2;
pub static STATIC_K: u32 = 9;
pub const U8_K: u8 = 7;
pub const U64_K: u64 = 5;
pub const USIZE_K: usize = 4;

pub const MAX_SCALE: u8 = 28;
pub const MAX_SCALE_U32: u32 = MAX_SCALE as _;
pub const ALIAS_U32: u32 = SCALE_SHIFT;

pub struct S;
impl S {
    pub const MAX_SCALE: u32 = 28;
    pub fn use_assoc(scale: u32) -> bool {
        scale <= Self::MAX_SCALE
    }
    pub fn use_assoc_ge(scale: u32) -> bool {
        scale >= Self::MAX_SCALE
    }
}

pub struct D;
impl D {
    pub const MAX_SCALE: u32 = MAX_SCALE_U32;
}

pub fn flags(neg: bool, scale: u32) -> u32 {
    (scale << SCALE_SHIFT) | ((neg as u32) << SIGN_SHIFT)
}

pub fn use_const() -> u32 {
    SCALE_SHIFT
}

pub fn use_const_add(x: u32) -> u32 {
    x + SCALE_SHIFT
}

pub fn use_const_ge(x: u32) -> bool {
    x >= SCALE_SHIFT
}

pub fn use_bool() -> bool {
    BOOL_TRUE
}

pub fn use_computed() -> u32 {
    COMPUTED
}

pub fn use_static() -> u32 {
    STATIC_K
}

pub fn use_u8() -> u8 {
    U8_K
}

pub fn use_u64() -> u64 {
    U64_K
}

pub fn use_usize() -> usize {
    USIZE_K
}

pub fn use_assoc_path() -> u32 {
    S::MAX_SCALE
}

pub fn use_alias() -> u32 {
    ALIAS_U32
}

pub fn use_chain() -> u32 {
    D::MAX_SCALE
}

pub fn use_direct_max() -> u8 {
    MAX_SCALE
}

pub fn use_direct_max_u32() -> u32 {
    MAX_SCALE_U32
}
