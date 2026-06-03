# Calip — User guide

## Quick start

1. Launch `Calip.app` (or via `scripts/build_and_run.sh`).
2. A small **control pill** appears in the top-left of the screen. It contains the tool icons, a status readout, and a draggable measurement handle.
3. The overlay above every window is **always click-through** (XScope-style). Clicks pass through to apps underneath — you can use your Mac normally. The pill is the only interactive element of the overlay.
4. **Drag the pill's body** to move it. **Drag the bottom-right corner** to resize it.
5. **Drag the colored handle** on the right edge of the pill to take a measurement. The handle's color matches the active tool. The live measurement is drawn across the overlay.

## The control pill

A single floating window that combines everything you need:

| Region | What it does |
|---|---|
| Tool icons (left) | Click to switch between Ruler / Rectangle / Circle / Distance / Angle / Magnifier. |
| Status readout (middle) | Active tool name + live cursor X/Y in points and pixels. |
| Measurement handle (right) | A colored circle matching the active tool. Drag it to start a measurement. Release to commit. |
| Pill body | Drag anywhere else on the pill to move it. |
| Pill corner | Drag the bottom-right corner to resize. |

The pill's position and size are saved across launches. Press <kbd>⌃⌥⌘P</kbd> to hide/show it.

## Click-through

The main overlay panel is permanently click-through. You can:
- Click on menus, buttons, and windows in any app — they receive the click normally.
- Type in text fields, scroll, switch apps — all pass through to the app underneath.
- Switch to full-screen apps — the pill and overlay stay visible on top.

The pill is the only element that captures clicks (you need to click on it to switch tools or take a measurement).

## Tools

| Tool | How to use | Live readouts |
|---|---|---|
| **Smart** | *Just hover* — no clicks. Auto-detects the element under the cursor and measures it. Click to commit to history. | W × H of the element + gap to each neighbor (top/bottom/left/right) |
| **Ruler** | Drag the handle. <kbd>Shift</kbd> constrains to 15° increments. | Length, ΔX, ΔY, angle, rotation |
| **Rectangle** | Drag the handle. <kbd>Shift</kbd> constrains to a square. | W, H, area, perimeter, aspect, 4 corners |
| **Circle / Ellipse** | Drag the handle. | Radius, diameter, circumference, area, center |
| **Distance** | Drag the handle from A to B. | Distance, ΔX, ΔY, angle |
| **Angle** | Click point A, vertex, point B. | Interior, exterior, radians |
| **Magnifier** | Hover (no drag) for a live zoomed loupe of the pixels under the cursor. Press <kbd>G</kbd> to toggle the pixel grid, <kbd>C</kbd> to copy hex. Use the pill's +/− buttons to change zoom. | Zoom, hex + RGB color, X/Y |

## Keyboard shortcuts

| Chord | Action |
|---|---|
| <kbd>⌃⌥⌘P</kbd> | Show / hide the control pill |
| <kbd>⌃⌥⌘T</kbd> | Show / hide the overlay panel |
| <kbd>⌃⌥⌘R</kbd> | Activate Ruler (and show the pill) |
| <kbd>⌃⌥⌘2</kbd> | Rectangle |
| <kbd>⌃⌥⌘3</kbd> | Circle |
| <kbd>⌃⌥⌘4</kbd> | Distance |
| <kbd>⌃⌥⌘5</kbd> | Angle |
| <kbd>⌃⌥⌘M</kbd> | Magnifier |
| <kbd>⌘Z</kbd> / <kbd>⌘⇧Z</kbd> | Undo / Redo |
| <kbd>⌘⇧S</kbd> | Toggle edge snap |
| <kbd>⌘⇧P/D/S/J/C</kbd> | Export PNG / PDF / SVG / JSON / CSV |

## Snapping

Snap-to-edge is on by default. The engine combines:
- Other apps' window bounds (via the Accessibility API)
- Their child UI element frames (buttons, text fields, panels)
- Vision-detected rectangles in the captured frame
- Screen edges and corners

## Inspector & history

Live measurements and the full history are available from the menu bar app's
**Open Settings…** → Appearance tab. The inspector was removed from the
overlay in v0.2 to keep the overlay purely click-through; the pill's
status readout shows the current measurement while you're dragging.

## Export

Select a measurement in history, then use <kbd>⌘⇧P</kbd> / <kbd>⌘⇧D</kbd> /
<kbd>⌘⇧S</kbd> / <kbd>⌘⇧J</kbd> / <kbd>⌘⇧C</kbd> to export as PNG, PDF, SVG,
JSON, or CSV. Exports save to `~/Library/Application Support/Calip/Exports/`.
