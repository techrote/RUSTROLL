# Optional one-wheel precision drive

Admitted main 347ff3f1c4fdffcd2e06d4cd02eaa1c328fe3c66.

Hold T with ordinary movement for slower native contact travel. Same tyre and torque pair; no direct position/velocity override, no new progression rules. No change to default W, regular overdrive H or tripod. On actual support T has priority over H; brake, slide request, pivot, hop charge/release and loss of support disable T. HUD adds engaged "precision" and the held control.

Native Godot 4.8 / Rapier3D 0.36.2 isolated headless DevRig, actual ordinary keyboard controls: 12/12.
Matched initial 150 ticks: unmodified default peak 2.84257 m/s, travel 3.84361m; held T peak 1.47458m/s, travel 2.22077m, 150/150 active. H+T, brake, slide, charge and 40 native airborne ticks verify precedence. After explicit start reset ordinary held W+T and only A/D steering (no pulse brake, no manual adapter, no teleport through course) crossed actual yard entry/rest/summit/west-entry/west-exit, banked 46 once in 4619 physics ticks, 4619/4619 precision engagement, max y3.87668m, peak3.82194m/s. The mode is deliberately slower and not a world speed clamp. Release clears optional state. Native headless motion, no visual or human play claim; reverse not separately characterized. No change to prior portable evaluator.
