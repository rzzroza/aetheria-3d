# Generated texture drop-in

`Textures` (godot/scripts/textures.gd) loads these PNGs when present and
otherwise paints a procedural HD fallback in code (512x512, seamless
tileable multi-octave noise), so replacing any file here needs no code
change:

- `terrain_grass.png` - terrain ground albedo
- `bark.png` - tree trunks
- `rock.png` - stone props
- `leaves.png` - tree canopies and bushes
- `ui_panel.png` - craft panel background

Keep them seamless/tileable, at least 512 px per side. After adding a file,
run `godot --headless --import` so Godot imports it.
