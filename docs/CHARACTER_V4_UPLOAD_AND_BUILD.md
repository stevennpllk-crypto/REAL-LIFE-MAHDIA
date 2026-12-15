# Supplying the preserved V4 character asset

The V4 source is a binary GLB and must be uploaded as a file; do not paste its contents into a text editor or recreate it.

Required repository path on branch `feature/character-v5-rigging`:

`assets/character/open_world_character_v4_detailed.glb`

Expected original SHA-256:

`306bfa8fca18961632ed2f6151f315bb33de145349232c01f59e5e9f5bca9762`

Expected size: 2,710,328 bytes (about 2.6 MiB).

The workflow rejects a source with a different hash. It never overwrites V4; its output is a separate file:

`build/open_world_character_v5_1_rigged.glb`

## Upload from a phone

1. Open the repository and switch to branch `feature/character-v5-rigging`.
2. Open `assets/character`. If the folder does not exist, create it.
3. Choose **Add file → Upload files** and select the original V4 GLB from your device or its available file location.
4. Keep the exact filename above and commit the upload to the same branch.
5. Open **Actions → Build Open World Character V5.1 → Run workflow**.
6. When the run finishes, download the artifact named `character-v5-build-result`.

The workflow checks that the input hash matches the preserved V4 source, then checks the exported GLB for one skin, a humanoid joint hierarchy, skinned scene nodes, and vertex joint/weight attributes. These structural checks do not by themselves prove that every joint deforms correctly or that walk/run animations exist; those require pose and animation testing.

## Current verified source facts

- V4 file size: 2,710,328 bytes.
- SHA-256: `306bfa8fca18961632ed2f6151f315bb33de145349232c01f59e5e9f5bca9762`.
- GLB scene: 301 nodes and 300 mesh definitions.
- Existing V4 skins: 0.
- Existing V4 animations: 0.
