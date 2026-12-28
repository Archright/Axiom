fn main() {
    let ap = cfg!(feature = "arbitrary_precision");
    let fr = cfg!(feature = "float_roundtrip");
    let feature = if ap { "arbitrary_precision" } else if fr { "float_roundtrip" } else { "default" };
    // C3: is_f64 on 2^64
    let text = "18446744073709551616";
    let v: serde_json::Value = text.parse().unwrap();
    let n = v.as_number().unwrap();
    // C4: f64 roundtrip of the pinned sample
    let x: f64 = 51.248178375505404;
    let json = serde_json::to_string(&x).unwrap();
    let back: f64 = serde_json::from_str(&json).unwrap();
    // C8: 1e1000 parse
    let c8 = serde_json::from_str::<serde_json::Value>("1e1000");
    let c8_obs = match &c8 {
        Err(_) => "error".to_string(),
        Ok(val) => match val.as_f64() {
            Some(_) => "ok_f64".to_string(),
            None => "ok_number_none".to_string(),
        },
    };
    println!(
        "{{\"feature\":\"{}\",\"c3_is_f64\":{},\"c4_input_bits\":\"{:016x}\",\"c4_back_bits\":\"{:016x}\",\"c8_1e1000\":\"{}\"}}",
        feature, n.is_f64(), x.to_bits(), back.to_bits(), c8_obs
    );
}
