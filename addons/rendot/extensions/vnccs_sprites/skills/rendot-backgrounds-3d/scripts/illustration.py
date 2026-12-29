"""Blender 5.3 depth, normal and tonal edge compositor."""
import bpy
B=bpy.data
def rgb(h):
 return tuple(((x/255+.055)/1.055)**2.4 if x>10 else x/3294.6 for x in bytes.fromhex(h))+(1.,)
def ink(s, debug=False, density=.83, color='201627', distance=30.):
 v=s.view_layers[0]
 v.use_pass_z=True;v.use_pass_normal=True
 s.render.use_compositing=True;s.render.compositor_device='CPU'
 s.render.use_freestyle=False
 s.cycles.filter_width=1.10
 s.cycles.pixel_filter_type='BLACKMAN_HARRIS'
 s.cycles.samples=max(s.cycles.samples,36);s.cycles.use_denoising=True
 s.eevee.taa_samples=32
 for e in list(s.compositor_effects):
  if e.name=='Illustration':s.compositor_effects.remove(e)
 tree=B.node_groups.new(s.name.split()[0]+' | Ink and colour','CompositorNodeTree')
 tree.interface.new_socket(name='Image',in_out='OUTPUT',socket_type='NodeSocketColor')
 def node(k,x,y,name):
  n=tree.nodes.new(k);n.location=(x,y);n.label=name;n.width=155;return n
 def link(n,k,f):
  if isinstance(f,bpy.types.NodeSocket):tree.links.new(f,n.inputs[k])
  else:n.inputs[k].default_value=f
 def val(op,a,b,x,y,title='',clamp=False):
  n=node('ShaderNodeMath',x,y,title);n.operation=op;n.use_clamp=clamp;link(n,0,a)
  if b is not None:link(n,1,b)
  return n.outputs[0]
 def limit(c,lo,hi,x,y,title):
  n=node('ShaderNodeMapRange',x,y,title);n.clamp=True
  for i,f in enumerate([c,lo,hi,0.,1.]):link(n,i,f)
  return n.outputs[0]
 def mix(a,b,fac,x,y,title,op='MIX'):
  n=node('ShaderNodeMix',x,y,title);n.data_type='RGBA';n.blend_type=op;n.clamp_factor=False
  link(n,0,fac);link(n,6,a);link(n,7,b)
  return n.outputs[2]
 def filt(c,mode,fac,x,y,title):
  n=node('CompositorNodeFilter',x,y,title);link(n,0,c);link(n,1,fac);link(n,2,mode)
  return n.outputs[0]
 def blur(c,r,x,y,title):
  n=node('CompositorNodeBlur',x,y,title);link(n,0,c);link(n,1,(r,r));return n.outputs[0]
 def dist(a,b,x,y,title):
  n=node('ShaderNodeVectorMath',x,y,title);n.operation='DISTANCE'
  link(n,0,a);link(n,1,b);return n.outputs[1]
 rl=node('CompositorNodeRLayers',-1960,550,'Camera');rl.scene=s;rl.layer=v.name
 image=rl.outputs['Image'];normal=rl.outputs['Normal'];depth=rl.outputs['Depth']
 z=val('MINIMUM',depth,distance,-1700,40,'Scene range')
 lo=filt(z,'Soften',1.,-1480,40,'Neighbour depth')
 dz=val('SUBTRACT',lo,z,-1250,32,'Step')
 az=val('ABSOLUTE',dz,None,-1050,32)
 rel=val('DIVIDE',az,z,-850,32,'Distance compensation')
 outer=limit(rel,.008,.018,-619,67,'Contour')
 thin=limit(rel,.00165,.009,-628,-709,'Small relief')
 pack=node('ShaderNodeVectorMath',-1710,-330,'Encode normals');pack.operation='MULTIPLY_ADD';link(pack,0,normal);link(pack,1,(.5,.5,.5));link(pack,2,(.5,.5,.5))
 normal=pack.outputs[0]
 nn=filt(normal,'Soften',1.,-1480,-328,'Neighbour normals')
 dn=dist(normal,nn,-1210,-327,'Plane break')
 core=limit(dn,.041,.165,-965,-327,'Creases')
 detail=val('MULTIPLY',core,.58,-613,-315,'Nib pressure')
 variation=limit(dn,.006,.042,-960,-696,'Reject grazing noise')
 local=val('MINIMUM',thin,variation,-416,-690,'Relief line')
 pressure=val('MAXIMUM',local,detail,-401,-324,'Modelled folds')
 line=val('MAXIMUM',outer,pressure,-395,27,'Ink mask')
 aa=node('CompositorNodeAntiAliasing',-168,35,'Clean diagonal')
 link(aa,0,line);link(aa,1,.055)
 line=filt(aa.outputs[0],'Soften',.16,20,-112,'Nib edge')
 y=node('CompositorNodeRGBToBW',-1470,475,'Luminous value');link(y,0,image)
 value=val('SQRT',y.outputs[0],None,-1255,475,'Perceptual tone')
 diff=val('SUBTRACT',filt(value,'Soften',1.,-1030,477,'Fine brush'),value,-818,479)
 shade=limit(diff,.022,.117,-597,475,'Dry edges')
 shade=val('MULTIPLY',shade,.47,-374,470,'Interior lines')
 mark=val('MAXIMUM',line,shade,72,220,'Contour and accent')
 if rl.outputs.get('Ceramic') and rl.outputs['Ceramic'].enabled:
  ceramic=val('MULTIPLY',rl.outputs['Ceramic'],.985,-188,-671,'Tile seams')
  mask=val('SUBTRACT',1.,ceramic,15,-503,'Keep the grout fine')
  mark=val('MULTIPLY',mark,mask,266,194,'Selective line')
 mark=val('MULTIPLY',mark,density,473,250,'Ink density')
 sharp=filt(image,'Diamond Sharpen',.08,-340,922,'Texture definition')
 fb=blur(sharp,3,0,935,'Low frequencies')
 grade=mix(sharp,fb,-.19,260,909,'Local contrast')
 blend=mix(grade,rgb(color),mark,738,639,'Mulberry ink')
 output=node('NodeGroupOutput',989,635,'Illustration')
 link(output,0,blend if not debug else mark)
 s.compositor_effects.new('Illustration').node_group=tree
 return tree


def enable_preview():
    """Set up the interactive viewport only on explicit request."""
    screen = bpy.context.screen
    if not screen:
        return
    for area in screen.areas:
        if area.type == 'VIEW_3D':
            sh = area.spaces.active.shading
            sh.type = 'MATERIAL'
            sh.use_scene_lights = True
            sh.use_scene_world = True
            sh.use_compositor = 'ALWAYS'
