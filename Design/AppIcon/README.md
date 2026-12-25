# AliPlay App Icon Sources

AliPlay uses a native iOS 26 layered Liquid Glass `.icon` bundle located at:
- `AliPlay/Resources/AppIcon.icon/icon.json`
- `AliPlay/Resources/AppIcon.icon/Assets/ApertureRing.svg` (back glass aperture annulus)
- `AliPlay/Resources/AppIcon.icon/Assets/PrismPlate.svg` (mid translucent glass squircle plate)
- `AliPlay/Resources/AppIcon.icon/Assets/PlayMonogram.svg` (front focal optical lens spine + sculpted play prism)

## Appearance Verification
Reference composite SVGs in this folder (`Default.svg`, `Dark.svg`, `Mono.svg`) show how the three layers compose across Default, Dark, and Mono (Clear Light, Clear Dark, Tinted Light, Tinted Dark).

- All SVG artwork uses pure filled contours (zero `stroke` elements) for clean Apple Icon Composer / `actool` rendering.
- Luminance separation between the high-luminance front focal monogram (`#F8FBFF`) and the deep background exceeds 45 L* so Clear and Tinted modes retain sharp legibility.
- Verified in CI by `./Scripts/verify-icon.sh` (`xcrun actool`) and packaged into `Assets.car` inside `AliPlay.app`.
