"""Open World Character V5 rig builder for Blender 4.x.

Usage:
  blender --background --python build_character_v5_rig.py -- --input character.glb --output character_v5_rigged.glb

Assumptions: character is upright, Z-up, centered around X/Y, and faces -Y.
This creates a humanoid armature and proximity-based vertex weights. Review the
result in Blender before production; automatic weights are a starting point,
not a substitute for deformation QA.
"""
import bpy, sys, argparse, math
from mathutils import Vector

def args():
    argv = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--input", required=True)
    p.add_argument("--output", required=True)
    return p.parse_args(argv)

def world_bounds(objects):
    pts=[]
    for obj in objects:
        for corner in obj.bound_box:
            pts.append(obj.matrix_world @ Vector(corner))
    if not pts: raise RuntimeError("No mesh geometry found in imported GLB")
    return (Vector(tuple(min(v[i] for v in pts) for i in range(3))),
            Vector(tuple(max(v[i] for v in pts) for i in range(3))))

def main():
    a=args()
    bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete(use_global=False)
    bpy.ops.import_scene.gltf(filepath=a.input)
    meshes=[o for o in bpy.context.scene.objects if o.type=="MESH"]
    if not meshes: raise RuntimeError("Input GLB contains no mesh objects")
    lo,hi=world_bounds(meshes); size=hi-lo
    if min(size) <= 1e-6: raise RuntimeError("Invalid character bounds")
    cx=(lo.x+hi.x)/2; cy=(lo.y+hi.y)/2
    z=lambda f: lo.z+size.z*f
    # Bone endpoints in world coordinates. Fractions are proportions of the
    # imported character bounds and can be adjusted for the asset's proportions.
    specs = {
      "root":((cx,cy,z(.48)),(cx,cy,z(.55)),None),
      "pelvis":((cx,cy,z(.48)),(cx,cy,z(.58)),"root"),
      "spine":((cx,cy,z(.56)),(cx,cy,z(.70)),"pelvis"),
      "chest":((cx,cy,z(.69)),(cx,cy,z(.79)),"spine"),
      "neck":((cx,cy,z(.78)),(cx,cy,z(.84)),"chest"),
      "head":((cx,cy,z(.83)),(cx,cy,z(.98)),"neck"),
    }
    shoulder_x=size.x*.19; hip_x=size.x*.075; hand_x=size.x*.34
    for side,sgn in (("L",1),("R",-1)):
      specs[f"upper_arm.{side}"]=((cx+sgn*shoulder_x,cy,z(.77)),(cx+sgn*size.x*.27,cy,z(.62)),"chest")
      specs[f"forearm.{side}"]=((cx+sgn*size.x*.27,cy,z(.62)),(cx+sgn*hand_x,cy,z(.51)),f"upper_arm.{side}")
      specs[f"hand.{side}"]=((cx+sgn*hand_x,cy,z(.51)),(cx+sgn*size.x*.37,cy,z(.48)),f"forearm.{side}")
      specs[f"thigh.{side}"]=((cx+sgn*hip_x,cy,z(.50)),(cx+sgn*size.x*.09,cy,z(.27)),"pelvis")
      specs[f"shin.{side}"]=((cx+sgn*size.x*.09,cy,z(.27)),(cx+sgn*size.x*.09,cy,z(.06)),f"thigh.{side}")
      specs[f"foot.{side}"]=((cx+sgn*size.x*.09,cy,z(.06)),(cx+sgn*size.x*.09,cy-size.y*.10,z(.025)),f"shin.{side}")
    arm_data=bpy.data.armatures.new("OW_Humanoid_Armature")
    arm=bpy.data.objects.new("OW_Humanoid_Rig_V5",arm_data)
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active=arm; arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for name,(head,tail,parent) in specs.items():
      b=arm_data.edit_bones.new(name); b.head=head; b.tail=tail
      if parent: b.parent=arm_data.edit_bones.get(parent)
      b.use_connect=False
    bpy.ops.object.mode_set(mode="OBJECT")
    # Assign each vertex smoothly to the nearest few bone segments.
    segments=[]
    for name,(h,t,parent) in specs.items():
      segments.append((name,Vector(h),Vector(t)))
    for obj in meshes:
      # Convert to world coordinates for distance calculations; preserve mesh.
      if obj.parent is not None: obj.parent=None
      obj.matrix_world = obj.matrix_world.copy()
      groups={name:obj.vertex_groups.new(name=name) for name,_,_ in segments}
      for v in obj.data.vertices:
        p=obj.matrix_world @ v.co
        ds=[]
        for name,h,t in segments:
          d=t-h; denom=max(d.length_squared,1e-12)
          u=max(0.0,min(1.0,(p-h).dot(d)/denom))
          dist=(p-(h+u*d)).length
          ds.append((dist,name))
        ds.sort(key=lambda x:x[0])
        chosen=ds[:4]
        inv=[1.0/max(d,1e-4)**2 for d,_ in chosen]
        total=sum(inv)
        for w,(_,name) in zip(inv,chosen):
          if w>0: groups[name].add([v.index],w/total,"REPLACE")
      mod=obj.modifiers.new("OW_V5_Armature","ARMATURE"); mod.object=arm
      obj.parent=arm
    # Make the rig the active selected object for convenient inspection.
    bpy.ops.object.select_all(action="DESELECT"); arm.select_set(True); bpy.context.view_layer.objects.active=arm
    bpy.ops.export_scene.gltf(filepath=a.output,export_format="GLB",export_skins=True,export_animations=True)
    print("V5 rig export complete:",a.output,"bones:",len(specs),"meshes:",len(meshes))

if __name__=="__main__": main()
