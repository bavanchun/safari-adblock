//! Link target for the Swift app. The UniFFI scaffolding lives in `safari-adblock-core`;
//! re-exporting it keeps those symbols in the static and dynamic libraries built here.

pub use safari_adblock_core::*;
