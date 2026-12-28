//! Packs plain samples as .qoa (qoaformat.org), which Godot can play and which takes a fifth of
//! the space of a .wav.

const SLICE: usize = 20;
/// Samples of each channel in one frame.
const FRAME: usize = 256 * SLICE;
const SCALES: [i32; 16] = [
    1, 7, 21, 45, 84, 138, 211, 304, 421, 562, 731, 928, 1157, 1419, 1715, 2048,
];
const QUANT: [u8; 17] = [7, 7, 7, 5, 5, 3, 3, 1, 0, 0, 2, 2, 4, 4, 6, 6, 6];
const STEPS: [f64; 8] = [0.75, -0.75, 2.5, -2.5, 4.5, -4.5, 7.0, -7.0];

/// What each scale and each of the eight steps adds, rounded away from zero.
static ADDS: std::sync::LazyLock<[[i32; 8]; 16]> =
    std::sync::LazyLock::new(|| SCALES.map(|s| STEPS.map(|d| (f64::from(s) * d).round() as i32)));

/// One divided by each scale, in 65,536ths and rounded up.
fn reciprocal(scale: i32) -> i32 {
    (65536 + scale - 1) / scale
}

#[derive(Clone, Copy)]
struct Lms {
    history: [i32; 4],
    weights: [i32; 4],
}

impl Lms {
    fn guess(&self) -> i32 {
        let sum = (self.history.iter().zip(&self.weights))
            .fold(0i32, |s, (h, w)| s.wrapping_add(h.wrapping_mul(*w)));
        sum >> 13
    }

    fn learn(&mut self, sample: i32, rest: i32) {
        let delta = rest >> 4;
        for (w, h) in self.weights.iter_mut().zip(self.history) {
            *w = w.wrapping_add(if h < 0 { -delta } else { delta });
        }
        self.history.rotate_left(1);
        self.history[3] = sample;
    }
}

pub struct Encoder {
    channels: usize,
    rate: u32,
    lms: Vec<Lms>,
    scales: Vec<usize>,
    waiting: Vec<i16>,
    samples: u32,
    out: Vec<u8>,
}

impl Encoder {
    pub fn new(rate: u32, channels: usize) -> Self {
        let lms = Lms {
            history: [0; 4],
            weights: [0, 0, -(1 << 13), 1 << 14],
        };
        Encoder {
            channels,
            rate,
            lms: vec![lms; channels],
            scales: vec![0; channels],
            waiting: vec![],
            samples: 0,
            out: b"qoaf\0\0\0\0".to_vec(),
        }
    }

    /// Samples of all channels in turn.
    pub fn add(&mut self, samples: impl Iterator<Item = i16>) {
        self.waiting.extend(samples);
        let whole = FRAME * self.channels;
        let mut from = 0;
        while self.waiting.len() - from >= whole {
            let frame: Vec<i16> = self.waiting[from..from + whole].to_vec();
            self.frame(&frame);
            from += whole;
        }
        self.waiting.drain(..from);
    }

    pub fn finish(mut self) -> Vec<u8> {
        let rest = std::mem::take(&mut self.waiting);
        if rest.len() >= self.channels {
            self.frame(&rest);
        }
        self.out[4..8].copy_from_slice(&self.samples.to_be_bytes());
        self.out
    }

    fn frame(&mut self, samples: &[i16]) {
        let (channels, each) = (self.channels, samples.len() / self.channels);
        let slices = each.div_ceil(SLICE);
        let size = 8 + 16 * channels + 8 * slices * channels;
        let head = (channels as u64) << 56
            | u64::from(self.rate) << 32
            | (each as u64) << 16
            | size as u64;
        self.out.extend(head.to_be_bytes());
        for lms in &self.lms {
            for v in lms.history.iter().chain(&lms.weights) {
                self.out.extend((*v as i16).to_be_bytes());
            }
        }
        for at in (0..each).step_by(SLICE) {
            for c in 0..channels {
                let end = each.min(at + SLICE);
                let mut slice = [0i32; SLICE];
                for (s, i) in slice.iter_mut().zip(at..end) {
                    *s = samples[i * channels + c].into();
                }
                let packed = self.slice(c, &slice[..end - at]);
                self.out.extend(packed.to_be_bytes());
            }
        }
        self.samples += each as u32;
    }

    /// Tries every scale, beginning with the last one that was best, and keeps the closest.
    fn slice(&mut self, channel: usize, samples: &[i32]) -> u64 {
        let before = self.lms[channel];
        let mut best = (u64::MAX, 0u64, before, 0);
        for n in 0..16 {
            let scale = (n + self.scales[channel]) % 16;
            let (mut lms, mut packed, mut rank) = (before, scale as u64, 0u64);
            let reciprocal = reciprocal(SCALES[scale]);
            for &sample in samples {
                let guess = lms.guess();
                let rest = sample - guess;
                let scaled = (rest.wrapping_mul(reciprocal).wrapping_add(1 << 15)) >> 16;
                // Rounds away from zero.
                let scaled = scaled + (rest.signum() - scaled.signum());
                let step = QUANT[(scaled.clamp(-8, 8) + 8) as usize];
                let add = ADDS[scale][usize::from(step)];
                let made = (guess + add).clamp(-32768, 32767);
                let off = i64::from(sample - made);
                // Large weights would run over in a player that uses 16 bits for them.
                let heavy: i32 = lms.weights.iter().map(|w| (w >> 8) * (w >> 8)).sum();
                let heavy = i64::from(((heavy >> 2) - 0x8ff).max(0));
                rank = rank.saturating_add((off * off + heavy * heavy) as u64);
                if rank > best.0 {
                    break;
                }
                lms.learn(made, add);
                packed = packed << 3 | u64::from(step);
            }
            if rank < best.0 {
                best = (rank, packed, lms, scale);
            }
        }
        self.lms[channel] = best.2;
        self.scales[channel] = best.3;
        best.1 << ((SLICE - samples.len()) * 3)
    }
}

/// A frame read back.
pub struct Frame {
    pub rate: u32,
    pub channels: usize,
    pub samples: Vec<i16>,
}

/// Reads a .qoa piece by piece. Nothing it says about itself is believed: an error is the end.
pub fn frames(b: &[u8]) -> impl Iterator<Item = Option<Frame>> + '_ {
    let mut at = 8;
    let mut good = b.starts_with(b"qoaf");
    std::iter::from_fn(move || {
        if !good || at >= b.len() {
            return None;
        }
        let frame = frame(&b[at..]);
        match &frame {
            Some((_, size)) => at += size,
            None => good = false,
        }
        Some(frame.map(|f| f.0))
    })
}

fn frame(b: &[u8]) -> Option<(Frame, usize)> {
    let word = |at: usize| Some(u64::from_be_bytes(b.get(at..at + 8)?.try_into().ok()?));
    let head = word(0)?;
    let channels = (head >> 56) as usize;
    let rate = (head >> 32) as u32 & 0xff_ffff;
    let each = (head >> 16) as usize & 0xffff;
    let size = 8 + 16 * channels + 8 * each.div_ceil(SLICE) * channels;
    let fits = (1..=8).contains(&channels) && (1..=FRAME).contains(&each);
    if !fits || size != (head & 0xffff) as usize || b.len() < size {
        return None;
    }
    let mut all = Vec::with_capacity(channels);
    for c in 0..channels {
        let four = |at: usize| Some(word(at)?.to_be_bytes());
        let read = |v: [u8; 8]| {
            std::array::from_fn(|i| i16::from_be_bytes([v[i * 2], v[i * 2 + 1]]).into())
        };
        all.push(Lms {
            history: read(four(8 + 16 * c)?),
            weights: read(four(16 + 16 * c)?),
        });
    }
    let mut samples = vec![0; each * channels];
    let mut at = 8 + 16 * channels;
    for start in (0..each).step_by(SLICE) {
        for (c, lms) in all.iter_mut().enumerate() {
            let slice = word(at)?;
            at += 8;
            let adds = &ADDS[(slice >> 60) as usize];
            for i in 0..SLICE {
                let add = adds[(slice >> (57 - 3 * i)) as usize & 7];
                let made = lms.guess().saturating_add(add).clamp(-32768, 32767);
                lms.learn(made, add);
                if let Some(s) = samples.get_mut((start + i) * channels + c) {
                    *s = made as i16;
                }
            }
        }
    }
    let frame = Frame {
        rate,
        channels,
        samples,
    };
    Some((frame, size))
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// A plain player, written from the description of the format and not from the code above.
    pub(crate) fn decode(b: &[u8]) -> (u32, usize, Vec<i16>) {
        assert_eq!(&b[..4], b"qoaf");
        let (mut at, mut out, mut rate, mut channels) = (8, vec![], 0, 0);
        while at < b.len() {
            let head = u64::from_be_bytes(b[at..at + 8].try_into().unwrap());
            channels = (head >> 56) as usize;
            rate = (head >> 32) as u32 & 0xff_ffff;
            let each = (head >> 16) as usize & 0xffff;
            let end = at + (head & 0xffff) as usize;
            at += 8;
            let mut state = vec![];
            for _ in 0..channels {
                let v: Vec<i32> = b[at..at + 16]
                    .chunks(2)
                    .map(|x| i16::from_be_bytes([x[0], x[1]]).into())
                    .collect();
                state.push((v[..4].to_vec(), v[4..].to_vec()));
                at += 16;
            }
            let start = out.len();
            out.resize(start + each * channels, 0);
            for s in (0..each).step_by(20) {
                for (c, (h, w)) in state.iter_mut().enumerate() {
                    let slice = u64::from_be_bytes(b[at..at + 8].try_into().unwrap());
                    at += 8;
                    let scale = SCALES[(slice >> 60) as usize];
                    for i in 0..20 {
                        let step = (slice >> (57 - 3 * i)) & 7;
                        let add = (f64::from(scale) * STEPS[step as usize]).round() as i32;
                        let guess = (0..4).map(|n| h[n] * w[n]).sum::<i32>() >> 13;
                        let made = (guess + add).clamp(-32768, 32767);
                        for n in 0..4 {
                            w[n] += if h[n] < 0 { -(add >> 4) } else { add >> 4 };
                        }
                        h.remove(0);
                        h.push(made);
                        if s + i < each {
                            out[start + (s + i) * channels + c] = made as i16;
                        }
                    }
                }
            }
            assert_eq!(at, end);
        }
        (rate, channels, out)
    }

    #[test]
    fn comes_back_nearly_the_same() {
        let song: Vec<i16> = (0..30_123)
            .flat_map(|i| {
                let t = f64::from(i) / 44_100.0;
                let a = (t * 440.0 * std::f64::consts::TAU).sin() * 9000.0
                    + (t * 3100.0 * std::f64::consts::TAU).sin() * 2000.0;
                [a as i16, (a * 0.5) as i16]
            })
            .collect();
        let mut encoder = Encoder::new(44_100, 2);
        for part in song.chunks(998) {
            encoder.add(part.iter().copied());
        }
        let packed = encoder.finish();
        assert!(packed.len() * 9 < song.len() * 2 * 2);
        let (rate, channels, back) = decode(&packed);
        let ours: Vec<i16> = frames(&packed).flat_map(|f| f.unwrap().samples).collect();
        assert!(ours == back);
        assert_eq!((rate, channels, back.len()), (44_100, 2, song.len()));
        let off: f64 = (song.iter().zip(&back))
            .map(|(a, b)| f64::from(i32::from(*a) - i32::from(*b)).powi(2))
            .sum();
        let all: f64 = song.iter().map(|a| f64::from(*a).powi(2)).sum();
        let clear = 10.0 * (all / off).log10();
        assert!(clear > 40.0, "only {clear} dB");
    }
}
