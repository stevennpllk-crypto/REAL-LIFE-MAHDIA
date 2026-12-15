# Open World Character V5 — Rigging pipeline

This branch adds a reproducible Blender rigging stage for the existing V4 character asset.

## Inputs and preservation
- Keep the original V3 master and V4 GLB unchanged.
- Use a copy of `open_world_character_v4_detailed.glb` as the input.
- Export V5 to a new filename; never overwrite the source asset.

## Build
Requires Blender 4.x with glTF 2.0 import/export enabled:

```bash
blender --background --python tools/character/build_character_v5_rig.py -- \
  --input assets/character/open_world_character_v4_detailed.glb \
  --output build/open_world_character_v5_rigged.glb
```

The script creates a humanoid armature (root, pelvis, spine, chest, neck, head,
upper/lower arms, hands, thighs, shins and feet), assigns proximity-based vertex
weights, and exports a skinned GLB.

## Important validation
The input asset's orientation and proportions must be checked first. The current
script assumes upright Z-up geometry facing -Y and uses proportional landmarks.
Automatic weights are only an initial bind. Inspect shoulders, elbows, wrists,
hips, knees, ankles, hands and feet in Blender; correct weights and joint
placement before treating the model as production-ready.

## Next stage
Create and test separate Idle, Walk, Run and Jump animation actions, then verify
glTF animation playback in the target engine on Android. This repository change
adds the rigging pipeline source; it does not claim that a V5 binary asset or
validated animations have already been produced.
