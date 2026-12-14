---
name: "TERMINUX"
description: "High-precision dark-mode CRT phosphor terminal and Windows Task Manager-inspired Android system monitor design system."
---

## Overview

TERMINUX is a professional Android system task manager and performance monitor built for power users, kernel tinkerers, and mobile engineers. It fuses the structured, information-dense clarity of Windows Task Manager with a clean, modern CRT phosphor terminal aesthetic. Every surface is engineered for high legibility, zero-fluff data transparency, and crisp tabular alignment.

## Colors

The palette is anchored in a near-black green-tinted canvas (`#0A0E0C`) with tonal surface steps (`#111714` and `#18201C`) separated by crisp 1px borders (`#1F2A24`). Each hardware telemetry channel has a fixed, immutable semantic color:

- **Primary (CPU / System):** Phosphor green (`#39FF88`) for active terminal prompts, CPU metrics, and live status.
- **Secondary (Memory):** Cyan (`#22D3EE`) for RAM usage, ZRAM/swap, and memory heatmaps.
- **Warning (Thermal / Shizuku):** Amber (`#FFB020`) for elevated thermal states and Shizuku-gated capabilities.
- **Error (Critical):** Red (`#FF4D5E`) for critical thermal thresholds and high-load alerts.
- **Purple (FPS / Display):** Violet (`#A78BFA`) for frame rate, display refresh, and experimental metrics.
- **Network:** Blue (`#60A5FA`) for upload/download throughput.

```yaml
colors:
  background: "#0A0E0C"
  surface: "#111714"
  surface-elevated: "#18201C"
  surface-tint: "#14221B"
  border: "#1F2A24"
  border-subtle: "#16201B"
  primary: "#39FF88"
  on-primary: "#00210B"
  primary-dim: "#2BA862"
  secondary: "#22D3EE"
  on-secondary: "#00242A"
  warning: "#FFB020"
  on-warning: "#241A00"
  error: "#FF4D5E"
  on-error: "#2A0005"
  purple: "#A78BFA"
  on-purple: "#1E1042"
  network: "#60A5FA"
  on-network: "#0A1E3A"
  on-surface: "#E2ECE6"
  on-surface-muted: "#83968B"
  on-surface-dim: "#758A7E"
  cyan-tint: "#0E252A"
  cyan-tint-mid: "#12363E"
  cyan-tint-high: "#164A56"
```

## Typography

All telemetry numbers, headers, labels, badges, and table cells use **JetBrains Mono** with `tabular-nums` so live figures align vertically without jitter. **Inter** is reserved strictly for longer explanatory helper text and permission notes.

Icons use crisp, thin-line inline SVGs (Lucide style, `stroke-width="1.5"`). Do not load or use Material Symbols.

```yaml
typography:
  display-lg:
    fontFamily: "JetBrains Mono"
    fontSize: 36px
    fontWeight: 700
    lineHeight: 42px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "JetBrains Mono"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 34px
    letterSpacing: -0.25px
  mono-stat:
    fontFamily: "JetBrains Mono"
    fontSize: 26px
    fontWeight: 700
    lineHeight: 30px
    letterSpacing: -0.25px
  headline-lg:
    fontFamily: "JetBrains Mono"
    fontSize: 22px
    fontWeight: 700
    lineHeight: 28px
    letterSpacing: -0.25px
  headline-md:
    fontFamily: "JetBrains Mono"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: 0px
  title-md:
    fontFamily: "JetBrains Mono"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0px
  title-sm:
    fontFamily: "JetBrains Mono"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0.2px
  label-lg:
    fontFamily: "JetBrains Mono"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0.2px
  label-md:
    fontFamily: "JetBrains Mono"
    fontSize: 11px
    fontWeight: 500
    lineHeight: 14px
    letterSpacing: 0.3px
  label-sm:
    fontFamily: "JetBrains Mono"
    fontSize: 10px
    fontWeight: 500
    lineHeight: 12px
    letterSpacing: 0.4px
  body-md:
    fontFamily: "Inter"
    fontSize: 13px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  body-sm:
    fontFamily: "Inter"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 18px
    letterSpacing: 0px
```

## Layout & Spacing

Designed for a `412x915` Android phone viewport using a dense, breathable 4px base grid. Page gutters stay at `16px` (`page-margin`), card internal padding uses `12px` (`gutter-md`), and sibling elements use `8px` (`gutter-sm`) or `12px` (`gutter-md`) gaps.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 12px
  gutter-lg: 16px
  gutter-xl: 24px
  page-margin: 16px
```

## Elevation & Depth

Hierarchy is established through tonal surface steps (`#0A0E0C` canvas → `#111714` surface cards → `#18201C` elevated panels) paired with crisp `1px solid #1F2A24` borders. Hero metric cards may include a subtle 3% opacity horizontal scanline overlay. Heavy drop shadows and decorative neon glow blobs are avoided; only active primary switches or launch CTAs carry a restrained phosphor border/glow.

## Shapes

Sharp, technical corners (`6px` default radius) give cards, buttons, and inputs a precision instrument feel. Status badges use `4px` (`sm`) radius.

```yaml
rounded:
  sm: 4px
  DEFAULT: 6px
  md: 6px
  lg: 8px
  full: 9999px
```

## Motion & Micro-interaction

Interactions are immediate and mechanical. Toggle switches and tab selections settle in `100ms`, bottom sheets slide in over `200ms`, and the decorative terminal block cursor (`▌`) blinks at a steady `1000ms` step interval on screen headers only.

```yaml
motion:
  state-change:
    duration: 100ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 200ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  cursor-blink:
    duration: 1000ms
    delay: 0ms
    timingFunction: steps(2, start)
```

## Voice & Content Strategy

- **Tone:** Terse, factual, transparent, and technical. Never use marketing fluff or fabricated metrics.
- **Prompts & Headers:** Top headers use a dim green terminal prompt (`root@terminux:~$ <route>`) above the uppercase/title-case monospace screen title.
- **Data Transparency:** Unavailable metrics always display `--` paired with `[N/A]` or `[SHIZUKU]` and an interactive `why?` info affordance.
- **Status Badges:** Bracketed monospace badges: `[LIVE]` (green outline), `[SHIZUKU]` (amber outline + lock icon), `[N/A]` (grey outline), `[EXPERIMENTAL]` (purple outline), `[ESTIMATED]` (grey dashed outline).

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Badge** → `@components/badge.html` — `badge-numeric`, `badge-dot`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Tabs** → `@components/tabs.html` — `tabs-horizontal`, `tabs-with-icon`
- **Toggle** → `@components/toggle.html` — `toggle-standard`, `toggle-label`, `toggle-description`
