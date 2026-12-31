# First RUSTROLL robot lab

This is a source-built **Stage A in progress**, not an accepted Rapier game. The default Godot run refuses to simulate when the actual active server is not identified as Rapier. The current cloud has Godot 4.8 stable, but not the extension. The explicit reference-only mode exercises native Godot joints/contacts while isolating the missing-backend limitation.

## Pinned dependency candidate

* Godot 4.8 stable; observed cloud version `4.8.stable.official.6b1d9928d`.
* [Godot Rapier v0.36.2](https://github.com/appsinacup/godot-rapier-physics/releases/tag/v0.36.2), signed release commit `d65ee51`, official compatibility update for Godot 4.8.
* [Official 3D single-precision addon asset](https://github.com/appsinacup/godot-rapier-physics/releases/expanded_assets/v0.36.2): `godot-rapier-3d-single.zip`; published SHA-256 `7054d714ac13369d87b7826a59f2f4c705cb6078066dbf0758c4b3ad30cc5a42`.

Install only inside this project using the official [installation guide](https://godot.rapier.rs/docs/intro/); verify the archive checksum against the publisher, retain license/provenance and select only the relevant native files. The project selects Rapier3D and nonthreaded physics. Addon dependencies are not included in this source checkpoint. Do not redistribute the archive without its notices. Native editor and Windows export libraries differ; later verify both.

The active runtime diagnostic reports the configured engine, active PhysicsServer class, and registered extension-server class. Its acceptance is deliberately conservative: **configuration or extension class registration alone is not enough**. If a valid Rapier runtime reports a generic server class, investigate the supported server API plus official backend startup log and strengthen proof instead of relaxing the guard to configuration-only. No positive Rapier execution evidence yet.

## Launch

Open project.godot in a compatible Godot editor, or:
* `godot --path .` for the intended backend.
* `godot --path . -- --reference-only` only for clearly labeled native fallback experiments. It displays REFERENCE ONLY, not Rapier.
* `godot --headless --path . --script res://tests/physics_lab_test.gd` for actual backend acceptance once installed.
* `godot --headless --path . --fixed-fps 60 --script res://tests/physics_lab_test.gd -- --reference-only` for the small reference-native fixture.
* `godot --headless --path . --script res://tests/physics_lab_test.gd -- --expect-missing` checks a clean missing-extension environment; do not run this negative against a valid addon.

WASD/arrows drive/turn; Q/E lean; hold/release Space for a charge hop; hold C for a moving contact slide; Shift brake; R explicit recovery to the lab start. Camera follows the chassis or travel direction instead of the spinning wheel. The first room is a compact art-light mechanical test ground: flat floor, rise, high platform, descending ramp, side transfer girder. No earned route bank or new scenery claims.

## Cross-lane contract (initial source)

* Instantiate `res://robot/roll_robot.tscn` (a Node3D assembly). Place before adding to world. Its actual `Core` child RigidBody3D is the sole member of `rustroll_player_core` and exposes `is_player_core()` and `get_motion_snapshot()`. The separate wheel body never scores a world marker. Confirm actual player root, current active run and valid physical overlap in progression code. Use the assembly's `is_active_player()` for recovery state.
* `get_motion_snapshot()`: tick, position, velocity, speed, wheel_rate, grounded, lean, upright, charge, power (drive torque, not electrical wattage), brake, sliding, tyre_friction, hop_count, last_hop_impulse, recoveries and active. These are actual physical observations/control quantities, not score claims. `motion_sample(snapshot)` signal can feed world or progression when needed.
* `recovery_started` then `recovered` bracket the explicit deferred assembly reset; `spawn_at(Transform3D)` is only for the legitimate initial spawn/recovery. Bail/reset vetoes banking in the same physics tick; actual detached parts persist once even while recovering. Root core's eligibility is false while recovery is pending.
* `part_detached(part_id: String, pose: Transform3D, impulse: Vector3)` is reserved and **not yet emitted**; `can_fit_part(part_id, mount_id)` deliberately returns false until actual mount support exists. No fabricated part custody.
* World solids use collision layer 1 in the initial test room. Core and wheel use layers 2 and 4, with mutual collision disabled; wheel contact monitor counts real contacts, and ground hop also checks a downward supporting face. Marker Areas should listen on layer 2 only, not layer 4 or detached objects.
* `set_drive_input(throttle, steer, lean, hop, braking)` is an explicit local control adapter for tests/controllers with bounded values; normal keyboard input remains default unless this adapter is selected. `set_slide_input(held)` optionally requests the contact slide while manual input is active; the five-argument drive API remains unchanged. `release_drive_input()` restores normal control and clears slide request. Never call from an unrelated OS-input proxy.

The model has two dynamic bodies constrained by a native hinge. A finite equal/opposite wheel/chassis torque pair, bounded balance/lean and yaw assist drive the assembly. The suspension-looking barrel pieces and eye are original decorative animation; the charged hop is a deliberate bounded contact-gated impulse, **not** a solved spring. The C-key contact slide is an opt-in native tyre friction change (0.78 rolling, 0.085 sliding), admitted only with actual ground contact, moving ≥1.6 m/s and no brake; exits under 0.9 m/s, on lost contact or release. Brake and explicit recovery restore grip. There is no rail grind or transform yet, nor physically detachable piece. The later Dismantling Yard and progression scenes are separate integrated lanes. See the dated physics journal and `tests/contact_slide_test.gd` for the matched native reference-only slide witness.
