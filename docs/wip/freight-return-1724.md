# Reversible earned freight shortcut

Base ffcc9998a7f0c6caf02647883ab5b1b6db918304.

The already-purchased freight shuttle now accepts F while physically aboard and stopped at the upper dock, allowing a direct unscored lower-dock return without a reset or compulsory timed descent. Different status text identifies live passenger travel versus the existing automatic empty return. No new charge, unlock, score, progression or actor-control path. The same native moving collidable platform carries both directions.

Focused native Godot 4.8 + Rapier3D 0.36.2 headless DevRig: 14/14. A validated previously-paid save fixture, not a newly earned descent claim, is loaded. Actual ordinary drive boards lower dock, native contact ascent 717/717 ticks, explicit upper F initiates return, 717/717 native contact ticks on return. Wheel position (17.53989,3.869697,-48.98127) to (17.5399,.721621,-4.974666); upright and grounded on ordinary lower-dock exit. Remote, key echo and moving-trip requests rejected. Zero bank events, exact prior save bytes unchanged. Empty automatic return path retained unchanged apart from passenger-state flag reset; not re-run as an unrelated route. No rendered/human play claim.
