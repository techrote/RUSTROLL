# Game-only stance gearing — 2027-01-01 14:06 UTC

Exact live draft #2 base `78dac8558c7ac92946da811da3a96942ba584a6f`. Robot, lab, course, lab scene, backend probe and project configuration matched exact Git blob identities before editing.

K in the independent experimental Triwheel Crab lab optionally makes actual wide/low stance fast travel and narrow/high stance slow precision travel. The game's *planar input* scales smoothly from 1.35 to 0.45 according to the current native body stance angles, not the selected preset. No snap, pose/velocity write, modification of physical hinge torques, contact friction or native bounds. The option defaults OFF, survives fresh lab track/fixed spawns as a session preference only, and is inactive for fixed chassis, direct diagnostic commands, exclusive spin or coasting. Ordinary one-wheel game is untouched. HUD shows actual applied planar scale; fixed mode displays inactive. It remains an arcade game handling choice, not a real-world controller or hardware mechanism.

## Native focused evidence

Windows isolated Godot 4.8 stable official 6b1d9928d, actual RapierPhysicsServer3D v0.36.2, fixed 60 Hz headless. Real paired native physical wheel/arm motion on an ordinary flat floor, 420 ticks settling wide, 90 ticks continuous driving before measured stage, 60 ticks wide and 300 ticks raising to narrow with uninterrupted same game travel command. Speed is measured from actual horizontal core path length over matched 60-tick windows, not requested motor or speed setting.

| Arm | Wide m/s | Narrow m/s | Physical height rise | Moving all-wheel support |
|---|---:|---:|---:|---:|
| Articulated ordinary | 1.7067 | 1.4409 | 0.3588 m | 360/360 |
| Articulated geared | 2.3457 | 0.3586 | 0.3592 m | 360/360 |
| Fixed off | 1.8218 | 1.8697 | -0.00083 m | 360/360 |
| Fixed on (inactive) | 1.8218 | 1.8697 | -0.00083 m | 360/360 |

Geared wide actual path speed +37%; narrow -75%; after changing posture the game body still physically traverses 3.87 m, min upright dot 0.99970, max wheel request 12.55 / 18 rad/s and max applied paired torque 8.31 / 12. Early scale after requesting narrow remains 1.343 (actual pose still wide), then reaches .45 with the real narrower height. Existing coast, spin, explicit diagnostics preserved. Actual K and W input from the lab handler confirmed, opt-out and fixed preference checks passed. Combined optional curve after narrow: 0.1613 m displacement and 0.6132 rad actual yaw in 120 ticks, upright .99994, final scale .4587; the first 60-tick exploratory curve moved only .091m, so this is a very slow precision turn, not a fast sweeping arc.

35/35 final focused assertions, log SHA256 `bce7359e491b6a71eaf043ab0f5f48d3673d7124008f565a82ad64a523a05f67`. No claim of graphical readability, owner play, grade/slot traversal, all terrain behavior or hardware applicability.