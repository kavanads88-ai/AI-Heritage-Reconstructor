import bpy
from mathutils import Vector
from pathlib import Path

model = Path(r"C:\Users\MOHITHA\Downloads\AI-Heritage-Reconstructor-Git\backend\static\models\stone_chariot.glb")
output = Path(r"C:\Users\MOHITHA\Downloads\AI-Heritage-Reconstructor-Git\backend\static\images\stone_chariot_reconstruction.jpg")

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(model))

meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
bpy.context.view_layer.update()

# Frame the imported model
points = [o.matrix_world @ Vector(corner) for o in meshes for corner in o.bound_box]
minimum = Vector(tuple(min(p[i] for p in points) for i in range(3)))
maximum = Vector(tuple(max(p[i] for p in points) for i in range(3)))
center = (minimum + maximum) / 2
size = max(maximum - minimum)

bpy.ops.object.camera_add(location=center + Vector((size*2.5, -size*3.5, size*2.0)))
camera = bpy.context.object
direction = center - camera.location
camera.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
camera.data.type = 'ORTHO'
camera.data.ortho_scale = size * 2.5
bpy.context.scene.camera = camera

# Lighting
bpy.ops.object.light_add(type='AREA', location=center + Vector((size, -size*2, size*3)))
light = bpy.context.object
light.data.energy = 1800
light.data.shape = 'DISK'
light.data.size = size * 2
light.rotation_euler = (center - light.location).to_track_quat('-Z', 'Y').to_euler()

scene = bpy.context.scene
scene.render.engine = 'CYCLES'
scene.cycles.samples = 24
scene.render.resolution_x = 1200
scene.render.resolution_y = 900
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = 'JPEG'
scene.render.image_settings.quality = 92
scene.render.filepath = str(output)
scene.world = bpy.data.worlds.new('RenderWorld')
scene.world.color = (0.12, 0.12, 0.12)

scene.view_settings.view_transform = 'AgX'
bpy.ops.render.render(write_still=True)
print("RENDER_SAVED:", output)
