"""Blender authoring source for Kaliope's stage instruments."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).parent))
from model_band import *
def clear():
    bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
def box(name,center,size,mat,root):
    x,y,z=center;w,h,d=size
    return plate(name,[(x-w/2,y-h/2),(x+w/2,y-h/2),(x+w/2,y+h/2),(x-w/2,y+h/2)],z-d/2,z+d/2,mat,root)
def finish(root,name):
    parts=[n for n in root.children if n.type=='MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for n in parts:n.select_set(True)
    bpy.context.view_layer.objects.active=parts[0];bpy.ops.object.join()
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),export_format='GLB',export_yup=True,export_animations=False)
def guitar(bass=False):
    clear();root=joint('Instrument')
    paint=material('Enamel',(.74,.18,.08));white=material('Ivory',(.83,.76,.58));black=material('Rubber',(.02,.025,.041));chrome=material('Steel',(.40,.46,.5));wood=material('Maple',(.48,.29,.13))
    outline=[(-.57,-.03),(-.54,-.20),(-.47,-.31),(-.32,-.38),(-.15,-.37),(.01,-.32),(.165,-.29),(.31,-.33),(.43,-.28),(.50,-.21),(.43,-.19),(.32,-.2),(.25,-.13),(.28,-.058),(.37,.01),(.41,.092),(.44,.21),(.55,.287),(.52,.332),(.42,.324),(.31,.25),(.19,.165),(.047,.16),(-.075,.225),(-.25,.295),(-.404,.269),(-.516,.169)]
    if bass:outline=[(x*1.05,y*.83) for x,y in outline]
    plate('Binding',[(x*1.017,y*1.029) for x,y in outline],-.08,.074,white,root)
    plate('Body',outline,.073,.087,paint,root)
    plate('Pickguard',[(-.24,-.22),(.08,-.21),(.26,-.14),(.19,-.052),(.24,.115),(.06,.111),(-.05,.04),(-.19,.06)],.088,.097,white,root)
    length=1.36 if bass else 1.19
    plate('Neck',[(.19,-.071),(length,-.048),(length,.048),(.19,.071)],-.005,.086,wood,root)
    plate('Fretboard',[(.18,-.069),(length,-.047),(length,.047),(.18,.069)],.086,.105,black,root)
    plate('Headstock',[(length-.025,-.053),(length+.22,-.069),(length+.297,.002),(length+.267,.083),(length+.11,.12),(length+.024,.057)],.011,.100,wood,root)
    for i in range(20):
        x=length-(length-.20)*(1-2**(-i/12))/(1-2**(-19/12))
        box('Fret',(x,0,.109),(.008,.103+.03*i/19,.005),chrome,root)
        if i in (3,5,7,9,12,15,17):bulb('Dot',(x+.023,0,.114),(.011,.011,.004),white,root,8)
    for x in [-.17,.01,.14]:
        box('Pickup',(x,0,.108),(.052,.167,.026),black,root)
    box('Bridge',(-.276,0,.112),(.087,.17,.046),chrome,root)
    for i in range(4 if bass else 6):
        n=3 if bass else 5;y=(i/n-.5)*.105
        beam('String',(-.273,y,.145),(length+.06,y*.68,.134),.004,white,root)
        x=length+.024+i*.035
        beam('Tuning_post',(x,.04,.07),(x,.148,.07),.011,chrome,root)
        bulb('Tuner',(x,.151,.07),(.029,.018,.019),white,root,8)
    for i in range(2):bulb('Tone',(-.22+i*.13,-.22,.115),(.034,.036,.033),black,root,10)
    finish(root,'electric_bass' if bass else 'electric_guitar')
def keys():
    clear();root=joint('Piano');red=material('Enamel',(.6,.17,.13));black=material('Rubber',(.02,.025,.04));cream=material('Ivory',(.8,.75,.62))
    box('Case',(0,-.03,0),(2.04,.17,.66),red,root)
    box('Recess',(0,.055,.05),(1.85,.05,.49),black,root)
    for i in range(21):
        x=(i-10)*.083
        box('Ivory',(x,.094,.153),(.079,.05,.345),cream,root)
        if i%7 not in (2,6) and i<20:box('Sharp',(x+.041,.145,.078),(.051,.077,.20),black,root)
    for i in range(10):bulb('Knob',(-.78+.077*i,.101,-.187),(.018,.027,.019),black,root,8)
    for side in [-1,1]:
        beam('Scissor',(side*.71,-1.38,.01),(-side*.52,-.12,.01),.044,black,root)
        beam('Foot',(side*.71,-1.38,-.23),(side*.71,-1.38,.23),.045,black,root)
    finish(root,'electric_keys')
def kit():
    clear();root=joint('Kit')
    skin=material('Ivory',(.8,.74,.57));shell=material('Enamel',(.65,.13,.09));steel=material('Steel',(.34,.4,.43));dark=material('Rubber',(.025,.035,.048));brass=material('Brass',(.76,.46,.095))
    def drum(name,x,y,z,r,h,tilt=0):
        d=joint(name,root,(x,y,z))
        # Godot rotation about X equals Blender X, facing +Z at 90 degrees.
        d.rotation_euler.x=math.radians(tilt)
        loft('Shell',[(-h/2,r*.98,r*.98,0,0),(h/2,r*.98,r*.98,0,0)],shell,d,32)
        for sign in [-1,1]:
            level=sign*h/2
            loft('Hoop',[(level-.021,r*1.025,r*1.025,0,0),(level+.021,r*1.025,r*1.025,0,0)],steel,d,32)
            loft('Head',[(level+sign*.022,r*.949,r*.949,0,0),(level+sign*.025,r*.949,r*.949,0,0)],skin,d,32)
        for i in range(8):
            a=i*math.tau/8
            beam('Tension',(r*math.cos(a),-h*.45,r*math.sin(a)),(r*math.cos(a),h*.45,r*math.sin(a)),.012,steel,d)
    drum('Kick',0,.61,.84,.60,.65,90)
    drum('Snare',-.49,1.34,.60,.344,.23,9)
    drum('Rack_tom',.16,1.54,.80,.307,.31,23)
    drum('Floor_tom',.72,1.01,.53,.39,.54)
    for x,y,z in [(-.96,1.99,.52),(.97,2.14,.65),(-.65,1.63,.17)]:
        beam('Stand',(x,.12,z),(x,y+.10,z),.019,steel,root)
        for i in range(3):
            a=math.tau*i/3;beam('Tripod',(x,.49,z),(x+.36*math.cos(a),.04,z+.36*math.sin(a)),.02,steel,root)
        radius=.36 if y<1.7 else .49
        loft('Cymbal',[(y-.013,radius,radius,x,z),(y+.017,radius*.85,radius*.85,x,z),(y+.055,radius*.26,radius*.26,x,z),(y+.11,.061,.061,x,z)],brass,root,40)
    bpy.ops.export_scene.gltf(filepath=str(OUT/'drum_kit.glb'),export_format='GLB',export_yup=True,export_animations=False)
for b in (False,True):guitar(b)
keys();kit()
