"""V5.1 non-destructive humanoid rig builder for Blender 4.x.

Input is preserved. Output is a separate skinned GLB normalized to 1.70 m.
Usage:
 blender --background --python tools/character/build_character_v5_1_rig.py -- \
   --input assets/character/open_world_character_v4_detailed.glb \
   --output build/open_world_character_v5_1_rigged.glb
"""
import bpy, sys, argparse, math
from mathutils import Vector

HEIGHT_M = 1.70

def get_args():
    argv = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--input", required=True)
    p.add_argument("--output", required=True)
    return p.parse_args(argv)

def bounds(objects):
    pts = [o.matrix_world @ Vector(c) for o in objects for c in o.bound_box]
    if not pts:
        raise RuntimeError("Imported GLB has no mesh geometry")
    lo = Vector(tuple(min(p[i] for p in pts) for i in range(3)))
    hi = Vector(tuple(max(p[i] for p in pts) for i in range(3)))
    return lo, hi

def closest_weight(point, segments, count=4):
    distances = []
    for name, a, b in segments:
        ab = b-a
        t = max(0.0, min(1.0, (point-a).dot(ab)/max(ab.length_squared, 1e-12)))
        distances.append(((point-(a+t*ab)).length, name))
    distances.sort(key=lambda x:x[0])
    chosen = distances[:min(count, len(distances))]
    raw = [1.0/max(d, 0.012)**2 for d,_ in chosen]
    total = sum(raw)
    return [(name, w/total) for w,(_,name) in zip(raw,chosen)]

def main():
    a = get_args()
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    bpy.ops.import_scene.gltf(filepath=a.input)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not meshes:
        raise RuntimeError("No mesh objects in input GLB")

    lo, hi = bounds(meshes)
    size = hi-lo
    if size.z <= 1e-6 or min(size) <= 1e-6:
        raise RuntimeError("Invalid or degenerate character bounds")

    # Normalize all geometry around its feet to a real-world height of 1.70 m.
    scale = HEIGHT_M / size.z
    for obj in meshes:
        for vertex in obj.data.vertices:
            world = obj.matrix_world @ vertex.co
            world.z = (world.z-lo.z)*scale
            world.x = (world.x-(lo.x+hi.x)/2)*scale
            world.y = (world.y-(lo.y+hi.y)/2)*scale
            vertex.co = obj.matrix_world.inverted() @ world
        obj.data.update()

    lo, hi = bounds(meshes)
    size = hi-lo
    cx, cy = (lo.x+hi.x)/2, (lo.y+hi.y)/2
    z = lambda f: lo.z + size.z*f
    specs = {}
    def bone(name, h, t, parent=None):
        specs[name] = (Vector(h), Vector(t), parent)

    bone("root", (cx,cy,z(.48)), (cx,cy,z(.53)))
    bone("pelvis", (cx,cy,z(.48)), (cx,cy,z(.58)), "root")
    bone("spine", (cx,cy,z(.56)), (cx,cy,z(.69)), "pelvis")
    bone("chest", (cx,cy,z(.68)), (cx,cy,z(.79)), "spine")
    bone("neck", (cx,cy,z(.78)), (cx,cy,z(.85)), "chest")
    bone("head", (cx,cy,z(.84)), (cx,cy,z(.98)), "neck")

    for side, sign in (("L",1),("R",-1)):
        shoulder = cx + sign*size.x*.19
        elbow = cx + sign*size.x*.29
        wrist = cx + sign*size.x*.39
        hand_end = cx + sign*size.x*.43
        hip = cx + sign*size.x*.075
        knee = cx + sign*size.x*.085
        ankle = cx + sign*size.x*.085
        bone("clavicle."+side, (cx,cy,z(.77)), (shoulder,cy,z(.77)), "chest")
        bone("upper_arm."+side, (shoulder,cy,z(.77)), (elbow,cy,z(.63)), "clavicle."+side)
        bone("forearm."+side, (elbow,cy,z(.63)), (wrist,cy,z(.51)), "upper_arm."+side)
        bone("hand."+side, (wrist,cy,z(.51)), (hand_end,cy,z(.49)), "forearm."+side)
        bone("thigh."+side, (hip,cy,z(.51)), (knee,cy,z(.28)), "pelvis")
        bone("shin."+side, (knee,cy,z(.28)), (ankle,cy,z(.055)), "thigh."+side)
        bone("foot."+side, (ankle,cy,z(.055)), (ankle,cy-size.y*.12,z(.025)), "shin."+side)
        # Three-segment finger chains, positioned across the palm width.
        for finger, offset in (("thumb",-.018),("index",-.010),("middle",0),("ring",.010),("pinky",.020)):
            start = Vector((wrist+sign*size.x*.015, cy+offset, z(.50)))
            direction = Vector((sign*size.x*.018, 0, -.002 if finger=="thumb" else -.006))
            lengths = (1.0, .72, .52)
            prev = "hand."+side
            p = start
            for segment, factor in enumerate(lengths, 1):
                q = p + direction*factor
                name = f"{finger}.{segment}.{side}"
                bone(name, p, q, prev)
                prev, p = name, q

    arm_data = bpy.data.armatures.new("OW_Humanoid_Armature_V5_1")
    arm = bpy.data.objects.new("OW_Humanoid_Rig_V5_1", arm_data)
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for name,(head,tail,parent) in specs.items():
        b = arm_data.edit_bones.new(name)
        b.head, b.tail = head, tail
        if parent:
            b.parent = arm_data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")

    segments = [(name,h,t) for name,(h,t,_) in specs.items()]
    for obj in meshes:
        # Keep each mesh's world-space placement while parenting to the rig.
        world_matrix = obj.matrix_world.copy()
        obj.parent = arm
        obj.matrix_world = world_matrix
        groups = {name:obj.vertex_groups.new(name=name) for name,_,_ in segments}
        for vertex in obj.data.vertices:
            world_point = obj.matrix_world @ vertex.co
            for name, weight in closest_weight(world_point, segments):
                groups[name].add([vertex.index], weight, "REPLACE")
        modifier = obj.modifiers.new("OW_V5_1_Armature", "ARMATURE")
        modifier.object = arm
        modifier.use_deform_preserve_volume = True

    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(filepath=a.output, export_format="GLB",
                              export_skins=True, export_animations=True)
    print("V5.1 export complete", "height_m=", round(size.z,4),
          "bones=", len(specs), "meshes=", len(meshes))

if __name__ == "__main__":
    main()
