# V4 source inspection — rigging baseline

Inspected the preserved Library source file `open_world_character_v4_detailed.glb` (2,710,328 bytes).

## Confirmed GLB structure
- glTF 2.0 binary container.
- 301 scene nodes.
- 300 mesh definitions.
- 0 skin definitions.
- 0 animation definitions.

## Consequence
V4 is a static multi-mesh character asset. It cannot deform through a humanoid skeleton until a skin is created and the mesh vertices are assigned suitable weights.

## Required validation for V5 export
1. Confirm the exported GLB contains exactly one intended character hierarchy.
2. Confirm at least one skin exists and references the humanoid joint hierarchy.
3. Confirm vertex weights are finite, non-negative, normalized per vertex, and influence only anatomically relevant joints.
4. Confirm measured world-space height is 1.70 m (within a documented tolerance).
5. Test representative poses: shoulder raise, elbow bend, wrist rotation, hip flexion, knee bend, ankle rotation, and finger curl.
6. Confirm the V4 input remains byte-for-byte unchanged.

## Current status
The V5.1 Blender script is present on the development branch. This report records the source baseline only; it does not claim that a V5 GLB has been exported or deformation tests have passed.
