"""Blender 4.4: build editable actions on Reclaimer.blend, or re-export edited actions with -- --export."""
import json
import math
import sys
from pathlib import Path
import bpy
from mathutils import Matrix, Vector

src = Path(__file__).resolve().parent
scene = bpy.context.scene
fps = 48
# Convert Godot Y-up, -Z forward to the model's Z-up, +Y forward.
axes = Matrix.Rotation(math.pi / 2, 3, 'X')


def build_rig():
    data = bpy.data.armatures.new("Reclaimer")
    rig = bpy.data.objects.new("Motion", data)
    scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')

    def bone(name, parent, x, y, length):
        b = data.edit_bones.new(name)
        b.head = (x, 0, y)
        b.tail = (x, 0, y+length)
        if parent:
            b.parent = data.edit_bones[parent]

    bone("Pelvis", None, 0, .93, .25)
    bone("Chest", "Pelvis", 0, 1.18, .33)
    bone("Head", "Chest", 0, 1.51, .243)
    for side, sign in [('L', -1), ('R', 1)]:
        x = .214*sign
        bone("Arm"+side, "Chest", x, 1.401, -.28)
        bone("Forearm"+side, "Arm"+side, x, 1.121, -.255)
        bone("Hand"+side, "Forearm"+side, x, .866, -.124)
        x = .094*sign
        bone("Thigh"+side, "Pelvis", x, .91, -.40)
        bone("Shin"+side, "Thigh"+side, x, .51, -.365)
        bone("Foot"+side, "Shin"+side, x, .145, -.145)
    bpy.ops.object.mode_set(mode='OBJECT')
    bpy.context.view_layer.update()
    for obj in list(scene.objects):
        if obj.type != 'MESH':
            continue
        world = obj.matrix_world.copy()
        n = obj.name
        side = "R" if world.translation.x > 0 else "L"
        if n.startswith(("BootBody","RubberSole")): joint = "Foot"+side
        elif n.startswith(("BaggyShin","BootShaft","AnkleSeal")): joint = "Shin"+side
        elif n.startswith("BaggyThigh"): joint = "Thigh"+side
        elif n.startswith(("SleeveFold","MechanicalGuard","WristSeal")): joint = "Forearm"+side
        elif n.startswith(("Sleeve","BiohazardShoulder")): joint = "Arm"+side
        elif n.startswith(("Finger","Glove","Thumb")): joint = "Hand"+side
        elif n.startswith(("Hip","Buckle","Tool","Pouch")): joint = "Pelvis"
        elif n in ("HoodCloth","Ferrule","Canister","Lip","Mesh") or (world.translation.z > 1.50 and n!="FlexibleBreathingHose"): joint = "Head"
        else: joint = "Chest"
        obj.parent = rig
        obj.parent_type = 'BONE'
        obj.parent_bone = joint
        obj.matrix_world = world
    rig.animation_data_create()
    return rig


# Metres, positive forward. Match the controller during stance, then return
# the heel with cubic tangents (metres or degrees per frame).
travel = 5.2 / fps
swing = [
    (7, -.368, 0, -24, -.071, 0, -9),
    (10, -.53, .117, -48, -.036, .056, -6),
    (13, -.48, .225, -55, .052, .018, 2),
    (16, -.145, .192, -32, .157, -.023, 10),
    (19, .243, .156, -6, .126, -.021, 6),
    (21, .398, .102, 6, .024, -.04, 1),
    (23, .392, .039, 3, -.05, -.044, -3),
    (24, .315, 0, 0, -travel, 0, 0)]


def stride(t, hip):
    if t <= 7:
        roll = max(0, t-3)/4
        pitch = -24*roll**1.5
        angle = math.radians(pitch)
        # Rock onto a stationary toe rather than rotating about the ankle.
        x = .315-travel*t + .181*(1-math.cos(angle)) - .145*math.sin(angle)
        clearance = 0
    else:
        x,clearance,pitch = hermite(swing,t)
    phase = math.cos((t+1)*math.tau/24)
    return (*solve_leg(x,clearance,pitch,hip),-12-35*phase,51-12*phase)


def hermite(points,t):
    a,b = next((a,b) for a,b in zip(points,points[1:]) if a[0]<=t<=b[0])
    dt = b[0]-a[0]
    u = (t-a[0])/dt
    return [
        a[i]+(b[i]-a[i])*u*u*(3-2*u)
        +dt*u*(1-u)*((1-u)*a[i+3]-u*b[i+3]) for i in (1,2,3)]


def solve_leg(x,clearance,pitch,hip):
    angle = math.radians(pitch)
    ankle = clearance+.145*math.cos(angle)-.043*math.sin(angle)+.138*abs(math.sin(angle))
    down = .91+hip-ankle
    # Two-link leg solve. Keep a small bend even at maximum extension.
    knee = math.acos(min(.998,(x*x+down*down-.4**2-.365**2)/(2*.4*.365)))
    thigh = math.atan2(x,down)+math.atan2(.365*math.sin(knee),.4+.365*math.cos(knee))
    return math.degrees(thigh),-math.degrees(knee),pitch+math.degrees(knee-thigh)


# A 0.75 m step at 2 m/s. Each 18-frame step has three frames of double support.
walk_speed = 2.0
walk_step = walk_speed/fps
walk_return = [
    (21,-.400,0,-36,-.012,0,-6),
    (24,-.381,.042,-45,.034,.016,2),
    (28,-.105,.065,-25,.093,-.008,7),
    (31,.157,.045,-4,.075,-.003,7),
    (34,.326,.030,11,.022,-.016,2),
    (36,.318,0,12,-.0417,-.01,0)]


def walk(t, hip):
    if t <= 21:
        pitch = 12*max(0,1-t/4)**2-36*(max(0,t-12)/9)**2
        angle = math.radians(pitch)
        pivot = -.095 if pitch>0 else .181
        x = .35-walk_step*t+pivot*(1-math.cos(angle))-.145*math.sin(angle)
        clearance = 0
    else:
        x,clearance,pitch = hermite(walk_return,t)
    thigh,shin,foot = solve_leg(x,clearance,pitch,hip)
    phase = math.tau*t/36
    return (thigh,shin,foot,-7-19*math.cos(phase-.16),23-8*math.cos(phase-.45))


def walk_hip(phase):
    return -.038-.022*math.cos(2*phase-.38)


# Backward steps start at the toe and finish at the heel. The ankle travels
# forward relative to the pelvis during support so the boot stays planted.
def backstep(t, hip, low):
    step = (1.0 if low else 1.4)/fps
    roll = .48 if low else 1.0

    def contact(f):
        pitch = roll*(-24*max(0,1-f/7)**2+10*(max(0,f-18)/6)**2)
        angle = math.radians(pitch)
        pivot = -.095 if pitch>0 else .181
        x = (f-12)*step+pivot*(1-math.cos(angle))-.145*math.sin(angle)
        return x,pitch

    if t <= 24:
        x,pitch = contact(t)
        clearance = 0
    else:
        end,heel = contact(24)
        start,toe = contact(0)
        x,clearance,pitch = hermite([
            (24,end,0,heel,.018*roll,0,3*roll),
            (27,11.2*step,.035,10*roll,-.85*step,.012,-2*roll),
            (32,0,.054,-8*roll,-2.75*step,-.002,-5*roll),
            (37,-9.9*step,.024,-31*roll,-.55*step,-.010,0),
            (40,start,0,toe,.006,0,6*roll)],t)
    swing = math.cos(math.tau*(t-2)/40)
    arm = 6+8*swing if low else -7+15*swing
    return (*solve_leg(x,clearance,pitch,hip),arm,25+6*swing)


# Take-off, scissor at apex, then extend the boots in preparation for contact.
flight = [
    (0,-10,(33,-57,14,-33,40),(-14,-30,20,26,50)),
    (6,-10,(38,-43,-5,-32,31),(-18,-41,24,54,35)),
    (16,-12,(61,-84,8,-43,43),(-12,-58,30,52,48)),
    (23,-9,(53,-71,9,-35,40),(-6,-49,24,43,43)),
    (30,-5,(28,-27,0,-10,26),(1,-23,17,30,29)),
    (35,-4,(15,-14,0,2,18),(4,-9,5,14,23))]
landing = [
    (0,-4,flight[-1][2],flight[-1][3]),
    (3,-15,(38,-63,25,4,36),(25,-60,35,25,40)),
    (6,-12,(30,-51,21,1,29),(21,-47,26,16,32)),
    (10,-4,(8,-14,6,-5,18),(5,-12,7,-3,18))]


def key(rig, frame, pitch, left, right, twist=0, lift=0, shift=0):
    angles = {"Chest": (pitch, twist, twist*.22), "Head": (-pitch, -twist, -twist*.22)}
    for side, sign, values in [('L',-1,left),('R',1,right)]:
        thigh, shin, foot, arm, elbow = values
        angles["Thigh"+side] = (thigh,0,sign*2-math.degrees(shift/.74))
        angles["Shin"+side] = (shin,0,0)
        angles["Foot"+side] = (foot,-sign*4,-sign*2+math.degrees(shift/.74))
        angles["Arm"+side] = (arm,0,sign*9)
        angles["Forearm"+side] = (elbow,0,0)
        angles["Hand"+side] = (-6,sign*58,0)
    for b in rig.pose.bones:
        x,y,z = map(math.radians,angles.get(b.name,(0,0,0)))
        rotation = Matrix.Rotation(y,3,'Y') @ Matrix.Rotation(x,3,'X') @ Matrix.Rotation(z,3,'Z')
        basis = b.bone.matrix_local.to_3x3().transposed() @ axes
        b.rotation_quaternion = (basis @ rotation @ basis.transposed()).to_quaternion()
        b.keyframe_insert("rotation_quaternion",frame=frame)
        if b.name == "Pelvis":
            b.location = basis @ Vector((shift,lift,0))
            b.keyframe_insert("location",frame=frame)


def author(rig):
    for title in ("walk","backstep","crouch_back","run","jump","land"):
        action = bpy.data.actions.new(title)
        action.use_fake_user = True
        rig.animation_data.action = action
        if title == "walk":
            for f in range(37):
                phase = f*math.tau/36
                hip = walk_hip(phase)
                key(rig,f,-4-.85*math.sin(2*phase),walk(f%36,hip),walk((f+18)%36,hip),
                    4*math.cos(phase),hip,-.021*math.sin(phase))
        elif title in ("backstep","crouch_back"):
            low = title == "crouch_back"
            for f in range(41):
                phase = f*math.tau/40
                hip = (-.344 if low else -.038)-.018*math.cos(2*phase)
                key(rig,f,-15 if low else -4,backstep(f%40,hip,low),backstep((f+20)%40,hip,low),
                    -3*math.cos(phase),hip,-.017*math.sin(phase))
        elif title == "run":
            for i in range(25):
                phase = i*math.tau/24
                hip = -.093-.027*math.sin(phase*2)
                key(rig,i,-10-2*math.sin(2*phase-.5),stride(i%24,hip),
                    stride((i+12)%24,hip),-6*math.cos(phase),hip)
        else:
            for f,p,l,r in flight if title=="jump" else landing:
                key(rig,f,p,l,r,lift=0 if title=="jump" else {0:-.01,3:-.11,6:-.068,10:-.005}[f])
        for curve in action.fcurves:
            for k in curve.keyframe_points:
                k.handle_left_type = k.handle_right_type = 'AUTO_CLAMPED'


def sample(rig):
    clips = {}
    for name in ("walk","backstep","crouch_back","run","jump","land"):
        action = bpy.data.actions[name]
        rig.animation_data.action = action
        frames = []
        for f in range(int(action.frame_range[1])+1):
            scene.frame_set(f)
            pose = {}
            for b in rig.pose.bones:
                if b.name == 'Head': continue  # Godot controls gaze.
                basis = b.bone.matrix_local.to_3x3().transposed() @ axes
                q = (basis.transposed() @ b.matrix_basis.to_3x3() @ basis).to_quaternion()
                pose[b.name] = [round(v,6) for v in (q.x,q.y,q.z,q.w)]
                if b.name == "Pelvis": offset = basis.transposed() @ b.location
            frames.append(dict(time=f/fps,hip=round(offset.y,6),pose=pose))
            if name in ("walk","backstep","crouch_back"):
                frames[-1]["shift"] = round(offset.x,6)
        clips[name] = frames
    (src/"motion.json").write_text(json.dumps(clips,separators=(',',':')),encoding='utf8')


if '--export' in sys.argv:
    sample(bpy.data.objects['Motion'])
else:
    scene.render.fps = fps
    rig = build_rig()
    author(rig)
    sample(rig)
    rig.animation_data.action = bpy.data.actions["run"]
    scene.frame_start, scene.frame_end = 0,23
    scene.frame_set(0)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(src/"Reclaimer_Motion.blend"))
