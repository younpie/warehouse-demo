"""Run in Blender background. Dimensions in mm, origins on Godot attachment pivots."""
from pathlib import Path
from math import sin, cos, tau, exp
import bpy

src = Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0
atlas = bpy.data.images.load(str(src.parent / "bio_recovery_atlas.png"))
atlas.pack()
tiles = dict(suit=(0,0,128,.45), pants=(128,0,128,.51), belt=(128,192,64,.81),
             rubber=(0,128,64,.45), boot=(64,128,64,.67), metal=(0,192,64,.48))
materials = {}
for key, (x,y,w,r) in tiles.items():
    mat = bpy.data.materials.new(key)
    mat.use_nodes = True
    bs = mat.node_tree.nodes.get("Principled BSDF")
    bs.inputs["Roughness"].default_value = r
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.location.x = -400
    tex.image = atlas
    tex.interpolation = 'Closest'
    mat.node_tree.links.new(tex.outputs[0], bs.inputs[0])
    materials[key] = mat


def xyz(p):
    x,y,z = p
    return x*.001,-z*.001,y*.001


# Height, bias, depth and width in millimetres. Folds fan from compression
# points at the armpit, elbow, knee and waist. Opposite ends fade into the seam.
creases = {
    "Sleeve": [(-251,24,13,10),(-186,-32,11,14),(-83,29,10,18)],
    "SleeveFold": [(-185,-21,10,11),(-116,30,14,12),(-62,-17,10,9)],
    "BaggyThigh": [(-354,26,14,12),(-290,-39,14,15),(-119,42,10,18)],
    "BaggyShin": [(-117,15,13,10),(-58,-23,12,11)],
    "PaddedJacket": [(-151,21,19,13),(-76,-39,12,18),(116,45,9,23)],
    "HoodCloth": [(16,18,10,12),(57,-20,9,12),(194,16,7,12)]
}


def loft(name, tile, pivot, rows, n=12, power=1):
    verts, faces, uvs, tones = [], [], [], []
    group = name[:-1] if name.endswith(("L","R")) else name
    sign = -1 if name.endswith("L") else 1
    if group in creases:
        n = 24 if group in ("HoodCloth","PaddedJacket") else 18
        # Add intermediate cloth rings without introducing new joint pivots.
        expanded = []
        for lo,hi in zip(rows, rows[1:]):
            expanded.append(lo)
            if hi[0]-lo[0] >= 29:
                expanded.append(tuple((a+b)*.5 for a,b in zip((*lo,0,0,0),(*hi,0,0,0))))
        rows = expanded+[rows[-1]]
    x,y,w,_ = tiles[tile]
    def uv(u,v):
        return ((x+2+(w-4)*u)/256, 1-(y+2+(w-4)*(1-v))/256)
    def shape(a):
        return abs(a)**power * (-1 if a<0 else 1)
    for j,row in enumerate(rows):
        h,rx,rz,cx,cz,fold = (list(row)+[0]*3)[:6]
        # Vary the depth of each gathered fold around the seam.
        for i in range(n):
            a = i*tau/n
            ripple = fold*(.78*cos(3*a+j*.7)+.30*sin(5*a-j*.4))
            tone = 1.0
            if group in creases:
                # Local compression shading is baked into COLOR_0, with no extra textures.
                for height,bias,depth,width in creases[group]:
                    d = (h-height-bias*sin(a*sign+.3)-5*cos(3*a))/width
                    strength = (.66-.31*cos(a*2+.6*sign))
                    valley = strength*exp(-d*d)
                    ripple += depth*(.55*strength*exp(-(d-1.6)**2)-valley)
                    tone -= .54*valley
                ripple += 2.8*sin(6*a+.009*h)*sin(.016*h+.4)
                if group == "HoodCloth":
                    tone -= .19*exp(-((h-100)/100)**2)*max(0,-cos(a))
                if group.startswith(("Baggy","Sleeve")):
                    tone -= .12*max(0,-sign*sin(a))
                    # Twin side welds running along the outer leg and sleeve.
                    if i == (n//4 if sign>0 else n-n//4):
                        tone *= .76
                        ripple -= 2
            tones.append(max(.32,tone))
            point = (cx+(rx+ripple)*shape(sin(a)), h+fold*sin(a+.6*j),
                     cz+(rz+ripple)*shape(cos(a)))
            if name in ("VisorRim","DarkGreenGlass"):
                # Rotate rings to face forward. Taper the cheeks under the lens.
                u,depth,v = point
                point = (u*(1-.18*max(0,-v/rz)),137+v,-depth)
            verts.append(xyz(point))
            if not j:
                continue
            k = (j-1)*n
            b,c = k+i,k+(i+1)%n
            faces.append((b,c,c+n,b+n))
            uvs.extend(uv((i+du)/n,(j-1+dv)/(len(rows)-1)) for du,dv in [(0,0),(1,0),(1,1),(0,1)])
    faces.extend([tuple(reversed(range(n))),tuple(range(len(verts)-n,len(verts)))])
    for face in faces[-2:]:
        uvs.extend(uv(.5+.42*sin(i*tau/n),.5+.42*cos(i*tau/n)) for i in face)
    m = bpy.data.meshes.new(name)
    m.from_pydata(verts,[],faces)
    m.update()
    if group in creases:
        color = m.color_attributes.new(name="FoldShade",type="FLOAT_COLOR",domain="POINT")
        for v,t in zip(color.data,tones):
            v.color = (t,t,t,1)
    layer = m.uv_layers.new()
    for loop,coord in zip(layer.data,uvs):
        loop.uv = coord
    for poly in list(m.polygons)[:-2]:
        poly.use_smooth = True
    ob = bpy.data.objects.new(name,m)
    bpy.context.collection.objects.link(ob)
    ob.location = xyz(pivot)
    m.materials.append(materials[tile])


chest = (0,1180,0)
hip = (0,930,0)
loft("PaddedJacket","suit",chest,[
    (-239,157,119),(-192,163,123),(-165,202,149,0,-4,8),(-143,183,137,0,0,7),
    (-103,202,154,0,-3,8),(-52,207,149,0,1,6),(23,206,148,0,-5,6),
    (120,209,153,0,-3,6),(176,213,139),(219,212,119),(256,161,99),(275,109,88)],16)
loft("StormCape","suit",chest,[(185,234,119),(217,217,125,0,0,5),
    (256,169,111,0,-2,6),(282,125,102),(302,113,93)],16)
loft("SealedCollar","suit",chest,[(260,115,102),(287,125,114,0,0,6),
    (312,116,113,0,-3,7),(343,111,99),(369,98,93)],14)
loft("ToolBelt","belt",hip,[(-8,178,132),(3,182,135),(49,178,132),(58,173,128)],16)
loft("HipTrousers","suit",hip,[(-131,75,83),(-94,148,114,0,7),
    (-54,181,131,0,4,7),(17,173,124)],16)
head = (0,1510,0)
loft("HoodCloth","suit",head,[
    (-45,112,105),(-6,133,123,0,7,6),(32,125,115,0,7,6),(75,119,119,0,6,5),
    (141,120,120,0,5,3),(188,117,115,0,6,5),(219,109,103,0,5,5),
    (239,78,77,0,4,4),(249,29,34)],24,.83)
loft("VisorRim","rubber",head,[(66,99,80),(108,108,91),(132,104,85),(143,94,77),(144,86,67)],24,.78)
loft("DarkGreenGlass","rubber",head,[(142,85,66),(148,80,61),(154,64,51),(157,37,32),(158,10,13)],24,.78)
glass = bpy.data.materials.new("SmokedGreenVisor")
glass.diffuse_color = (.007, .012, .012, 1)
glass.roughness = .22
bpy.data.objects["DarkGreenGlass"].data.materials[0] = glass
for side,s in [('L',-1),('R',1)]:
    loft("Sleeve"+side,"suit",(214*s,1401,0),[
        (-315,47,51),(-281,69,74),(-252,81,82,0,3,10),(-230,61,65,0,0,11),
        (-192,85,88,0,2,13),(-158,74,80,0,0,9),(-75,84,94,-2*s,0,6),
        (-30,82,91,-10*s,0,5),(4,70,76,-23*s,0,4),(24,56,63,-41*s),(44,26,34,-69*s)])
    loft("SleeveFold"+side,"suit",(214*s,1121,0),[
        (-237,49,50),(-218,59,60),(-196,77,77,0,1,6),(-161,80,82,0,0,7),
        (-115,72,77,0,0,8),(-79,83,85,0,2,11),(-54,64,70,0,2,10),(-21,77,79),(16,64,67),(36,41,45)])
    loft("BaggyThigh"+side,"suit",(94*s,910,0),[
        (-438,55,60),(-398,77,83,0,-6),(-366,92,100,0,-4,7),(-337,89,95,0,0,7),
        (-285,96,107,0,0,8),(-245,96,105,0,1,6),(-181,100,113,0,3,6),(-123,103,119,0,4,7),
        (-53,97,117,-3*s,5),(24,79,98,-5*s)])
    shin = (94*s,510,0)
    loft("BaggyShin"+side,"suit",shin,[
        (-173,69,72),(-151,82,85,0,3,5),(-127,92,94,0,7,9),(-99,78,82,0,6,10),
        (-61,89,91,0,3,9),(-31,88,88,0,-2,5),(5,79,82),(39,56,58)])
    loft("BootShaft"+side,"boot",shin,[(-364,58,61),(-313,63,65),(-215,72,77,0,5),
        (-165,79,83,0,4),(-153,81,85,0,4)],10)
    foot = (94*s,145,0)
    loft("RubberSole"+side,"rubber",foot,[(-145,73,138,0,-43),(-114,76,140,0,-43)],12,.55)
    loft("BootBody"+side,"boot",foot,[(-115,74,138,0,-43),(-83,73,137,0,-43),
         (-68,68,130,0,-40),(-37,63,90,0,-16),(4,59,62),(53,58,60)],12,.68)

bpy.ops.export_scene.gltf(filepath=str(src.parent/"reclaimer.glb"),export_format='GLB',
                          export_animations=False,export_materials='NONE',export_texcoords=True,
                          export_vertex_color='ACTIVE',export_active_vertex_color_when_no_material=True)
bpy.ops.wm.save_as_mainfile(filepath=str(src/"Reclaimer.blend"))
