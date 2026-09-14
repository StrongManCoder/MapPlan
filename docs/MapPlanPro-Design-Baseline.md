# MapPlanPro Design Baseline

## Product Direction

MapPlanPro is a professional driving route-planning tool. The map is the primary
workspace, while panels and actions help the user complete one route-planning
task quickly.

The visual direction is calm, precise, and operational:

- Keep the map visually dominant.
- Use color to communicate meaning, not decoration.
- Keep one clear primary action per state.
- Prefer native UIKit controls and SF Symbols.
- Preserve safe areas and 44pt minimum touch targets.

## Home Screen Hierarchy

1. Map and route overlays
2. Origin and destination search
3. Route status and summary
4. Start planning and AMap navigation
5. Avoidance points and clear actions
6. Location, camera, and settings utilities

The primary action row is 52pt high. Secondary actions remain at least 44pt
high for accessibility, but use a quieter surface, smaller type, and neutral
color.

## Semantic Colors

| Token | Light | Dark | Meaning |
| --- | --- | --- | --- |
| Brand | `#1C4FD1` | `#61A6FF` | Route planning and primary action |
| Navigation | `#0D6B63` | `#21948A` | Open external navigation |
| Warning | `#B85C05` | `#FFB83D` | Cameras and route warnings |
| Route alternate | `#59677F` | `#ABB8CC` | Unselected route |
| Panel | White | Dark neutral | Floating map surface |

Start, destination, camera, and avoidance overlays continue to use distinct
system colors and labels so color is not the only state indicator.
Camera annotations use a custom `MAAnnotationView` with a themed warning color
and camera symbol because `MAPinAnnotationView` only supports red, green, and
purple pins.

## Spacing and Shape

- 8pt spacing rhythm.
- 14pt panel padding.
- 16pt floating panel radius.
- 10pt input and button radius.
- 44pt minimum interactive target.
- 52pt primary action height.
- Subtle shadow only for map overlays.

## Interaction

- Pressed feedback uses opacity and never changes layout bounds.
- Async route planning disables repeated submission and shows progress.
- Search results stay attached to the active field.
- The bottom panel reserves the safe-area inset.
- Dynamic Type and light/dark mode use system text styles and semantic colors.
