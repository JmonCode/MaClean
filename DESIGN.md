# MaClean Pixel Console Design System

## 0. Research Log

- Embedded refs: shortlisted Apple, Notion, Linear -> picked Minimalist + Apple because this is a safety-critical macOS utility that should feel native and quiet.
- Lazyweb: 2 desktop queries, 2 screens viewed (CCleaner and Apple Support) -> took the clear top-level status, sparse blue actions, icon-led categories, and generous neutral spacing; no pixels or assets copied.
- Imagen drafts: `exec-18e49dc3-f0d2-4d84-8ece-b6c0b70cad6b.png`, `exec-2942071f-aa21-4690-adf9-8d3517a2327f.png` -> picked the second draft's single-window summary plus three review columns as the reference contract.
- Direction: a quiet maintenance desk. The signature is one large reclaimable-space number above three equally weighted, reviewable cleanup lanes.
- User reference (2026-08-11): `.omo/reference/pixel-ui.png` -> extracted the dark console shell, cyan game field, layered HUD windows, chunky borders, pixel scenery, and colored status rails. Mario characters, logo, copy, and franchise-specific assets are explicitly excluded.
- Mascot refresh (2026-08-12): the supplied pastel pixel portrait informed color density and cheerful tone only. `App/Assets/MaCleanMascot.png` is an original mint-and-lavender cleaning adventurer with cyan safety goggles and a red brush; no character, pose, signature, logo, or franchise asset is copied.

## 1. Atmosphere & Identity

MaClean feels like a cheerful 16-bit platform maintenance game running inside a compact retro console. The signature is three floating utility HUD windows contained by a deep-indigo stepped frame, with broad pastel pixel hills visible only in the shell gaps. Playfulness never obscures risk: every cleanup item remains manually selected and destructive execution still requires a native confirmation sheet.

The brand mark is the original cleaning-adventurer portrait. It appears as the macOS app icon and beside the top HUD title; it never replaces semantic control icons.

## 2. Color

All custom colors live in `PixelTheme`; views never define local color values.

| Role | Token | Value | Usage |
|---|---|---|---|
| Console | `ink` | `#15154B` | Outer shell, strongest borders |
| Console light | `violet` | `#494FA6` | Raised frame and title bars |
| Sky | `sky` | `#42C9EE` | Main game field |
| Sky light | `skyLight` | `#9BEAFA` | Clouds and selected row tint |
| Pastel hill | `lavender` | `#B68AF2` | Distant stepped scenery |
| Pastel field | `mint` | `#86D8AF` | Near scenery and mascot harmony |
| Panel | `paper` | `#F4FBFF` | HUD body |
| Panel shadow | `shadow` | `#202765` | Pixel-offset elevation |
| Action | `blue` | `#2675D8` | Active controls and rails |
| Primary action | `yellow` | `#FFD33D` | Main cleanup action |
| Success | `green` | `#4FD05D` | Safe status and selected indicator |
| Warning | `orange` | `#FF9F2E` | Caution only |
| Error | `red` | `#EF4A4A` | Error/destructive semantics |
| Text | `text` | `#17234C` | Content on light panels |

## 3. Typography

- HUD: system monospaced for English plaques, section labels, and numbers. Korean body text uses the system default face to avoid compressed fallback metrics.
- Display: 36 pt black monospaced; HUD title: 14 pt heavy monospaced; Korean body: 12-13 pt semibold; caption: 10-11 pt medium.
- Labels use short uppercase-style rhythm without forcing Korean into Latin capitalization.
- Byte counts always use monospaced digits.

## 4. Spacing & Layout

- Base pixel unit: 4 pt. Tokens: 4, 8, 12, 16, 20, 24, and 32 pt.
- Window minimum: 720 x 620 pt; preferred: 1180 x 760 pt.
- Shell: 12 pt indigo console frame, 4 pt cyan inner rail, and an 18 pt game-field inset.
- Game field: vertical stack with compact score HUD, three equal floating panels, and a bottom action bar over a pixel landscape.
- Above 960 pt the three review panels remain side by side. At 960 pt and below, a keyboard-reachable category switch shows one full-width panel at a time rather than compressing rows.

## 5. Components

### Brand Mark
- Structure: square crisp pixel-art portrait with mint-and-lavender hair, cyan safety goggles, a gold star clip, red cleaning brush, indigo tile, and cyan rail.
- Usage: 32 pt mascot beside `MACLEAN QUEST`; the macOS `.icns` uses the same portrait at Finder/Dock sizes.
- Accessibility: the in-app mark is decorative because the adjacent title names the product.

### Menu Bar Item
- Structure: the same pixel mascot rendered at the native 18 pt menu-bar size; it remains visible whenever MaClean is running.
- Menu: explicit running-state text plus a standard quit command. The main window and Dock behavior remain unchanged.
- Accessibility: the status item is labeled `MaClean`; menu commands use native button semantics.

### Summary Band
- Structure: pixel title plaque, selected-space score, live system CPU and RAM rails, scan status, rescan button.
- System rails: CPU shows current whole-system load against 100%; RAM shows currently used physical RAM against total physical RAM. Both refresh every two seconds and keep the existing 16 pt pixel track.
- States: scanning disables rescan and shows progress; ready shows the current total; error appears inline.
- Accessibility: score, CPU, memory, and state have explicit labels and values; button is keyboard reachable.

### System Meter
- Structure: short monospaced label, bordered pixel rail, and right-aligned current/total value.
- Variants: CPU uses blue and memory uses green; color is supplemental because every value is also written as text.
- Interaction: a labeled `상세` button beside the RAM rail is the keyboard-reachable entry point to the `RAM 현황` HUD.
- Accessibility: each rail is one element announcing the metric name and current/total value.

### RAM HUD
- Structure: a native sheet inside a pixel HUD frame with one total usage rail, one reconciliation panel, and a descending list of regular apps by resident memory. The reconciliation panel shows `일반 앱 + 백그라운드·캐시(추정) + 시스템 고정 + 압축 = 사용 중`; available memory remains beside the total rail instead of competing as another card.
- Accounting: `일반 앱` is the visible app-list RSS sum capped at active memory. `백그라운드·캐시` is the remaining active memory, so the four used-memory rows reconcile to the system total. The app-list header separately exposes the uncapped RSS sum. Copy explicitly says the background/cache value is an estimate because macOS does not expose Activity Monitor's private categorization API.
- Cleanup guidance: each breakdown row states the safe action boundary. Regular-app memory can be reduced from the main screen's `프로세스 정리` panel; background/file-cache, wired, and compressed memory are reclaimed or managed by macOS and never receive a fake purge action. The copy distinguishes RAM file cache from the on-disk files handled by the main screen's `앱 캐시 정리` action.
- Semantics: high used memory alone is not described as a fault. This HUD is read-only diagnosis: it explains macOS memory composition and ranks regular apps by resident memory.
- Action: there is no checkbox or termination action in the Memory HUD. App termination exists only in the main screen's `프로세스 정리` panel, preventing two controls with the same consequence. The app never invokes `purge`, elevates privileges, or claims that system caches can be safely forced empty.
- Refresh: system composition and app memory update every two seconds.
- Accessibility: every memory component and app row has a text label and byte value; the sheet exposes only native close semantics because it performs no cleanup action.

### Review Panel
- Structure: raised blue HUD title bar, light body, scrollable rows, and compact count footer.
- Variants: `정크 정리`, `프로세스 정리`, `앱 삭제`. Each panel owns its selection count, confirmation, and execution button; there is no shared destructive action across categories.
- Compact layout: the same panel instance is selected through a native segmented category switch; switching categories never clears selections.
- States: loading, populated, empty, permission error. A protected-folder scan explains that Full Disk Access may be required and exposes the existing keyboard-reachable `권한 설정 열기` action in the summary band. Small warning and settings copy uses the high-contrast `text`/`ink` tokens; the warning icon and context carry supplemental semantics.
- Accessibility: native toggles expose selection; app icons are decorative; rows keep a 32 pt minimum hit height.

### Review Row
- Structure: semantic Toggle rendered as a 16 pt pixel checkbox, icon tile, name, detail, trailing size. Running and installed apps use their real macOS bundle icon; junk uses the existing semantic system symbol.
- Running apps: the `프로세스 정리` list, current CPU usage, and resident memory refresh every two seconds; the internal PID is never presented to the user. Its panel action only requests process termination and warns about unsaved work. The labeled trailing `캐시` value is the latest measured size of the exact recreatable files targeted by `앱 캐시 정리`; it is recalculated after cleanup and does not include the app bundle or user data. The compact button requests app termination, then moves only exact app-name/bundle-ID matches and a validated vendor match in the user's `Caches` folder to Trash. It preserves `Logs`, `HTTPStorages`, `WebKit`, `Saved Application State`, Application Support, Containers, Preferences, Cookies, and Application Scripts so login, website data, settings, and user data remain intact.
- Installed apps: the labeled trailing `저장` value includes the recursive `.app` bundle and safely identifiable related user-library files; the total contributes to reclaimable-space totals when selected.
- States: selected/unselected, enabled/disabled. Installed apps are unselected by default.
- Motion: none beyond native control feedback.

### Category Actions
- Structure: each review panel has its own pixel button: orange `정크 삭제`, yellow `프로세스 종료`, and red `앱 삭제`. No global cleanup button mixes these outcomes.
- States: each button is disabled with no selection in that panel or while working; a category-specific confirmation appears before execution.
- Accessibility: every confirmation names the action and consequence. Junk files are deleted immediately, processes are only asked to terminate, and apps plus identified related files move to Trash.
- App deletion: moves the `.app` bundle plus exact bundle-ID/app-name matches from user `Application Support`, `Caches`, `Containers`, `HTTPStorages`, `WebKit`, `Saved Application State`, `Preferences`, `Cookies`, `Logs`, and `Application Scripts` to Trash. Similar names, group containers, shared vendor folders, and system-wide `/Library` files are excluded.

### Pixel Scenery
- Structure: code-native broad lavender/mint hills and one restrained two-color ground rail visible only behind the content stack. There is no dedicated scenery strip between the summary and panels.
- Purpose: reference fidelity and atmosphere only; never interactive and hidden from accessibility.

## 6. Motion & Interaction

- Buttons move down 2 pt only while pressed; this communicates physical activation.
- The RAM rail opens the RAM HUD; no decorative transition is added.
- Scanning uses an indeterminate progress indicator.
- Selection updates totals immediately.
- No looping or decorative animation. Reduced Motion users receive the same static scenery.

## 7. Depth & Surface

- Strategy: stepped pixel depth.
- Console shell: indigo base + violet inset + cyan 4 pt rail.
- HUD window: 3 pt ink border + 4 pt hard shadow offset; title bars are separate raised layers.
- No blur or glass. Gradients are limited to the outer console material, never content panels.

## 8. Accessibility Constraints & Accepted Debt

### Constraints

- Target: WCAG 2.2 AA-equivalent contrast; light-panel text uses dark navy and yellow actions use dark navy.
- Full keyboard reachability and visible native focus rings.
- Icons never carry meaning without adjacent text.
- Destructive actions require confirmation and are not preselected.
- Long names truncate in the middle; totals use monospaced digits.
- Pixel scenery is accessibility-hidden and never competes with text contrast.

### Accepted Debt

| Item | Location | Why accepted | Owner / Exit |
|---|---|---|---|
| Shared/vendor and system-wide leftovers are excluded | Installed apps | Inferring ownership from partial names can delete another app's data; `/Library` may require elevated privileges | Add signed per-app manifests only when broader cleanup is explicitly requested |
