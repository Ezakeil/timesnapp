# Master Technical Specification: Anti-Fraud Timestamp Camera App

## Role & Objective
You are an expert senior mobile developer specializing in high-performance Flutter/Dart development, native platform integrations (Kotlin/Swift), and real-time graphics rendering. 

Your objective is to build a secure, production-ready, tamper-resistant timestamp camera application. The app must match a modern, high-end "iOS 2026" visual aesthetic featuring a glassmorphism (glassy) UI layout. 

CRITICAL REQUIREMENT: The captured photo/video output must be a 1:1 pixel-perfect match to the live camera preview, including all burned-in overlays, positioning, and scale.

---

## 1. Core Technical Architecture & Tamper-Proof Sync

### Online Mode (True Internet Time)
- **Protocol:** On app launch and resume, bypass the local device clock and fetch network time via NTP (`pool.ntp.org`) using a robust fallback strategy if the primary pool is slow.
- **Time Zone Engine:** Utilize GPS coordinates to determine the local time zone, applying True Internet Time adjusted to the local region (e.g., UK Time / BST), completely isolated from manual device clock overrides.
- **State:** Maintain a highly accurate internal clock ticker by calculating the offset between the system uptime (`stopwatch` or monotonic clock) and the verified NTP time.

### Offline Fallback Mode
- **Detection:** Automatically fallback if network requests fail or no cellular/Wi-Fi connection is present.
- **Visual State Switch:** 
  - **Online Tag:** `• Live generated` (accompanied by a pulsing green status dot).
  - **Offline Tag:** `• Offline taken` (accompanied by an alternate amber/neutral status indicator).

---

## 2. UI/UX Design & Layout (iOS 2026 Glassy Aesthetic)

### Visual Style
- **Theme:** Dark mode primary with a sleek, ultra-modern iOS 2026 glassmorphic appearance.
- **Materials:** Use backdrop filters with blur (`BackdropFilter`), subtle white borders ($1\text{px}$ width with $10\%$ opacity), and gradient masks to create a premium translucent glass effect on all control panels.

### Viewport Layout
- **Top Bar (Glass Panel):**
  - Flash Toggle (Auto/On/Off).
  - Camera Flip Button (Front/Rear switching).
  - Expandable menu chevron for advanced toggles.
- **Main Camera Viewport:** A fluid, $60\text{fps}$ native-feeling camera preview.
- **Bottom Control Hub (Floating Glass Dock):**
  - **Bottom Left:** Phone System Gallery Thumbnail preview (links directly to the native OS Camera Roll).
  - **Center:** Premium Native Shutter Button with responsive haptic feedback.
  - **Bottom Right:** Minimalist clock-styled Settings Gear icon.
- **Zoom Multipliers:** Floating quick-tap pills directly above the shutter panel (`0.5x`, `1.0x`, `4.0x`, `8.0x`).
- **Ad Unit Placement:** A dedicated, native-looking Banner Ad placeholder (configured for Google AdMob) anchored at the absolute bottom of the screen, sitting perfectly underneath the main control dock.

---

## 3. Real-Time Media Overlays & WYSIWYG Rendering

The following overlays must be rendered live on the preview screen and burned permanently into the final media output file at identical ratios.

### Layout Coordinates (Landscape Optimization Support)
- **Top-Left Corner Overlay:**
  - Status block indicating network state: `• Live generated` OR `• Offline taken`.
- **Top-Right Corner Data Block:**
  - Stacked text block displaying:
    - `Date` (Format adjustable via settings).
    - `True Time` (Live updating down to the second).
    - `Reverse-Geocoded Location` (Dynamic string layout: `Street Name, Town/City, Postcode, Country`).
- **Branding Watermark:**
  - A clean, distinct, professional app logo icon embedded fixed in a corner, optimized so it doesn't obstruct core data.

### Video Recording Engine Mechanics
- **Resolution Scaling:** The overlay canvas text, padding, and fonts must scale proportionally based on target output resolutions (e.g., scaling smoothly whether recording in $1080\text{p}$ or $4\text{K}$).
- **Dynamic Clock Burn:** While recording video, the timestamp must write directly to the video frames as a live, continuously ticking clock, matching the exact elapsed time of the true world clock.

### Precise WYSIWYG Capturing Pipeline
- To ensure the preview matches the output exactly, do not use basic screenshots. Implement an image processing pipeline (e.g., using native camera image streams, Canvas drawing, or a processing library like `image` processing in Dart, or native platform wrappers) that encodes the graphics vector layers directly onto the output image/video matrix before writing to disk.

---

## 4. Settings Panel (Minimalist Blur Overlay)

A clean, slide-up or fade-in translucent menu containing only these high-priority options:
- **Time Configuration:** Toggle switch for 12-hour (AM/PM) vs 24-hour display format, along with regional date styles (DD/MM/YYYY vs MM/DD/YYYY).
- **Text Readability Enhancements:** Sliders/toggles for adjusting text block font color (White/Black) and the contrast opacity background behind the overlay text blocks (ranging from completely transparent to a protective semi-opaque dark glass).

---

## 5. System Gallery Integration & Lightweight Editor

- **Gallery Handshake:** Tapping the bottom-left thumbnail reads the latest asset from the device's native photo library and opens the native system viewer or system share sheet.
- **Lightweight Verification Editor:** If a media item captured by this app is inspected internally, provide a streamlined editing interface strictly limited to:
  - Free crop & fixed aspect ratio adjustments.
  - Standard horizon rotation and leveling adjustments.
  - *Strict Rule:* Do not add any filter, sticker, drawing brush, or custom text entry field tools. The integrity of the original timestamped image matrix must remain uncompromised.

---

## Implementation Execution Strategy

Please build this application incrementally following clean architecture principles:
1. **Step 1:** Initialize the core project configuration, dependencies (`camera`, `geocoding`, `location`, `ntp`, etc.), and set up the folder structure (domain, data, presentation).
2. **Step 2:** Implement the robust True Time NTP syncing engine along with the location/reverse-geocoding service.
3. **Step 3:** Design the premium iOS 2026 glassmorphic layout and UI controls.
4. **Step 4:** Build the unified camera capture pipeline ensuring the preview canvas matches the output file perfectly.
5. **Step 5:** Wire up the settings, gallery handshake, and the restrictive editing suite.

Let's begin with Step 1. Please generate the initial structural plan and foundational files.