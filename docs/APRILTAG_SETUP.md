# Printed AprilTag Marker Setup (`tag36h11`)

Tabletop Siege's native vision engine (`android/app/src/main/cpp/apriltag/`) uses the official open-source **AprilTag v3.4.2** `tag36h11` family (BSD-2-Clause license).

## Registered Session Tag IDs

| Tag ID | Role | Purpose |
| --- | --- | --- |
| `0` | Player (`Alpha`) | Physical target tag worn/held by Alpha player |
| `1` | Player (`Bravo`) | Physical target tag worn/held by Bravo player |
| `10` | Arena Anchor | Shared stationary origin marker |
| `20` | Cover Left | Registered physical barrier marker |
| `21` | Cover Right | Registered physical barrier marker |
| Any other ID | Unknown | Rejected visually in diagnostic mode (`UNK`) and ignored for hits |

## Recommended Print Specs
- **Physical tag size:** `16 cm × 16 cm` (`0.16 m` default in `NativeVisionService.start`) with at least a `2 cm` white quiet border around the black outer square.
- Print matte (non-glossy) to avoid overhead glare in bright rooms.
- Download official `tag36h11` PNGs from [AprilRobotics/apriltag-imgs](https://github.com/AprilRobotics/apriltag-imgs/tree/master/tag36h11).

## Physical Validation Steps
1. Open **Marker AR** from the Start screen or **Diagnostics**.
2. Grant camera permission and point the rear camera at printed tag `0`, `1`, `10`, or `20`.
3. Verify the green/cyan/amber quad overlay tracks smoothly, distance readout (`m`) matches a tape measure roughly, and unknown tag IDs show red `UNK` and increment `REJ`.
4. Place tag `20` between your phone and tag `1`, tap **Register Cover**, and tap **FIRE** — verify it reports `BLOCKED`.
