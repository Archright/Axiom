fn main() {
    let text = "18446744073709551616";
    let value: serde_json::Value = text.parse().expect("witness parses as JSON");
    let number = value.as_number().expect("witness is a Number");
    let feature = if cfg!(feature = "arbitrary_precision") {
        "arbitrary_precision"
    } else {
        "default"
    };
    println!(
        "{{\"feature\":\"{}\",\"is_f64\":{},\"is_i64\":{},\"is_u64\":{}}}",
        feature,
        number.is_f64(),
        number.is_i64(),
        number.is_u64()
    );
}