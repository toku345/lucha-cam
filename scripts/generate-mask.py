"""Run inside Blender. See docs/static-fit.md for inputs and conventions."""
import hashlib
import math
from pathlib import Path
import sys
import tempfile
from zipfile import ZipFile
import json

import bmesh
import bpy
import numpy as np
from mathutils import Matrix

HERE = Path(__file__).resolve().parent
ZIP_SHA256 = "811f43accbb31a88266d932f8f5563b2d13586fca0ba2693aad1f5fe582b3515"
ASSET = "Head - Generic Topology"
fit = json.loads((HERE / "plain-mask.json").read_text())


def load_head(archive, directory):
    if hashlib.sha256(archive.read_bytes()).hexdigest() != ZIP_SHA256:
        raise ValueError("Expected Human Base Meshes v1.4.1 ZIP")
    with ZipFile(archive) as bundle:
        source = bundle.extract(
            "human-base-meshes-bundle-v1.4.1/human_base_meshes_bundle.blend", directory
        )
    with bpy.data.libraries.load(source) as (_, data):
        data.objects = [ASSET]
    head = data.objects[0]
    if head.asset_data.license != "CC0":
        raise ValueError("Unexpected source license")
    bpy.context.scene.collection.objects.link(head)
    head.data.shape_keys.key_blocks["Real_MALE"].value = 1
    head.modifiers[0].levels = 3
    bpy.context.view_layer.update()
    return head.evaluated_get(bpy.context.evaluated_depsgraph_get()).data


def shell(mesh):
    # Millimetres in Blender coordinates. Relax the ear ridges and eye sockets
    # before taking the outer envelope, so the cloth bridges small recesses.
    points = np.array([v.co[:] for v in mesh.vertices]) * 1000
    edges = np.array([e.vertices[:] for e in mesh.edges])
    src, dst = np.vstack([edges, edges[:, ::-1]]).T
    degree = np.bincount(src)
    x, y, z = points.T.copy()
    ear = (np.clip((abs(x)-49)/12, 0, 1) * np.clip((y-4)/16, 0, 1)
           * np.clip((68-abs(z-10))/22, 0, 1))
    points[:, 0] -= np.sign(x) * ear * 8
    eyes = .35 * np.exp(-((z-10)/30)**2) * np.clip(-y/32, 0, 1)
    weights = .77 * np.maximum(ear, eyes)[:, None]
    for n in range(105):
        mean = np.stack([np.bincount(src, axis[dst])/degree for axis in points.T], 1)
        points += (mean-points) * (.55 if n < 8 else weights)

    bm = bmesh.new()
    for x, y, z in points:
        bm.verts.new((x*fit["width"]/1000, (y*fit["depth"]-2)/1000,
                      z*fit["height"]*(fit["crown"] if z > 0 else 1)/1000))
    hull = bmesh.ops.convex_hull(bm, input=list(bm.verts), use_existing_faces=False)
    bmesh.ops.delete(bm, geom=list(set(hull["geom_interior"] + hull["geom_unused"])),
                     context="VERTS")
    surface = bpy.data.meshes.new("PlainMask")
    bm.to_mesh(surface)
    bm.free()
    mask = bpy.data.objects.new("PlainMask", surface)
    bpy.context.scene.collection.objects.link(mask)
    for name in ("outside", "cut"):
        surface.materials.append(bpy.data.materials.new(name))
    return mask


def cut(mask, location, radii, neck=False):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=96 if neck else 64, location=location,
        rotation=(0 if neck else math.pi/2, 0, 0))
    tool = bpy.context.object
    tool.scale = tuple(mm/1000 for mm in radii)
    if not neck:
        for v in tool.data.vertices:
            u = v.co.x
            if location[0]:
                tilt = math.copysign(1, location[0]) * fit["eye_tilt"]
                v.co.y = v.co.y * (1-.32*u*u) + tilt*u
            else:
                v.co.y = v.co.y * (1+.18*u*u) + .14*u*u
    for material in mask.data.materials:
        tool.data.materials.append(material)
    for face in tool.data.polygons:
        face.material_index = 1
    mod = mask.modifiers.new("cut", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.object = tool
    bpy.context.view_layer.objects.active = mask
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(tool, do_unlink=True)


def finish(mesh):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    # Discard the cutter walls: the camera must see through the openings.
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index == 1], context="FACES")
    edges = {e for e in bm.edges if e.is_boundary}
    rings = 0
    while edges:
        rings += 1
        stack = [edges.pop()]
        while stack:
            for vertex in stack.pop().verts:
                boundary = [e for e in vertex.link_edges if e.is_boundary]
                if len(boundary) != 2:
                    raise ValueError("Intersecting openings")
                for edge in boundary:
                    if edge in edges:
                        edges.remove(edge)
                        stack.append(edge)
    if rings != 4 or any(not e.is_boundary and not e.is_contiguous for e in bm.edges):
        raise ValueError(f"Expected four openings and consistent winding, got {rings}")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.clear()
    # Recenter on the eye line so raising the openings lowers the shell, not the tracked eyes.
    mesh.transform(Matrix.Translation((0, .051, -fit["eye_z_mm"]/1000)))
    for face in mesh.polygons:
        face.use_smooth = True
    mesh.calc_loop_triangles()
    print("Openings:", rings, "Triangles:", len(mesh.loop_triangles))


def generate(archive, directory):
    mask = shell(load_head(archive, directory))
    for side in (-1, 1):
        cut(mask, (side*fit["eye_spacing_mm"]/2000, -.067, fit["eye_z_mm"]/1000),
            (*fit["eye_radius_mm"], 65))
    cut(mask, (0, -.067, fit["mouth_z_mm"]/1000), (*fit["mouth_radius_mm"], 65))
    cut(mask, (0, .052, -.135), (*fit["neck_radius_mm"], 98), neck=True)
    finish(mask.data)
    bpy.context.view_layer.update()
    if not all(.08 < size < .40 for size in mask.dimensions):
        raise ValueError(f"Unexpected dimensions: {mask.dimensions}")
    print("Dimensions (m):", mask.dimensions)
    bpy.ops.object.select_all(action="DESELECT")
    mask.select_set(True)
    output = directory / "plain-mask.usdz"
    result = bpy.ops.wm.usd_export(
        filepath=str(output), selected_objects_only=True, export_materials=False,
        export_shapekeys=False, triangulate_meshes=True, convert_orientation=True,
        export_global_up_selection="Y", export_global_forward_selection="NEGATIVE_Z")
    if "FINISHED" not in result or not output.is_file():
        raise RuntimeError("USDZ export failed")
    output.replace(HERE.parent / "assets" / output.name)


with tempfile.TemporaryDirectory(dir=HERE.parent / "assets") as temp:
    generate(Path(sys.argv[sys.argv.index("--") + 1]).resolve(), Path(temp))
