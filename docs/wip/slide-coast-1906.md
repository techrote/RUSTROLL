# Native held-slide motor freewheel — 2027-01-01 19:06

Draft #3 base `7762d3de7f07856eaf162634f08de713c6bd7055`. Existing held C
slide/grind lowers native tyre friction but still commanded counter-torque
when forward/reverse wheel spin outran the ordinary motor target. This
could destabilize downhill transitions. During a real supporting tyre
slide/grind with nonzero matching input, the motor now coasts rather than
opposing faster spin. Ordinary throttle below target still drives, opposite
input still drives in the requested direction, brake remains authoritative;
no new force, pose, joint, geometry, score or custody behavior. Separate
tripod is unchanged. The motion snapshot records the actual same-tick
coast gate, cleared on each new slide determination and on recovery.

## Native focused evidence
DevRig isolated headless Godot 4.8 / Rapier3D 0.36.2, ordinary key events and
synthetic native 26-degree slope, 340 physics ticks per matched condition.
Only initial scene placement; no per-frame position or velocity writes.
Stock held W+C logged 14 opposed torque samples in 16 sampled slide
overspeed frames, lost upright (-0.8975 min), ending only 0.792 m from
initial pose; the 110 m/s spike is a pathological fixture outcome, not a
valid speed. Stock no-slide W 57.592 m, max 15.309 m/s, min upright .94531.
Candidate verified 12/12:
- W+C: 58.938 m, max 16.553 m/s, min upright .94541, no recoveries;
  115 actual same-tick coast samples with zero invalid motor output,
  186 sampled slide propulsion ticks below target.
- Reverse S+C on opposite initial heading: 58.939 m, 16.510 m/s, min
  upright .94539, zero recoveries; 103 actual coast samples, zero invalid,
  187 sampled slide propulsion ticks.
- Explicit Shift after each run immediately wins, applies ordinary brake
  torque, returns normal grip; releasing C returns normal grip and clears
  coast. Ordinary W no C exactly matches stock 57.592 m/15.309 m/s.
- Snapshot reflects the exact motor evaluation; independently sampled
  relative wheel rate and contact count may be from adjacent physics
  phases and are retained only as supplementary diagnostics.

No route replay, rendered or human play claim. This synthetic slope is
not a claim that every existing grind route is now qualified. No merge.
