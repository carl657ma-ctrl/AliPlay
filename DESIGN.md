# DESIGN.md — AliPlay Visual & Liquid Glass Design System

AliPlay is an **operate-mode** local media player built for iOS 26. Clarity, speed, scanability, and quiet restraint take priority over decoration. All branding, iconography, copy, and layout are 100% original to AliPlay.

## 1. Liquid Glass Principles (iOS 26 Native)
- **Real system Liquid Glass only**: Never imitate Liquid Glass with stacked `.ultraThinMaterial`, fake white border strokes, or hand-rolled frosted gradients.
- **Native SwiftUI surfaces first**: Use `NavigationStack`, native `.toolbar`, `.searchable`, `.sheet`, `Menu`, `.contextMenu`, and `.swipeActions` so system navigation bars, sheets, and controls receive native iOS 26 Liquid Glass and scroll-edge transitions automatically. Never override system navigation bar or sheet backgrounds with opaque fills.
- **Custom player controls**:
  - Apply `.glassEffect(.regular, in: ...)` or `.glassEffect(.clear, in: ...)` directly on floating player HUD controls.
  - Attach `.interactive()` **only** to truly tappable/interactive controls (buttons, pills, transport controls). Never mark static badges or labels interactive.
  - Group neighbouring glass controls inside `GlassEffectContainer(spacing:)` with matching layout spacing so shapes blend cleanly and render efficiently in one pass.
  - Use `.glassEffectID(_:in:)` morphing only for well-defined, smooth state transitions (e.g., expanding/collapsing locked state or secondary controls) where it stays locked at 60 fps on iPhone 13.
- **No glass-on-glass**: Never nest a `.glassEffect()` view inside another `.glassEffect()` surface.
- **No glass on content**: Home screen thumbnail cards, list rows, empty states, and page backgrounds use clean semantic solid/grouped system surfaces—never glass. Glass belongs strictly to navigation and floating controls.
- **Contrast over video**: Because video frames range from pure `#000000` to pure `#FFFFFF` and high-frequency detail, place subtle top/bottom linear edge scrims (`black.opacity(0.0)` → `black.opacity(0.45)`) behind the floating glass HUD chrome so `.regular` / `.clear` Liquid Glass controls maintain >= 4.5:1 text/icon legibility on every frame without muddying the picture.

## 2. Color Tokens
| Token | Light Mode | Dark Mode | Usage |
|---|---|---|---|
| `AccentColor` | Deep Sky Azure `#0284C7` (P3 `0.01, 0.52, 0.78`) | Luminous Cyan Azure `#38BDF8` (P3 `0.22, 0.74, 0.97`) | Restrained single brand accent for primary action, active scrubber fill, active checkmarks |
| `CanvasBackground` | `Color(.systemBackground)` | `Color(.systemBackground)` | Home screen root |
| `GroupedBackground` | `Color(.systemGroupedBackground)` | `Color(.systemGroupedBackground)` | Settings, About, Guide |
| `CardSurface` | `Color(.secondarySystemBackground)` | `Color(.secondarySystemBackground)` | 16:9 thumbnail placeholder & metadata surface (non-glass) |
| `PlayerCanvas` | `#000000` (pure OLED black) | `#000000` (pure OLED black) | Video viewport & letterbox bars |
| `HUDPrimary` | `#FFFFFF` | `#FFFFFF` | Icons & timestamps over video |
| `HUDSecondary` | `white.opacity(0.75)` | `white.opacity(0.75)` | Remaining time, track subtitles on HUD |
| `BadgeSurface` | `Color(.tertiarySystemFill)` | `Color(.tertiarySystemFill)` | Verified resolution/HDR pills on Home cards |
| `Destructive` | `Color.red` (system semantic) | `Color.red` (system semantic) | Clear history / Remove from Recents |

## 3. Typography
- **Typeface**: System **SF Pro** (Latin) & system **SF Arabic** (automatically matched by iOS 26 when running in Arabic locale).
- **Dynamic Type**: Every text element uses semantic SwiftUI text styles (`.largeTitle`, `.title2`, `.headline`, `.subheadline`, `.body`, `.callout`, `.caption`, `.caption2`) and scales gracefully up to Accessibility XXL (`AX5`). No fixed pixel heights that clip enlarged text.
- **Tabular Numerals**: Apply `.monospacedDigit()` to all durations, elapsed/remaining timestamps, speed labels (`1.25×`), and subtitle delay readouts (`+0.25s`) so digits never jitter during playback.
- **Contrast**: Body text `>= 4.5:1`, large display text and active UI iconography `>= 3:1` in Light, Dark, and Increase Contrast modes.

## 4. Layout, Spacing & Shapes
- **Grid Scale**: 4 pt base (`4`, `8`, `12`, `16`, `20`, `24`, `32`).
- **Minimum Touch Target**: `44 × 44 pt` for all interactive controls; `56 × 56 pt` for primary centre Play/Pause; `48 × 48 pt` for `-10s` / `+10s`.
- **Corner Radii**:
  - Home 16:9 thumbnail cards: `14 pt` continuous rounded rectangle (`.rect(cornerRadius: 14, style: .continuous)`).
  - HUD floating capsules & icon buttons: `.capsule` and `.circle`.
  - Bottom scrubber bar container: `.rect(cornerRadius: 24, style: .continuous)` or `.capsule` depending on width/orientation.
  - Aspect/status HUD pills: `.capsule`.
- **Safe Areas**: Always respect top Dynamic Island/notch, bottom home indicator, and landscape left/right safe areas on iPhone 13 and iPad multitasking sizes.
- **Responsive Home Layout**:
  - iPhone Portrait: Single-column or 2-column clean adaptive grid with generous 16:9 thumbnails.
  - iPhone Landscape / iPad: Adaptive `LazyVGrid` (`GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 16)`) maintaining 60 fps scroll performance.

## 5. Player HUD Architecture
The floating player overlay forms one unified Liquid Glass control system over `#000000` canvas:
- **Auto-hide**: Dismisses smoothly after `3.0` seconds of inactivity while playing; remains visible when paused, scrubbing, or when a menu/sheet is open. Single tap toggles visibility immediately.
- **Top Bar** (`GlassEffectContainer(spacing: 12)`):
  - Leading: Back (`chevron.backward`) circular glass button + clean title label (truncated smartly, never overlapping trailing controls).
  - Trailing: Audio & Subtitles (`captions.bubble`) glass button + More (`ellipsis`) glass menu button.
- **Centre Transport Cluster** (`GlassEffectContainer(spacing: 24)`):
  - `-10s` (`gobackward.10`), Play/Pause (`play.fill` / `pause.fill`), `+10s` (`goforward.10`), plus Previous/Next (`backward.end.fill` / `forward.end.fill`) only when a multi-item playlist is active.
- **Bottom Control Capsule** (`GlassEffectContainer(spacing: 12)`):
  - Row 1: Current time (`.monospacedDigit()`), precision scrubber with expanded touch hitbox and drag time preview bubble, remaining time (`-MM:SS`).
  - Row 2: Compact icon/pill actions: Speed (`1.0×`), Aspect (`aspectratio`), Picture in Picture (`pip.enter`, hidden if active engine lacks genuine PiP), AirPlay (`AVRoutePickerView`, hidden if active engine lacks genuine AirPlay), Lock (`lock.open` / `lock`), Rotate (`rectangle.landscape.rotate` / `rectangle.portrait.rotate`).
- **Track & Playback Sheet**: One native `.sheet` with `.presentationDetents([.medium, .large])` and exactly 4 clean sections: **Audio**, **Subtitles** (Off/On, embedded/external tracks, Add External Subtitle, Delay `-`/`+`, Size S/M/L, Background On/Off), **Chapters**, and **Speed** (`0.25×`–`3.0×`).

## 6. Motion & Haptics
- **Springs**: `.spring(response: 0.32, dampingFraction: 0.86)` for HUD visibility and glass morphing; `.snappy(duration: 0.2)` for quick pill feedback.
- **Reduce Motion**: When `accessibilityReduceMotion` is enabled, replace slides/morphs with clean cross-fades (`opacity`) and disable non-essential bounce.
- **Haptics** (subtle, `UIImpactFeedbackGenerator` / `UISelectionFeedbackGenerator`): Light tap on play/pause, `-10s`/`+10s`, lock toggle, speed detent, and chapter snap. No haptics during continuous scrubbing.
- **Gesture Conflict Resolution**:
  - Scrubber owns all drags inside its padded horizontal track.
  - Single tap (delayed only minimally or handled cleanly alongside double-tap zones) toggles HUD.
  - Left/right 35% zones handle double-tap `-10s`/`+10s` with cumulative indicator (`-20s`, `+30s`).
  - Long-press (`>= 0.35s`) engages temporary `2.0×` speed with top pill badge; releasing restores prior speed.
  - Drag gestures lock axis after `12 pt` threshold: horizontal = scrub preview (commit on release), vertical left half = screen brightness, vertical right half = system volume.
  - Two-finger pinch + pan zoom/pan video (`1.0×`–`3.0×`).
  - When HUD is **Locked**, all playback/scrub/seek/volume/brightness gestures are suppressed; tapping reveals only the floating Unlock pill.

## 7. Layered Liquid Glass App Icon
- **Visual Mark**: Original geometric cinema aperture + prism play monogram — never orange/coral, never borrowing Infuse geometry.
- **Layers (`AliPlay/Resources/AppIcon.icon`)**:
  1. **Background Fill**: Default deep cinema indigo-cobalt gradient (`display-p3:0.06,0.12,0.28,1.0`); Dark deep obsidian carbon (`display-p3:0.04,0.05,0.09,1.0`); Tinted/Mono `system-dark`.
  2. **Back Group — `ApertureRing.svg`**: Precision circular cinema aperture annulus (`evenodd` filled contour, zero strokes) in luminous translucent cyan-blue (`display-p3:0.20,0.72,0.98,1.0`), subtle glass blur & specular.
  3. **Mid Group — `PrismPlate.svg`**: Soft squircle glass lens plate providing depth refraction and subtle neutral shadow.
  4. **Front Group — `PlayMonogram.svg`**: Sculpted rounded Play triangle with subtle geometric aperture chevron in crisp high-luminance white (`display-p3:0.97,0.99,1.0,1.0`), guaranteeing `>= 45 L*` separation from the background so Default, Dark, Clear Light, Clear Dark, Tinted Light, and Tinted Dark remain razor-sharp.
- **Layered Sources**: Kept in `Design/AppIcon/` alongside `AliPlay/Resources/AppIcon.icon/`.

## 8. Accessibility & Localization Checklist
- **Languages**: Full English (`en`) and Arabic (`ar`) via `Localizable.xcstrings`. Zero hard-coded user-facing strings.
- **RTL**: Arabic mirrors layouts, navigation chevrons, and directional icons naturally (`flipsForRightToLeftLayoutDirection`), while time progression and playback scrubbers follow Apple media player conventions cleanly.
- **System Preferences**: Honor `accessibilityReduceTransparency`, `colorSchemeContrast == .increased`, `accessibilityReduceMotion`, `legibilityWeight == .bold`, `dynamicTypeSize`, Light/Dark modes, and complete VoiceOver `accessibilityLabel` / `accessibilityValue` / `accessibilityHint` coverage.
- **Audited States**: Loading, empty, error (with Retry), success, disabled, permission/stale-bookmark, and iCloud downloading states.
