//! Systematic Reed-Solomon erasure coding over GF(2^8).

struct Tables {
    exp: [u8; 512],
    log: [u8; 256],
}

const fn tables() -> Tables {
    let mut exp = [0u8; 512];
    let mut log = [0u8; 256];
    let mut x: u16 = 1;
    let mut i = 0;
    while i < 255 {
        exp[i] = x as u8;
        log[x as usize] = i as u8;
        x <<= 1;
        if x & 0x100 != 0 {
            x ^= 0x11d;
        }
        i += 1;
    }
    while i < 512 {
        exp[i] = exp[i - 255];
        i += 1;
    }
    Tables { exp, log }
}

static T: Tables = tables();

fn mul(a: u8, b: u8) -> u8 {
    if a == 0 || b == 0 {
        0
    } else {
        T.exp[T.log[a as usize] as usize + T.log[b as usize] as usize]
    }
}

fn inv(a: u8) -> u8 {
    T.exp[255 - T.log[a as usize] as usize]
}

/// Cauchy coefficient of parity row `j` and data column `i`.
fn coef(j: usize, i: usize) -> u8 {
    inv((j as u8) ^ (128 + i as u8))
}

fn add_mul(dst: &mut [u8], src: &[u8], c: u8) {
    if c == 0 {
        return;
    }
    if c == 1 {
        for (d, s) in dst.iter_mut().zip(src) {
            *d ^= s;
        }
        return;
    }
    let lc = T.log[c as usize] as usize;
    let mut lut = [0u8; 256];
    for (s, l) in lut.iter_mut().enumerate().skip(1) {
        *l = T.exp[T.log[s] as usize + lc];
    }
    for (d, s) in dst.iter_mut().zip(src) {
        *d ^= lut[*s as usize];
    }
}

pub fn encode(data: &[&[u8]], m: usize, len: usize) -> Vec<Vec<u8>> {
    (0..m)
        .map(|j| {
            let mut p = vec![0u8; len];
            for (i, d) in data.iter().enumerate() {
                add_mul(&mut p, d, coef(j, i));
            }
            p
        })
        .collect()
}

/// Fills missing data shards. Returns false when too few shards are present.
pub fn recover(data: &mut [Option<Vec<u8>>], parity: &[Option<Vec<u8>>], len: usize) -> bool {
    let missing: Vec<usize> = (0..data.len()).filter(|&i| data[i].is_none()).collect();
    if missing.is_empty() {
        return true;
    }
    let rows: Vec<usize> = (0..parity.len()).filter(|&j| parity[j].is_some()).take(missing.len()).collect();
    if rows.len() < missing.len() {
        return false;
    }
    let n = missing.len();
    let mut rhs: Vec<Vec<u8>> = rows
        .iter()
        .map(|&j| {
            let mut r = parity[j].clone().unwrap();
            r.resize(len, 0);
            for (i, d) in data.iter().enumerate() {
                if let Some(d) = d {
                    add_mul(&mut r, d, coef(j, i));
                }
            }
            r
        })
        .collect();
    let mut a: Vec<Vec<u8>> = rows.iter().map(|&j| missing.iter().map(|&i| coef(j, i)).collect()).collect();
    for c in 0..n {
        let Some(p) = (c..n).find(|&r| a[r][c] != 0) else { return false };
        a.swap(c, p);
        rhs.swap(c, p);
        let s = inv(a[c][c]);
        for v in a[c].iter_mut() {
            *v = mul(*v, s);
        }
        for v in rhs[c].iter_mut() {
            *v = mul(*v, s);
        }
        for r in 0..n {
            if r == c || a[r][c] == 0 {
                continue;
            }
            let f = a[r][c];
            for k in 0..n {
                a[r][k] ^= mul(f, a[c][k]);
            }
            let src = rhs[c].clone();
            add_mul(&mut rhs[r], &src, f);
        }
    }
    for (k, &i) in missing.iter().enumerate() {
        data[i] = Some(std::mem::take(&mut rhs[k]));
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip() {
        let data: Vec<Vec<u8>> = (0..10).map(|i| (0..100).map(|x| (x * 7 + i * 13) as u8).collect()).collect();
        let refs: Vec<&[u8]> = data.iter().map(|d| d.as_slice()).collect();
        let par = encode(&refs, 3, 100);
        let mut d: Vec<Option<Vec<u8>>> = data.iter().cloned().map(Some).collect();
        d[0] = None;
        d[4] = None;
        d[9] = None;
        let p: Vec<Option<Vec<u8>>> = par.into_iter().map(Some).collect();
        assert!(recover(&mut d, &p, 100));
        for i in 0..10 {
            assert_eq!(d[i].as_ref().unwrap(), &data[i]);
        }
    }
}
