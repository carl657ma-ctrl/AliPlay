# AliPlay

AliPlay is a fast, lightweight, privacy-first native iOS video player built with Swift, SwiftUI, and Apple's iOS 26 Liquid Glass design system.

## Status
Currently in staged development (Stage 1: App Shell, Liquid Glass Icon, Files Default-Handler Registration, and Verified Unsigned IPA CI Pipeline).

## What AliPlay Does
- Plays local video files directly **in place** from the iOS Files app (`Open With` / `Always Open With`) without copying files into the app container.
- Preserves original video and audio quality with zero transcoding, downscaling, or re-encoding.
- Registers as a viewer for 21+ video formats (`mkv`, `webm`, `avi`, `ts`, `m2ts`, `mts`, `wmv`, `flv`, `rmvb`, `ogv`, `divx`, `vob`, `mpg`, `mpeg`, `mxf`, `wtv`, `iso`, `mp4`, `m4v`, `mov`, `3gp`) and 7 subtitle formats (`srt`, `ass`, `ssa`, `vtt`, `sub`, `sup`, `idx`).
- Localized in English and Arabic (RTL).

## What AliPlay Does Not Do
- No accounts, sign-in, cloud storage, media servers, ads, analytics, or telemetry.
- No paid Apple Developer entitlements (free Apple ID / SideStore / LiveContainer compatible).

## Installing via SideStore or LiveContainer
1. Open the **Actions** tab in this repository and open the latest green **Build & Verify iOS IPA** run.
2. Download the **AliPlay-unsigned-ipa** artifact and unzip it to get `AliPlay-unsigned.ipa`.
3. Import `AliPlay-unsigned.ipa` into SideStore or LiveContainer to sign and install with your free Apple ID.
   - **SideStore free Apple ID limits**: AliPlay uses **1 app slot** and **1 App ID** (zero app extensions or paid entitlements). With a free Apple ID, SideStore allows up to 3 active signed apps (including SideStore itself) and requires refreshing every 7 days. LiveContainer avoids the 3-app active slot limit.

## Setting AliPlay as Default Player in iOS Files
iOS requires selecting your default app manually per file format:
1. Open **Files** and touch and hold a video file.
2. Tap **Get Info**.
3. Tap **Always Open With** → **AliPlay** → **Always Open [format] Files**.
4. Repeat for each format you use (`MKV`, `MP4`, `AVI`, `MOV`, `WebM`, etc.).
5. If Quick Look still opens the file, touch and hold it, tap **Open With**, and turn off **Preview with Quick Look**.

## Documentation
- [AGENTS.md](AGENTS.md) — Architecture, build commands, constraints, decisions, and promised-controls ledger.
- [PRODUCT.md](PRODUCT.md) — Product mission, user jobs, non-goals, and success criteria.
- [DESIGN.md](DESIGN.md) — iOS 26 Liquid Glass rules, tokens, typography, motion, and accessibility.
