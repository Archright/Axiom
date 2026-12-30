use std::ops::Neg;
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

pub fn half_f(x: f64) -> f64 {
    0.5
}

pub fn neg_one_half_f(x: f64) -> f64 {
    -1.5
}

pub fn neg_zero_f(x: f64) -> f64 {
    -0.0
}

pub fn lt_half_f(x: f64) -> bool {
    x < 0.5
}

pub fn eq_half_f(x: f64) -> bool {
    x == 0.5
}

pub fn pick_half_f(x: f64) -> f64 {
    if x == 0.5 { 0.5 } else { 1.5 }
}

pub fn tenth_f(x: f64) -> f64 {
    0.1
}

pub fn big_f(x: f64) -> f64 {
    1e308
}

pub fn copysign_f(x: f64, y: f64) -> f64 {
    x.copysign(y)
}

pub fn inf_const_f(x: f64) -> f64 {
    let _ = x;
    f64::INFINITY
}

pub fn neg_inf_const_f(x: f64) -> f64 {
    let _ = x;
    f64::NEG_INFINITY
}

pub fn nan_const_f(x: f64) -> f64 {
    let _ = x;
    f64::NAN
}

pub fn max_const_f(x: f64) -> f64 {
    let _ = x;
    f64::MAX
}

pub fn min_const_f(x: f64) -> f64 {
    let _ = x;
    f64::MIN
}

pub fn min_pos_const_f(x: f64) -> f64 {
    let _ = x;
    f64::MIN_POSITIVE
}

pub fn eps_const_f(x: f64) -> f64 {
    let _ = x;
    f64::EPSILON
}

pub fn eq_inf_const_f(x: f64) -> bool {
    x == f64::INFINITY
}

pub fn copysign_inf_const_f(x: f64) -> f64 {
    x.copysign(f64::INFINITY)
}

pub fn signum_f(x: f64) -> f64 {
    x.signum()
}

pub fn neg_float_f(x: f64) -> f64 {
    -x
}

pub fn max_f(x: f64, y: f64) -> f64 {
    x.max(y)
}

pub fn min_f(x: f64, y: f64) -> f64 {
    x.min(y)
}

pub fn next_up_f(x: f64) -> f64 {
    x.next_up()
}

pub fn next_down_f(x: f64) -> f64 {
    x.next_down()
}


pub fn pi_const_f(x: f64) -> f64 {
    let _ = x;
    core::f64::consts::PI
}

pub fn tau_const_f(x: f64) -> f64 {
    let _ = x;
    core::f64::consts::TAU
}

pub fn e_const_f(x: f64) -> f64 {
    let _ = x;
    core::f64::consts::E
}

pub fn sqrt2_const_f(x: f64) -> f64 {
    let _ = x;
    core::f64::consts::SQRT_2
}

pub fn frac_pi_2_const_f(x: f64) -> f64 {
    let _ = x;
    core::f64::consts::FRAC_PI_2
}

pub fn ln2_const_f(x: f64) -> f64 {
    let _ = x;
    core::f64::consts::LN_2
}

pub fn log2_e_const_f(x: f64) -> f64 {
    let _ = x;
    core::f64::consts::LOG2_E
}

pub fn log10_2_const_f(x: f64) -> f64 {
    let _ = x;
    core::f64::consts::LOG10_2
}

pub fn clamp_f(x: f64, lo: f64, hi: f64) -> f64 {
    x.clamp(lo, hi)
}

pub fn ne_f(x: f64, y: f64) -> bool {
    x != y
}

pub fn clamp_range_f(x: f64) -> f64 {
    x.clamp(0.0, 1.0)
}

pub fn max_half_f(x: f64) -> f64 {
    x.max(0.5)
}

pub fn min_half_f(x: f64) -> f64 {
    x.min(0.5)
}

pub fn copysign_neg_f(x: f64) -> f64 {
    x.copysign(-1.0)
}

pub fn max_half_lhs_f(x: f64) -> f64 {
    0.5_f64.max(x)
}

pub fn abs_const_recv_f(x: f64) -> f64 {
    let _ = x;
    -1.5_f64.abs()
}

pub fn not_bool_f(x: f64) -> bool {
    !x.is_finite()
}

pub fn not_eq_f(x: f64, y: f64) -> bool {
    !(x == y)
}

pub fn not_lt_f(x: f64, y: f64) -> bool {
    !(x < y)
}

pub fn not_param_f(b: bool) -> bool {
    !b
}

pub fn not_local_f(x: f64) -> bool {
    let b = x.is_finite();
    !b
}

pub fn not_and_param_f(a: bool, b: bool) -> bool {
    !(a && b)
}

pub fn signum_const_f(x: f64) -> f64 {
    let _ = x;
    1.5_f64.signum()
}

pub fn is_finite_const_f(x: f64) -> bool {
    let _ = x;
    1.5_f64.is_finite()
}

pub fn is_sign_negative_const_f(x: f64) -> bool {
    let _ = x;
    (-1.5_f64).is_sign_negative()
}

pub fn is_normal_const_f(x: f64) -> bool {
    let _ = x;
    0.5_f64.is_normal()
}

pub fn from_bits_const_f(x: f64) -> f64 {
    let _ = x;
    f64::from_bits(0x3FF0000000000000)
}

pub fn to_bits_const_f(x: f64) -> u64 {
    let _ = x;
    1.0_f64.to_bits()
}

pub fn next_up_const_f(x: f64) -> f64 {
    let _ = x;
    1.0_f64.next_up()
}

pub fn next_down_const_f(x: f64) -> f64 {
    let _ = x;
    1.0_f64.next_down()
}

pub fn u64_to_f64_const_f(x: u64) -> f64 {
    let _ = x;
    7_u64 as f64
}

pub fn u32_to_f64_const_f(x: u64) -> f64 {
    let _ = x;
    4294967295_u32 as f64
}

pub fn f64_to_u32_const_f(x: f64) -> u32 {
    let _ = x;
    7.0_f64 as u32
}

pub fn f64_to_u64_const_f(x: f64) -> u64 {
    let _ = x;
    4294967295.0_f64 as u64
}

pub fn f64_to_u32_param_f(x: f64) -> u32 {
    x as u32
}

pub fn abs_neg_const_f(x: f64) -> f64 {
    let _ = x;
    (-1.5_f64).abs()
}


pub fn neg_call_f(x: f64) -> f64 {
    x.neg()
}

pub fn neg_call_const_f(x: f64) -> f64 {
    let _ = x;
    0.5_f64.neg()
}


pub fn pick_lt_half_f(x: f64) -> f64 {
    if x < 0.5 { 0.5 } else { 1.5 }
}


pub fn pick_le_half_f(x: f64) -> f64 {
    if x <= 0.5 { 0.5 } else { 1.5 }
}

pub fn pick_gt_half_f(x: f64) -> f64 {
    if x > 0.5 { 0.5 } else { 1.5 }
}

pub fn pick_ge_half_f(x: f64) -> f64 {
    if x >= 0.5 { 0.5 } else { 1.5 }
}

pub fn pick_ne_half_f(x: f64) -> f64 {
    if x != 0.5 { 0.5 } else { 1.5 }
}


pub fn nan_else_id(x: f64) -> f64 {
    if x.is_nan() { 0.0 } else { x }
}


pub fn inf_else_neg_f(x: f64) -> f64 {
    if x.is_infinite() { 0.0 } else { x }
}


pub fn signbit_else_neg_f(x: f64) -> f64 {
    if x.is_sign_negative() { 0.0 } else { x }
}


pub fn posbit_else_neg_f(x: f64) -> f64 {
    if x.is_sign_positive() { 0.0 } else { x }
}


pub fn normal_else_neg_f(x: f64) -> f64 {
    if x.is_normal() { 0.0 } else { x }
}


pub fn subnorm_else_neg_f(x: f64) -> f64 {
    if x.is_subnormal() { 0.0 } else { x }
}


pub fn neg_else_id_f(x: f64) -> f64 {
    if x.is_finite() { -x } else { x }
}


pub fn abs_else_id_f(x: f64) -> f64 {
    if x.is_finite() { x.abs() } else { x }
}


pub fn next_up_else_id_f(x: f64) -> f64 {
    if x.is_finite() { x.next_up() } else { x }
}


pub fn next_down_else_id_f(x: f64) -> f64 {
    if x.is_finite() { x.next_down() } else { x }
}


pub fn signum_else_id_f(x: f64) -> f64 {
    if x.is_finite() { x.signum() } else { x }
}


pub fn neg_call_else_id_f(x: f64) -> f64 {
    if x.is_finite() { x.neg() } else { x }
}


pub fn copysign_else_const_f(x: f64) -> f64 {
    if x.is_finite() { x.copysign(1.0) } else { x }
}


pub fn max_else_half_f(x: f64) -> f64 {
    if x.is_finite() { x.max(0.5) } else { x }
}


pub fn min_else_half_f(x: f64) -> f64 {
    if x.is_finite() { x.min(0.5) } else { x }
}


pub fn clamp_else_const_f(x: f64) -> f64 {
    if x.is_finite() { x.clamp(0.0, 1.0) } else { x }
}


pub fn max_else_place_f(x: f64) -> f64 {
    if x.is_finite() { x.max(x) } else { x }
}


pub fn min_else_place_f(x: f64) -> f64 {
    if x.is_finite() { x.min(x) } else { x }
}


pub fn copysign_else_place_f(x: f64) -> f64 {
    if x.is_finite() { x.copysign(x) } else { x }
}


pub fn clamp_else_place_f(x: f64) -> f64 {
    if x.is_finite() { x.clamp(x, x) } else { x }
}


pub fn abs_then_max_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().max(1.0) } else { x }
}


pub fn max_place_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.max(x).abs() } else { x }
}


pub fn max_place_then_abs_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.max(x).abs().neg() } else { x }
}


pub fn max_const_lhs_f(x: f64) -> f64 {
    if x.is_finite() { 1.0_f64.max(x) } else { x }
}


pub fn min_const_lhs_f(x: f64) -> f64 {
    if x.is_finite() { 1.0_f64.min(x) } else { x }
}


pub fn abs_then_min_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().min(1.0) } else { x }
}


pub fn abs_then_clamp_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().clamp(0.0, 1.0) } else { x }
}


pub fn copysign_const_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.copysign(1.0).neg() } else { x }
}


pub fn min_place_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.min(x).abs() } else { x }
}


pub fn clamp_place_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.clamp(x, x).abs() } else { x }
}


pub fn abs_then_copysign_const_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().copysign(1.0) } else { x }
}


pub fn pi_max_f(x: f64) -> f64 {
    if x.is_finite() { core::f64::consts::PI.max(x) } else { x }
}


pub fn max_pi_f(x: f64) -> f64 {
    if x.is_finite() { x.max(core::f64::consts::PI) } else { x }
}


pub fn copysign_const_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.copysign(1.0).abs() } else { x }
}


pub fn neg_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().abs() } else { x }
}


pub fn neg_then_abs_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().abs().neg() } else { x }
}


pub fn abs_then_neg_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().neg().abs() } else { x }
}


pub fn neg_then_abs_then_neg_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().abs().neg().abs() } else { x }
}


pub fn abs_then_abs_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().abs().neg() } else { x }
}


pub fn neg_then_neg_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().neg().abs() } else { x }
}


pub fn neg_then_neg_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().neg().neg() } else { x }
}


pub fn abs_then_neg_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().neg().neg() } else { x }
}


pub fn neg_then_abs_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().abs().abs() } else { x }
}


pub fn abs_then_neg_then_abs_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().neg().abs().neg() } else { x }
}


pub fn abs_then_neg_then_abs_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().neg().abs().abs() } else { x }
}


pub fn neg_then_abs_then_abs_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().abs().abs().abs() } else { x }
}


pub fn abs_then_abs_then_abs_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().abs().abs().neg() } else { x }
}


pub fn neg_then_neg_then_abs_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().neg().abs().abs() } else { x }
}


pub fn neg_then_neg_then_neg_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().neg().neg().abs() } else { x }
}


pub fn neg_then_abs_then_neg_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().abs().neg().neg() } else { x }
}


pub fn abs_then_abs_then_neg_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().abs().neg().abs() } else { x }
}


pub fn abs_then_neg_then_neg_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().neg().neg().abs() } else { x }
}


pub fn abs_then_abs_then_abs_then_abs_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().abs().abs().abs() } else { x }
}


pub fn abs_then_abs_then_neg_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.abs().abs().neg().neg() } else { x }
}


pub fn neg_then_neg_then_abs_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().neg().abs().neg() } else { x }
}


pub fn neg_then_neg_then_neg_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().neg().neg().neg() } else { x }
}


pub fn neg_then_abs_then_neg_then_abs_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().abs().neg().abs().neg() } else { x }
}


pub fn neg_then_abs_then_abs_then_neg_f(x: f64) -> f64 {
    if x.is_finite() { x.neg().abs().abs().neg() } else { x }
}


pub fn number_from_f64_is_some_f(x: f64) -> bool {
    x.is_finite()
}

pub fn number_as_f64_float_f(x: f64) -> f64 {
    x
}

pub fn number_from_f64_then_as_f64_f(x: f64) -> f64 {
    if x.is_finite() { x } else { 0.0 }
}
