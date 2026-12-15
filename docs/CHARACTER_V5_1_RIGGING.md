# Open World Character V5.1 — Real-scale rig

This is an additive rigging stage. It does not overwrite V3 or V4.

## Build
Requires Blender 4.x and the glTF 2.0 importer/exporter.

```bash
blender --background --python tools/character/build_character_v5_1_rig.py -- \
  --input assets/character/open_world_character_v4_detailed.glb \
  --output build/open_world_character_v5_1_rigged.glb
```

## What this stage adds
- A separate humanoid armature with torso, neck, head, clavicles, arms, legs, feet and finger chains.
- Proximity-based normalized vertex weights as an initial skin bind.
- Uniform normalization to 1.70 metres, with the feet placed at the ground plane.
- A new GLB output path; the V4 source remains untouched.

## Validation still required
The script assumes upright Z-up geometry and a conventional front/back orientation. Finger placement and anatomical landmarks are estimates from the imported bounding box, not image-aware fitting. Inspect shoulder, elbow, wrist, hip, knee, ankle and finger deformations in Blender. This script does not claim to produce final animation clips or production-approved skinning.
