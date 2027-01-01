# RUSTROLL

An original rustpunk 3D physics adventure about an obsolete maintenance robot exploring a gigantic abandoned industrial world. Climb under your own power, earn exhilarating downhill runs, chain rolling/sliding/grinding and jumps, then restore machinery and open shortcuts. Lost components remain physically recoverable.

## Play

The project has two independently launchable vehicles and a practice laboratory. Use the portable Windows evaluator's named launchers, or open these scenes in Godot 4.8 with the pinned Rapier3D 0.36.2 extension installed.

| Mode | Scene | What to try |
| --- | --- | --- |
| One-Wheel Yard | `world/yard_play.tscn` | Earn a summit, descend and bank points; then unlock and ride machinery. |
| Triwheel Crab | `core/triwheel_crab_lab.tscn` | Explore canted-wheel translation and yaw, variable stance, clearance gates, and spring hops. |
| One-Wheel Practice | `core/physics_lab.tscn` | Learn contact, balance, speed, braking and transitions. |

The default project scene remains the practice lab. On the one-wheel, WASD moves, Q/E leans, Space charges/releases the hop, C slides/grinds, Shift brakes, R recovers, and Y held self-rights. An earned freight shuttle can be boarded, braked, and activated with F at either dock. The Yard's HUD has context-specific progression and salvage controls.

The tripod has WASD six-direction translation and Q/E yaw, Z/X to widen/lower or narrow/raise, 7/8/9 stance presets, hold C to coast and release to brake, Space spring-hop, R reset, RMB drag/wheel zoom and F to reset camera. V switches articulated/fixed experimental chassis; H/J toggle heading assistance/curved-drive experiments. This remains a separately playable and developing mode, not a replacement or deprecated branch.

## Development

- [Epic and roadmap](docs/RUSTROLL-EPIC.md)
- [Three-lane implementation guide](docs/RUSTROLL-LANES.md)
- [Rapier technical reference](https://godot.rapier.rs/docs/intro/)
- [Gameplay inspiration: Rolly video](https://www.youtube.com/watch?v=CLu9z0sSKa4)

Use the actual Rapier backend, confirmed by runtime diagnostics; reference-only Godot physics is not proof of Rapier behavior. Preserve both vehicle configurations. Aim for responsive and expressive momentum, slide/grind and balance mechanics, with original rustpunk art, character and world. No third-party game source, music or franchise assets are reused.

The first cumulative playable baseline is tracked in [PR #2](https://github.com/techrote/RUSTROLL/pull/2); this is an active development build, not completion of the entire epic. The exact runtime source candidate `f82d88e8` passed native Rapier one-wheel ascent/descent/recovery (46 points banked once) and separate tripod movement, stance, yaw and camera checks. These were automated ordinary-input native tests, not a human or graphics-quality claim. See the dated native evidence and test sources under `docs/wip/` and `tests/`.
