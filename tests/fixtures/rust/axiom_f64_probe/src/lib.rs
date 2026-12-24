pub fn is_finite_f(x: f64) -> bool {
    x.is_finite()
}

pub fn is_nan_f(x: f64) -> bool {
    x.is_nan()
}

pub fn is_infinite_f(x: f64) -> bool {
    x.is_infinite()
}

pub fn is_sign_negative_f(x: f64) -> bool {
    x.is_sign_negative()
}

pub fn is_sign_positive_f(x: f64) -> bool {
    x.is_sign_positive()
}

pub fn eq_f(x: f64, y: f64) -> bool {
    x == y
}

pub fn id_f(x: f64) -> f64 {
    x
}

pub fn is_finite_then_id(x: f64) -> f64 {
    if x.is_finite() { x } else { 0.0 }
}

pub fn lt_f(x: f64, y: f64) -> bool {
    x < y
}

pub fn le_f(x: f64, y: f64) -> bool {
    x <= y
}

pub fn gt_f(x: f64, y: f64) -> bool {
    x > y
}

pub fn ge_f(x: f64, y: f64) -> bool {
    x >= y
}

pub fn is_normal_f(x: f64) -> bool {
    x.is_normal()
}

pub fn is_subnormal_f(x: f64) -> bool {
    x.is_subnormal()
}

pub fn abs_f(x: f64) -> f64 {
    x.abs()
}

pub fn to_bits_f(x: f64) -> u64 {
    x.to_bits()
}

pub fn from_bits_f(x: u64) -> f64 {
    f64::from_bits(x)
}
