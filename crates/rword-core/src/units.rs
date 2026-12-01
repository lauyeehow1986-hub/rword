use serde::{Deserialize, Serialize};

/// 1/20 of a PostScript point (1 inch = 1,440 twips).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
pub struct Twips(pub i64);

/// English Metric Units (1 inch = 914,400 EMU; 1 pt = 12,700 EMU).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
pub struct Emu(pub i64);

/// Half-point font size (`w:sz`, e.g., 11 pt = `HalfPoints(22)`).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
pub struct HalfPoints(pub u32);

/// Eighth-point border thickness (`w:sz` on borders).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
pub struct EighthPoints(pub u32);

impl Twips {
    pub const PER_POINT: i64 = 20;
    pub const PER_INCH: i64 = 1_440;

    #[must_use]
    pub const fn from_points(pts: i64) -> Self {
        Self(pts * Self::PER_POINT)
    }

    #[must_use]
    pub const fn from_inches(inches: i64) -> Self {
        Self(inches * Self::PER_INCH)
    }

    #[must_use]
    pub const fn from_mm_trunc(mm: i64) -> Self {
        // 1 inch = 25.4 mm = 1,440 twips => 1 mm = 14,400 / 254 twips
        Self((mm * 14_400) / 254)
    }

    #[must_use]
    pub fn to_points_f64(self) -> f64 {
        #[allow(clippy::cast_precision_loss)]
        {
            self.0 as f64 / Self::PER_POINT as f64
        }
    }

    #[must_use]
    pub const fn to_emu(self) -> Emu {
        // Exact integer ratio: 914,400 / 1,440 = 635 EMU per twip
        Emu(self.0 * Emu::PER_TWIP)
    }

    #[must_use]
    pub fn to_half_points_trunc(self) -> HalfPoints {
        if self.0 <= 0 {
            return HalfPoints(0);
        }
        HalfPoints(u32::try_from(self.0 / 10).unwrap_or(u32::MAX))
    }

    #[must_use]
    pub const fn checked_add(self, rhs: Self) -> Option<Self> {
        match self.0.checked_add(rhs.0) {
            Some(v) => Some(Self(v)),
            None => None,
        }
    }

    #[must_use]
    pub const fn checked_sub(self, rhs: Self) -> Option<Self> {
        match self.0.checked_sub(rhs.0) {
            Some(v) => Some(Self(v)),
            None => None,
        }
    }
}

impl Emu {
    pub const PER_INCH: i64 = 914_400;
    pub const PER_POINT: i64 = 12_700;
    pub const PER_TWIP: i64 = 635;
    pub const PER_CM: i64 = 360_000;
    pub const PER_MM: i64 = 36_000;

    #[must_use]
    pub const fn from_points(pts: i64) -> Self {
        Self(pts * Self::PER_POINT)
    }

    #[must_use]
    pub const fn from_inches(inches: i64) -> Self {
        Self(inches * Self::PER_INCH)
    }

    #[must_use]
    pub fn from_inches_f64(inches: f64) -> Self {
        #[allow(clippy::cast_possible_truncation, clippy::cast_precision_loss)]
        Self((inches * Self::PER_INCH as f64).round() as i64)
    }

    #[must_use]
    pub const fn from_cm(cm: i64) -> Self {
        Self(cm * Self::PER_CM)
    }

    #[must_use]
    pub const fn from_mm(mm: i64) -> Self {
        Self(mm * Self::PER_MM)
    }

    #[must_use]
    pub const fn to_twips_trunc(self) -> Twips {
        Twips(self.0 / Self::PER_TWIP)
    }

    #[must_use]
    pub const fn to_twips_round(self) -> Twips {
        let half = Self::PER_TWIP / 2;
        if self.0 >= 0 {
            Twips((self.0 + half) / Self::PER_TWIP)
        } else {
            Twips((self.0 - half) / Self::PER_TWIP)
        }
    }

    #[must_use]
    pub fn to_inches_f64(self) -> f64 {
        #[allow(clippy::cast_precision_loss)]
        {
            self.0 as f64 / Self::PER_INCH as f64
        }
    }

    #[must_use]
    pub const fn checked_add(self, rhs: Self) -> Option<Self> {
        match self.0.checked_add(rhs.0) {
            Some(v) => Some(Self(v)),
            None => None,
        }
    }

    #[must_use]
    pub const fn checked_sub(self, rhs: Self) -> Option<Self> {
        match self.0.checked_sub(rhs.0) {
            Some(v) => Some(Self(v)),
            None => None,
        }
    }
}

impl HalfPoints {
    pub const PER_POINT: u32 = 2;

    #[must_use]
    pub const fn from_points(pts: u32) -> Self {
        Self(pts * Self::PER_POINT)
    }

    #[must_use]
    pub fn to_points_f64(self) -> f64 {
        f64::from(self.0) / f64::from(Self::PER_POINT)
    }

    #[must_use]
    pub const fn to_twips(self) -> Twips {
        // 1 half-point = 10 twips (since 1 pt = 20 twips)
        Twips(self.0 as i64 * 10)
    }

    #[must_use]
    pub const fn to_emu(self) -> Emu {
        // 1 half-point = 6,350 EMU (since 1 pt = 12,700 EMU)
        Emu(self.0 as i64 * 6_350)
    }

    #[must_use]
    pub const fn to_eighth_points(self) -> EighthPoints {
        EighthPoints(self.0 * 4)
    }

    #[must_use]
    pub const fn checked_add(self, rhs: Self) -> Option<Self> {
        match self.0.checked_add(rhs.0) {
            Some(v) => Some(Self(v)),
            None => None,
        }
    }

    #[must_use]
    pub const fn checked_sub(self, rhs: Self) -> Option<Self> {
        match self.0.checked_sub(rhs.0) {
            Some(v) => Some(Self(v)),
            None => None,
        }
    }
}

impl EighthPoints {
    pub const PER_POINT: u32 = 8;

    #[must_use]
    pub const fn from_points(pts: u32) -> Self {
        Self(pts * Self::PER_POINT)
    }

    #[must_use]
    pub fn to_points_f64(self) -> f64 {
        f64::from(self.0) / f64::from(Self::PER_POINT)
    }

    #[must_use]
    pub const fn to_half_points_trunc(self) -> HalfPoints {
        HalfPoints(self.0 / 4)
    }

    #[must_use]
    pub const fn to_twips_trunc(self) -> Twips {
        Twips((self.0 as i64 * Twips::PER_POINT) / Self::PER_POINT as i64)
    }

    #[must_use]
    pub const fn checked_add(self, rhs: Self) -> Option<Self> {
        match self.0.checked_add(rhs.0) {
            Some(v) => Some(Self(v)),
            None => None,
        }
    }

    #[must_use]
    pub const fn checked_sub(self, rhs: Self) -> Option<Self> {
        match self.0.checked_sub(rhs.0) {
            Some(v) => Some(Self(v)),
            None => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use proptest::prelude::*;

    #[test]
    fn exact_units() {
        assert_eq!(Twips::from_inches(1).to_emu(), Emu(Emu::PER_INCH));
        assert_eq!(Twips::from_points(1).to_emu(), Emu(Emu::PER_POINT));
        assert_eq!(Emu::from_inches(2).to_twips_trunc(), Twips::from_inches(2));
        assert_eq!(Emu::from_inches_f64(6.0), Emu(6 * Emu::PER_INCH));
        assert_eq!(Emu::from_cm(1), Emu(360_000));
        assert_eq!(Emu::from_mm(10), Emu::from_cm(1));
        assert_eq!(
            HalfPoints::from_points(12).to_twips(),
            Twips::from_points(12)
        );
        assert_eq!(HalfPoints::from_points(12).to_emu(), Emu::from_points(12));
        assert_eq!(HalfPoints(22).to_eighth_points(), EighthPoints(88));
        assert_eq!(
            EighthPoints::from_points(2).to_half_points_trunc(),
            HalfPoints::from_points(2)
        );
        assert_eq!(EighthPoints(8).to_twips_trunc(), Twips(20));
    }

    proptest! {
        #[test]
        fn twip_emu_roundtrip(tw in -10_000_000i64..10_000_000i64) {
            let t = Twips(tw);
            prop_assert_eq!(t.to_emu().to_twips_trunc(), t);
            prop_assert_eq!(t.to_emu().to_twips_round(), t);
        }

        #[test]
        fn emu_roundtrip_monotonic_and_serde(a in -1_000_000i64..1_000_000i64, b in -1_000_000i64..1_000_000i64) {
            let ea = Emu(a * Emu::PER_TWIP);
            let eb = Emu(b * Emu::PER_TWIP);
            prop_assert_eq!(a.cmp(&b), ea.cmp(&eb));
            let json = serde_json::to_string(&ea).unwrap();
            let decoded: Emu = serde_json::from_str(&json).unwrap();
            prop_assert_eq!(decoded, ea);
        }

        #[test]
        fn half_and_eighth_points_exact(hp in 0u32..500_000u32) {
            let h = HalfPoints(hp);
            prop_assert_eq!(h.to_eighth_points().to_half_points_trunc(), h);
            prop_assert_eq!(h.to_twips().to_half_points_trunc(), h);
            prop_assert_eq!(h.to_twips().to_emu(), h.to_emu());
        }

        #[test]
        fn checked_arithmetic_consistent(x in -100_000i64..100_000i64, y in -100_000i64..100_000i64) {
            let tx = Twips(x);
            let ty = Twips(y);
            prop_assert_eq!(tx.checked_add(ty).and_then(|s| s.checked_sub(ty)), Some(tx));

            let ex = Emu(x);
            let ey = Emu(y);
            prop_assert_eq!(ex.checked_add(ey).and_then(|s| s.checked_sub(ey)), Some(ex));
        }

        #[test]
        fn unsigned_checked_arithmetic(a in 0u32..100_000u32, b in 0u32..100_000u32) {
            let ha = HalfPoints(a);
            let hb = HalfPoints(b);
            prop_assert_eq!(ha.checked_add(hb).and_then(|s| s.checked_sub(hb)), Some(ha));

            let ea = EighthPoints(a);
            let eb = EighthPoints(b);
            prop_assert_eq!(ea.checked_add(eb).and_then(|s| s.checked_sub(eb)), Some(ea));
        }
    }
}
