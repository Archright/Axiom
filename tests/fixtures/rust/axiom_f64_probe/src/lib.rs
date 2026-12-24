pub fn is_finite_f(x: f64) -> bool {
    x.is_finite()
}

pub fn is_nan_f(x: f64) -> bool {
    x.is_nan()
}

pub fn is_infinite_f(x: f64) -> bool {
    x.is_infinite()
}

pub fn is_finite_then_id(x: f64) -> f64 {
    if x.is_finite() { x } else { 0.0 }
}
