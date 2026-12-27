use std::collections::BTreeMap;
use indexmap::IndexMap;

pub fn str_len(s: &str) -> usize { s.len() }
pub fn str_is_empty(s: &str) -> bool { s.is_empty() }
pub fn str_len_eq(s: &str, t: &str) -> bool { s.len() == t.len() }
pub fn string_len(s: &String) -> usize { s.len() }
pub fn string_is_empty(s: &String) -> bool { s.is_empty() }
pub fn vec_len(v: &Vec<u8>) -> usize { v.len() }
pub fn vec_is_empty(v: &Vec<u8>) -> bool { v.is_empty() }
pub fn map_len(m: &BTreeMap<u8, u8>) -> usize { m.len() }
pub fn map_is_empty(m: &BTreeMap<u8, u8>) -> bool { m.is_empty() }
pub fn idx_len(m: &IndexMap<u8, u8>) -> usize { m.len() }
pub fn idx_is_empty(m: &IndexMap<u8, u8>) -> bool { m.is_empty() }
pub fn btree_len(m: &BTreeMap<u8, u8>) -> usize { m.len() }
pub fn mut_vec_len(v: &mut Vec<u8>) -> usize { v.len() }
pub fn mut_string_push(s: &mut String) -> usize { s.push('x'); s.len() }
pub fn mut_vec_push(v: &mut Vec<u8>) -> usize { v.push(0); v.len() }
pub fn str_tail(s: &str) -> &str { &s[1..] }
