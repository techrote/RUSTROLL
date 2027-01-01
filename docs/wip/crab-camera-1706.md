# Triwheel laboratory orbit camera

Base 794afd893d124d64711f03f3337023af07fef974.

The original fixed chase remains the starting and reset view. RMB drag orbits, mousewheel adjusts bounded distance, F restores the original exact offset. Focus loss cancels drag. Movement remains body-relative, and the camera is entirely presentation-only; no new physics, input remapping, game progress or actor transforms.

Native isolated Godot 4.8 stable + Rapier3D 0.36.2 on DevRig, CPU-only headless, tests/crab_camera_test.gd: 14/14.
Actual original canted native wheel fixture moved (-0.173676, 0.07129, 2.192323) metres, wheel contact verified; orbit tracked actual actor at zero offset error and view dot 1.0. F restored stock offset while preserving native demanded rates (-9,9,0). Negative: mouse movement without RMB or after release has no effect; focus loss clears drag, orbit elevation and zoom are bounded. No framebuffer or human playtest claim.
