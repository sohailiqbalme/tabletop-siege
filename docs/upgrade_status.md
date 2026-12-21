# Upgrade kit status

The kit's START-HERE.txt was read in full. Work began from ef8d3d2. The supplied JSON and mono WAVs are copied and registered. The manual GitHub Actions workflow is installed. The prior workflow no longer packages APKs on push. No local Android installation or APK build was run.

## Verified

The model parser and ray–cuboid intersection pass three focused tests. They cover empty rotor space, non-solid lights, front occlusion, behind-camera and parallel rays. The original Solo and Squad Defense source remains. Full Flutter tests passed with 55 tests. Analyze is clean after lint correction. These tests exercise an isolated geometry library only. They do not verify gameplay integration or shooting accuracy.

## Incomplete phases

1. Rover Arena has no playable screen, rules engine, local practice opponent or host messages.
2. The existing Solo and Squad paths still use angular target choice. Model intersection is not connected to display, host history or damage. The new 3D renderer, movement paths, audio events and UI redesign are incomplete.
3. No print-ready board, official tag patterns, detector, native bridge or camera calibration is implemented. Synthetic model tests do not establish board registration accuracy.
4. Physical cover, partial depth occlusion and measured placement are unimplemented.
5. No two-device verification, Android profile measurements, APK size or signing result exists for this upgrade.

## Physical verification required

After gameplay implementation and cloud tests, check two phones on a private hotspot with mobile data disabled and one phone forced to Touch. Verify hits, intentional misses, opposite board views, marker loss, cover, reconnect, gyro absence, 30 FPS on a 2 GB device, memory, registration error and split APK bytes. Packaging remains manually gated in the new workflow.
