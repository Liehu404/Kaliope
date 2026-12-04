"""Build the four articulated stage performers. Run in Blender's background Python."""
import math
from pathlib import Path
import bpy
from mathutils import Vector, Matrix

OUT = Path(__file__).resolve().parents[1] / "assets/band"
def co(x,y,z): return (x,-z,y)
def obj(name, mesh, parent=None):
    o=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(o)
    o.parent=parent
    return o

def joint(name, parent=None, at=(0,0,0)):
    o=obj(name,None,parent)
    o.location=co(*at)
    return o

def material(name,rgb):
    m=bpy.data.materials.new(name)
    m.diffuse_color=(*rgb,1)
    return m

def surf(name,verts,faces,mat,parent):
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata([co(*v) for v in verts],[],faces)
    mesh.materials.append(mat)
    mesh.update()
    if name in ("Face","Neck","Ear","Upper_arm","Radius","Palm","Hair_cap","Curl","Sleeve","Trouser","Jacket"):
        for poly in mesh.polygons:
            if poly.loop_total <= 4:
                poly.use_smooth = True
    o=obj(name,mesh,parent)
    return o

def loft(name, rings, mat, parent, segments=12):
    # ring = vertical position, horizontal/depth radii and center offsets
    v=[]; f=[]
    for y,rx,rz,x,z in rings:
        for i in range(segments):
            a=2*math.pi*i/segments+math.pi/segments
            v.append((x+rx*math.cos(a),y,z+rz*math.sin(a)))
    for j in range(len(rings)-1):
        for i in range(segments):
            k=j*segments+i; nxt=j*segments+(i+1)%segments
            f.append((k,k+segments,nxt+segments,nxt))
    f.append(tuple(range(segments)))
    f.append(tuple(reversed(range(len(v)-segments,len(v)))))
    return surf(name,v,f,mat,parent)

def bulb(name,at,radii,mat,parent,n=12):
    x,y,z=at;rx,ry,rz=radii
    rings=[]
    for k in range(9):
        a=-math.pi/2 + math.pi*k/8
        rings.append((y+ry*math.sin(a),max(.001,rx*math.cos(a)),max(.001,rz*math.cos(a)),x,z))
    return loft(name,rings,mat,parent,n)

def plate(name,polygon,back,front,mat,parent):
    n=len(polygon)
    v=[(x,y,d) for d in (back,front) for x,y in polygon]
    f=[tuple(reversed(range(n))),tuple(range(n,2*n))]
    for i in range(n):
        j=(i+1)%n;f.append((i,j,j+n,i+n))
    return surf(name,v,f,mat,parent)

def stripe(name, pts, mat, parent):
    return surf(name,pts,[tuple(range(len(pts)))],mat,parent)

def beam(name,a,b,r,mat,parent):
    v=Vector(co(*a)); w=Vector(co(*b))
    bpy.ops.mesh.primitive_cylinder_add(vertices=8,radius=r,depth=(w-v).length)
    o=bpy.context.object;o.name=name;o.parent=parent;o.location=(v+w)/2
    o.rotation_euler=(w-v).to_track_quat('Z','Y').to_euler()
    o.data.materials.append(mat)

def limb(parent,who,side,cloth,skin,trim):
    # Each sleeve and its cuff follow the same shoulder joint. The two bones
    # point down their local Y axes. Runtime two-link IK drives the pick/sticks.
    sign=-1 if side=='R' else 1
    upper=joint('Upper'+side,parent,(sign*.44,2.38,0))
    loft('Sleeve',[(0.105,.13,.14,0,0),(.02,.215,.185,0,0),(-.10,.206,.19,0,0),
        (-.29,.166,.145,0,0),(-.36,.151,.14,0,0)],cloth,upper)
    loft('Hem',[(-.32,.16,.146,0,0),(-.365,.155,.146,0,0)],trim,upper)
    loft('Upper_arm',[(-.31,.112,.112,0,0),(-.52,.087,.095,0,0)],skin,upper)
    lower=joint('Fore'+side,upper,(0,-.52,0))
    loft('Radius',[(.085,.084,.08,0,0),(0,.108,.105,0,0),(-.14,.113,.108,0,.01),
        (-.41,.071,.067,0,0),(-.48,.07,.058,0,0)],skin,lower)
    loft('Wristband',[(-.37,.077,.074,0,0),(-.426,.073,.072,0,0)],trim,lower)
    hand=joint('Hand'+side,lower,(0,-.48,0))
    bulb('Palm',(0,-.046,.015),(.091,.116,.055),skin,hand)
    for i in range(4):
        x=(i-1.5)*.039
        end=-.17 + abs(i-1.4)*.020
        beam('Finger',(x,-.07,.036),(x*1.13,end,.064),.021,skin,hand)
    beam('Thumb',(-sign*.045,-.028,.023),(-sign*.104,-.091,.085),.030,skin,hand)
    if who=='drummer':
        beam('Stick',(0,-.11,-.14),(0,-.12,.62),.016,trim,hand)

def character(who):
    bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
    skin=material('Skin',(.18,.21,.23));cloth=material('Cloth',(.08,.10,.11))
    hair=material('Hair',(.024,.03,.042));trim=material('Trim',(.27,.30,.30))
    root=joint('PlayerRig')
    for sign in [-1,1]:
        hip=sign*.205
        foot=sign*(.54 if who in ('guitar','bass') else .34)
        knee=hip*.42+foot*.58
        # Low slung trousers taper at the ankle; each leg has its own stance.
        loft('Trouser',[(.16,.13,.14,foot,.07*sign),(.30,.16,.15,foot,.055*sign),
            (.37,.19,.18,foot,.052*sign),(.62,.155,.165,knee,.09),(.77,.203,.192,knee,.13),
            (1.04,.216,.211,hip*.55+knee*.45,.035),(1.43,.226,.212,hip,0),(1.51,.165,.15,hip,0)],cloth,root)
        loft('Boot',[(.026,.19,.28,foot,.115*sign+.095),(.082,.195,.285,foot,.115*sign+.095),
            (.15,.186,.27,foot,.115*sign+.104),(.21,.149,.182,foot,.08*sign+.040),
            (.32,.134,.133,foot,.07*sign)],hair,root)
        loft('Sole',[(.015,.195,.28,foot,.115*sign+.095),(.061,.198,.288,foot,.115*sign+.095)],trim,root)
    body=joint('Torso',root)
    loft('Jacket',[(1.36,.38,.22,.01,0),(1.48,.399,.24,.005,0),(1.69,.34,.225,0,-.02),
        (1.89,.355,.226,0,-.018),(2.15,.465,.253,.01,-.01),(2.32,.50,.254,.015,0),
        (2.43,.436,.208,.012,-.02),(2.5,.226,.14,0,-.01)],cloth,body,14)
    if who in ('guitar','bass'):
        # Split asymmetrical coat tails and folded revers make the outline read in silhouette.
        for side in [-1,1]:
            poly=[(.08*side,1.75),(.38*side,1.67),(.55*side,.84 if side<0 else 1.05),(.22*side,1.06)]
            plate('Jacket_tail',poly,-.19,-.12,cloth,body)
        stripe('Lapel_R',[(-.26,2.48,.1),(-.39,2.29,.147),(-.22,2.22,.228),
                          (-.28,2.11,.218),(-.04,1.89,.240)],trim,body)
        stripe('Lapel_L',[(.24,2.47,.105),(.34,2.31,.187),(.17,2.23,.247),(.08,2.02,.25)],trim,body)
        stripe('Guitar_strap',[(-.38,2.39,.163),(-.27,2.43,.198),(.32,1.55,.265),(.21,1.50,.252)],hair,body)
    else:
        loft('Waistband',[(1.35,.377,.22,0,0),(1.48,.395,.235,0,0)],hair,body)
    loft('Collar',[(2.41,.206,.159,0,0),(2.55,.174,.14,0,.016),(2.61,.137,.116,0,.011)],trim,body)
    head=joint('Head',body,(0,2.5,0))
    loft('Neck',[(-.025,.135,.123,0,0),(.212,.117,.116,0,.025)],skin,head)
    loft('Face',[(.094,.065,.078,0,.089),(.14,.14,.143,0,.078),(.22,.207,.166,0,.044),
        (.300,.224,.198,0,.054),(.405,.237,.206,0,.032),(.526,.224,.201,0,.004),
        (.63,.163,.172,0,-.011),(.67,.065,.085,0,-.01)],skin,head,14)
    surf('Nose',[(-.046,.335,.237),(.046,.335,.237),(0,.395,.233),(0,.291,.296),(.04,.282,.239),(-.035,.281,.24)],
         [(0,2,3),(2,1,3),(1,4,3),(3,4,5),(5,0,3)],skin,head)
    for sign in [-1,1]:bulb('Ear',(sign*.224,.313,-.002),(.048,.074,.054),skin,head)
    loft('Hair_cap',[(.31,.221,.171,0,-.052),(.45,.256,.232,-.005,-.017),
         (.565,.251,.227,-.019,-.04),(.677,.208,.179,-.019,-.055),(.723,.093,.098,-.04,-.063)],hair,head)
    if who in ('guitar','keys'):
        for side in [-1,1]:
            lens=[(.019,.405),(.204,.435),(.213,.380),(.178,.327),(.076,.335),(.040,.361)]
            polygon=[(side*x,y) for x,y in lens]
            plate('Visor',polygon,.205,.239,hair,head)
            beam('Temple',(side*.20,.410,.23),(side*.235,.387,-.022),.014,hair,head)
        beam('Bridge',(-.04,.397,.242),(.04,.397,.242),.013,hair,head)
    if who=='guitar':
        plate('Swept_fringe',[(-.239,.43),(-.307,.60),(-.423,.643),(-.309,.728),
            (-.401,.769),(-.238,.785),(-.142,.849),(.046,.796),(.165,.689),(.245,.635),
            (.259,.478),(.183,.507),(.135,.399),(.081,.511),(-.044,.566),(-.164,.53)],-.08,.173,hair,head)
        for k in range(3):
            x=-.26+.08*k
            surf('Forelock',[(x,.689,.183),(x+.108,.746,.119),(x+.142,.594,.205),(x+.037,.470-k*.018,.215)],
                 [(0,1,2),(0,2,3)],hair,head)
        for i in range(3):
            x=-.19+.073*i
            plate('Nape_lock',[(x,.43),(x-.08,.49),(x-.06,.11-i*.035),(x+.050,.26)],-.189,-.12,hair,head)
    elif who=='bass':
        bulb('Topknot',(-.095,.739,-.16),(.202,.168,.17),hair,head)
        for i in range(4):bulb('Braid',(-.17-i*.036,.49-i*.119,-.188),(.12-i*.016,.155,.10),hair,head)
    elif who=='drummer':
        for i in range(13):
            a=math.tau*i/13
            bulb('Curl',(.19*math.cos(a),.57+.043*math.sin(3*a),.17*math.sin(a)-.045),(.126,.135,.125),hair,head,9)
        for sign in [-1,1]:bulb('Phones',(sign*.249,.38,0),(.065,.108,.098),trim,head)
    else:
        bulb('Beret',(-.055,.629,-.035),(.327,.14,.247),cloth,head)
        bulb('Hat_band',(0,.53,-.014),(.25,.057,.219),hair,head)
    for side in ['L','R']:limb(body,who,side,cloth,skin,trim)
    # Batch rigid surfaces per joint. The named joint hierarchy remains freely poseable in Godot.
    for node in [o for o in list(bpy.context.scene.objects) if o.type=='EMPTY']:
        kids=[c for c in node.children if c.type=='MESH']
        if len(kids)>1:
            bpy.ops.object.select_all(action='DESELECT')
            for c in kids:c.select_set(True)
            bpy.context.view_layer.objects.active=kids[0];bpy.ops.object.join()
        if kids:kids[0].name=node.name+'_mesh'
    bpy.ops.export_scene.gltf(filepath=str(OUT/(who+'.glb')),export_format='GLB',export_yup=True,export_animations=False)

if __name__ == '__main__':
    for role in ['guitar','bass','drummer','keys']:character(role)
