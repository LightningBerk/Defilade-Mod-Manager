//! How loud a song is to the ear (ITU-R BS.1770), so that all of them can be made about as loud.

/// Where all songs end up, in LUFS. Lower than streaming services, so that quiet songs can come
/// up to it without being cut off at the top.
const WANTED: f64 = -18.0;
const HIGHEST_PEAK: f64 = -1.0;
/// Nothing is made louder or quieter than this, in decibels.
const MOST: (f64, f64) = (-24.0, 9.0);

#[derive(Clone, Copy, Default)]
struct Filter {
    b: [f64; 3],
    a: [f64; 2],
    z: [f64; 2],
}

impl Filter {
    fn new(b: [f64; 3], a: [f64; 3]) -> Self {
        Filter {
            b: b.map(|x| x / a[0]),
            a: [a[1] / a[0], a[2] / a[0]],
            z: [0.0; 2],
        }
    }

    fn step(&mut self, x: f64) -> f64 {
        let y = self.b[0] * x + self.z[0];
        self.z[0] = self.b[1] * x - self.a[0] * y + self.z[1];
        self.z[1] = self.b[2] * x - self.a[1] * y;
        y
    }

    /// The two filters of the standard, for any sample rate.
    fn both(rate: f64) -> [Filter; 2] {
        let k = (std::f64::consts::PI * 1681.974450955533 / rate).tan();
        let (vh, q) = (10f64.powf(3.999843853973347 / 20.0), 0.7071752369554196);
        let vb = vh.powf(0.4996667741545416);
        let shelf = Filter::new(
            [
                vh + vb * k / q + k * k,
                2.0 * (k * k - vh),
                vh - vb * k / q + k * k,
            ],
            [
                1.0 + k / q + k * k,
                2.0 * (k * k - 1.0),
                1.0 - k / q + k * k,
            ],
        );
        let k = (std::f64::consts::PI * 38.13547087602444 / rate).tan();
        let q = 0.5003270373238773;
        let a0 = 1.0 + k / q + k * k;
        // The standard leaves this one's upper half as it is.
        let high = Filter {
            b: [1.0, -2.0, 1.0],
            a: [2.0 * (k * k - 1.0) / a0, (1.0 - k / q + k * k) / a0],
            z: [0.0; 2],
        };
        [shelf, high]
    }
}

pub struct Meter {
    filters: Vec<[Filter; 2]>,
    /// The energy of each tenth of a second.
    tenths: Vec<f64>,
    tenth: usize,
    count: usize,
    sum: f64,
    peak: f32,
}

impl Meter {
    pub fn new(rate: u32, channels: usize) -> Self {
        Meter {
            filters: vec![Filter::both(rate.into()); channels],
            tenths: vec![],
            tenth: (rate as usize / 10).max(1),
            count: 0,
            sum: 0.0,
            peak: 0.0,
        }
    }

    /// Samples of all channels in turn.
    pub fn hear(&mut self, samples: &[f32]) {
        for frame in samples.chunks_exact(self.filters.len()) {
            for (x, [shelf, high]) in frame.iter().zip(&mut self.filters) {
                self.peak = self.peak.max(x.abs());
                let y = high.step(shelf.step(f64::from(*x)));
                self.sum += y * y;
            }
            self.count += 1;
            if self.count == self.tenth {
                // One channel comes out of both loudspeakers, so it is heard as two.
                let heard = if self.filters.len() == 1 { 2.0 } else { 1.0 };
                self.tenths.push(self.sum * heard / self.tenth as f64);
                (self.count, self.sum) = (0, 0.0);
            }
        }
    }

    /// None for silence, or for something shorter than 0.4 seconds.
    pub fn loudness(&self) -> Option<f64> {
        let blocks: Vec<f64> = self
            .tenths
            .windows(4)
            .map(|w| w.iter().sum::<f64>() / 4.0)
            .collect();
        let level = |energy: f64| -0.691 + 10.0 * energy.log10();
        let mean = |least: f64| {
            let some = blocks.iter().filter(|e| level(**e) > least);
            let (n, sum) = some.fold((0, 0.0), |(n, sum), e| (n + 1, sum + e));
            (n > 0).then(|| level(sum / f64::from(n)))
        };
        mean(mean(-70.0)? - 10.0).filter(|l| l.is_finite())
    }

    /// The song from beginning to end in 200 steps, each a letter from A (silent) to Z (as loud
    /// as its loudest), to draw as bars. A letter each, because a library has thousands.
    pub fn shape(&self) -> String {
        const STEPS: usize = 200;
        let n = self.tenths.len();
        let step = |i: usize| {
            let part =
                &self.tenths[i * n / STEPS..((i + 1) * n / STEPS).max(i * n / STEPS + 1).min(n)];
            (part.iter().sum::<f64>() / part.len().max(1) as f64).sqrt()
        };
        let all: Vec<f64> = (0..if n == 0 { 0 } else { STEPS }).map(step).collect();
        let most = all.iter().copied().fold(1e-9, f64::max);
        let letter = |v: &f64| char::from(b'A' + (v / most * 25.0).round().clamp(0.0, 25.0) as u8);
        all.iter().map(letter).collect()
    }

    /// Decibels to add to the song.
    pub fn gain(&self) -> f64 {
        let Some(loudness) = self.loudness() else {
            return 0.0;
        };
        let room = HIGHEST_PEAK - 20.0 * f64::from(self.peak.max(1e-6)).log10();
        let gain = (WANTED - loudness).min(room.max(0.0)).clamp(MOST.0, MOST.1);
        (gain * 10.0).round() / 10.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn agrees_with_the_standard() {
        // Tech 3341, case 1: a tone of 1 kHz at -23 dBFS in both channels is -23 LUFS.
        for rate in [44_100u32, 48_000] {
            let mut meter = Meter::new(rate, 2);
            let level = 10f64.powf(-23.0 / 20.0);
            let tone: Vec<f32> = (0..rate * 5)
                .flat_map(|i| {
                    let at = f64::from(i) / f64::from(rate) * 1000.0 * std::f64::consts::TAU;
                    [(at.sin() * level) as f32; 2]
                })
                .collect();
            meter.hear(&tone);
            let heard = meter.loudness().unwrap();
            assert!((heard + 23.0).abs() < 0.1, "{heard} at {rate}");
            assert!((meter.gain() - 5.0).abs() < 0.11);
        }
        // The same in one channel is as loud, because it comes out of both loudspeakers.
        let gain = |channels: usize| {
            let mut meter = Meter::new(48_000, channels);
            let tone = (0..240_000).flat_map(|i| vec![(i as f32 * 0.13).sin() * 0.1; channels]);
            meter.hear(&tone.collect::<Vec<_>>());
            meter.gain()
        };
        assert_eq!(gain(1), gain(2));
        let mut silence = Meter::new(48_000, 1);
        silence.hear(&vec![0.0; 100_000]);
        assert_eq!(silence.gain(), 0.0);
    }
}
