# Third-party notices

## EasyTier core and FFI

The network core is built from [EasyTier](https://github.com/EasyTier/Easytier),
which is licensed under LGPL-3.0. The upstream source is intentionally kept in
an ignored `EasyTier/` checkout so that it can be updated independently:

```bash
./scripts/sync-upstream.sh
./scripts/build-easytier-ffi.sh
```

The packaged application dynamically links `libeasytier_ffi.dylib` and embeds
the same shared library in `EasyTierPrivilegedHelper`. Distributors must
provide the corresponding EasyTier source (including any local modifications),
the LGPL-3.0 license, and a practical way for users to replace the shared
library with a compatible build. The upstream license is included at
`licenses/EasyTier-LGPL-3.0.txt`.

The Swift app does not copy or relicense upstream Rust source. Changes to
upstream-derived Rust files must remain under the upstream license and must be
identified in release notes.

Each binary release must identify the exact EasyTier commit used to build
`libeasytier_ffi.dylib`. The release source package or the corresponding
upstream commit must remain available to users, together with a practical way
to replace that shared library with a compatible build. The packaged App does
not grant permission to use the EasyTier name or logos as a product
endorsement.

## rust-tun

EasyTier uses the upstream `rust-tun` dependency. Its license and source are
distributed through the upstream EasyTier Cargo manifest and lockfile.

## Branding

The EasyTierMac icon source is `EasyTierMac/Resources/Branding/easytier-icon.svg`.
The raster concept asset is kept alongside the source asset for packaging.
