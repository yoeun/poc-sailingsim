"""Far version of the manta: a decimated copy of the near mesh."""
import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def reduced(near, name, target, belly=None):
    """A decimated copy of a near mesh; each face takes the colour of the near face it lies on.
    belly = (top colour, belly colour), linear, to colour by which way a face looks instead."""
    near.calc_loop_triangles()
    tree = BVHTree.FromPolygons([v.co for v in near.vertices], [tuple(p.vertices) for p in near.polygons])
    obj = bpy.data.objects.new("tmp_far", near.copy())
    bpy.context.scene.collection.objects.link(obj)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    # The decimater needs joined corners, and works badly at millimetre scale.
    size = max(v.co.length for v in bm.verts)
    for v in bm.verts:
        v.co /= size
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    bm.to_mesh(obj.data)
    bm.free()
    mod = obj.modifiers.new("d", "DECIMATE")
    mod.ratio = target / len(near.polygons)
    mod.use_symmetry = True
    mod.symmetry_axis = "X"
    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    me = bpy.data.meshes.new_from_object(obj.evaluated_get(deps))
    bpy.data.objects.remove(obj)
    me.name = name
    for v in me.vertices:
        v.co *= size
    src = near.color_attributes["Col"]
    for a in list(me.color_attributes):
        me.color_attributes.remove(a)
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for p in me.polygons:
        p.use_smooth = False
        if belly:
            c = belly[1] if p.normal.z < -0.45 else belly[0]
        else:
            hit = tree.find_nearest(Vector(p.center))[2]
            c = tuple(src.data[near.polygons[hit].loop_start].color)
        for li in p.loop_indices:
            ca.data[li].color = c
    return me
