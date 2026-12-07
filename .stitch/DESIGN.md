# Design System: TapBook

## 1. Visual Theme & Atmosphere
TapBook is a calm, high-craft Hong Kong personal finance and Apple Wallet auto-logging iOS app. The visual atmosphere is crisp, daylight-minimalist, and tactile — inspired by Swiss typographic precision and modern Apple Wallet card craft. Density is "Daily App Balanced" (5/10), giving financial numbers generous breathing room while keeping daily transactions effortless to scan at a glance. Every surface feels composed, restrained, and trustworthy — zero visual clutter, zero neon hype.

## 2. Color Palette & Roles
- **Canvas Alabaster** (`#F6F7F9`) — Primary app screen background surface
- **Crisp Paper** (`#FFFFFF`) — Elevated grouped list containers, modal sheets, and quick-tap pills
- **Soft Mist** (`#ECEFF4`) — Secondary pill backgrounds, search field fill, subtle inactive track fills
- **Obsidian Charcoal** (`#14161A`) — Primary ink for display totals, headings, merchant names, and amounts (pure `#000000` is strictly banned)
- **Slate Graphite** (`#646B78`) — Secondary ink for categories, account subtitles, timestamps, and inactive tab labels
- **Hairline Fog** (`rgba(20, 22, 26, 0.08)`) — Crisp 1px borders and internal list dividers
- **Harbour Cobalt** (`#1D4ED8`) — Single primary accent for active tabs, primary CTAs, auto-logged NFC indicators, and progress fills
- **Amber Pending** (`#D97706`) — Functional status only for pending `$0` amount pills ("待補金額") and near-budget threshold
- **Jade Healthy** (`#0F766E`) — Functional status only for confirmed auto-log indicators and healthy budget progress

## 3. Typography Rules
- **Display & UI Sans:** `Plus Jakarta Sans` paired with `PingFang HK` (SF Pro Display on iOS) — tight tracking (`-0.02em`) on page titles and monthly totals; hierarchy achieved through font weight (600/700 vs 400) and ink contrast rather than oversized text.
- **Numerical & Metadata Mono:** `JetBrains Mono` (SF Mono / `tabular-nums` on iOS) — strictly applied to all currency figures (`HK$24.40`, `TWD 650.00`), timestamps (`14:55`), and percentages so columns align vertically.
- **Body Scale:** Minimum `14px` body, `12px` captions, relaxed line height (`1.45`).
- **Banned Fonts:** `Inter`, generic serifs (`Times New Roman`, `Georgia`, `Garamond`), and decorative display scripts.

## 4. Component Stylings
- **Hero Spending Card:** Deep Cobalt editorial surface (`24px` continuous corner radius) with subtle tonal depth (no harsh neon glow), asymmetric left-aligned monthly HKD total, right-aligned auto-logged pill counter, and a slim `6px` rounded budget progress track below.
- **Quick-Tap Chips:** Horizontal scrollable pills (`14px` radius, `#FFFFFF` fill, `1px` Hairline Fog border) combining a soft-tinted circular icon, concise Cantonese/English label, and tabular amount.
- **Grouped Ledger Containers:** Single `#FFFFFF` container (`18px` radius) per day with crisp `1px` inset hairline dividers between rows — avoid stacking cards inside cards. Each row has a `40px` tinted squircle category icon (`12px` radius), merchant name + subtle contactless indicator, metadata line, and right-aligned tabular amount.
- **Buttons:** Tactile flat Cobalt primary buttons (`16px` radius, `48px` min tap height) with subtle scale/press feedback (`-1px` translate on active), zero outer neon glow. Floating add action (`56px` circle) anchored cleanly above the tab bar.
- **Inputs & Sheets:** Label clearly above input, large tabular currency input at top of modal sheet, clean grouped form rows, inline validation, keyboard dismiss toolbar.
- **Bottom Navigation Bar:** Translucent frosted iOS tab bar (`4` destinations: 總覽 / 統計 / 帳戶 / 設定) with crisp SF Symbols and Harbour Cobalt active tint.

## 5. Layout Principles
- **Mobile-First iOS Layout:** Strict single-column vertical flow (`390px` base viewport, `16px` horizontal screen gutters, `16px–20px` vertical section rhythm).
- **Clear Spatial Zones:** Zero overlapping text or stacked elements; every component sits cleanly inside its own spatial grid.
- **Touch Accessibility:** All interactive buttons, filter pills, and transaction rows enforce at least `44px` minimum touch target height.
- **No 3-Column Equal Feature Grids:** Use 2-column summary metric strips or horizontal scrollable rails instead.

## 6. Motion & Interaction
- **Spring Physics:** Native iOS spring feel (`stiffness: 100, damping: 20`) for filter transitions, modal sheets, and toast confirmations — no robotic linear easing.
- **Micro-Feedback:** Haptic tap confirmation and top-sliding capsule toast on 1-tap quick logging; smooth staggered fade-up reveal for daily transaction groups.
- **Performance:** Animate exclusively with `transform` and `opacity`.

## 7. Anti-Patterns (Banned)
- No emojis anywhere in the UI (use crisp SF Symbols / vector icons only).
- No `Inter` font and no pure black `#000000`.
- No AI purple/blue neon gradients or glowing drop shadows.
- No 3-column equal card grids or cluttered nested borders.
- No fabricated vanity metrics or AI marketing clichés ("Elevate", "Seamless", "Next-Gen").
- No overlapping text over photos or decorative filler arrows ("Swipe down").
