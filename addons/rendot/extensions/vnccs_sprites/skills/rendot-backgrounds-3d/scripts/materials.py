"""Paint, glaze and caster-driven contact from the illustration setup."""
from contextlib import contextmanager

import bpy
from illustration import rgb

B = bpy.data
label = 'Illustration'


@contextmanager
def without_contacts(materials):
    """Bypass preview-only shadow mixers during a synchronous bake or export."""
    restore = []
    try:
        for material in set(materials):
            tree = material.node_tree if material else None
            if not tree:
                continue
            for node in tree.nodes:
                if node.type != 'MIX_SHADER' or node.label != 'Cast shadow':
                    continue
                original = node.inputs[1].links[0].from_socket
                for link in list(node.outputs[0].links):
                    dest = link.to_socket
                    restore.append((tree, node.outputs[0], dest))
                    tree.links.new(original, dest)
        bpy.context.view_layer.update()
        yield
    finally:
        # Mixers can be chained, so unwind changes in reverse link order.
        for tree, source, dest in reversed(restore):
            tree.links.new(source, dest)
        bpy.context.view_layer.update()


def painted(name, key, image=None, shadow=.17, gloss=0):
 """Build a fresh shader. Use a six-digit sRGB fallback and a packed sRGB image."""
 im=image
 tex=image is not None
 m=B.materials.new(name);m.diffuse_color=rgb(key)
 t=m.node_tree;t.nodes.clear()
 def add(kind,x,y):
  a=t.nodes.new('ShaderNode'+kind);a.location=x,y;return a
 def wire(dest,i,s):
  if isinstance(s,bpy.types.NodeSocket):t.links.new(s,dest.inputs[i])
  else:dest.inputs[i].default_value=s
 base=rgb(key)
 if tex:
  q=add('TexImage',-700,220);q.image=im;q.extension='EXTEND';q.label='Paint • source UV';base=q.outputs[0];t.nodes.active=q
 a=add('Emission',-285,230);wire(a,0,base);wire(a,1,1.)
 b=add('BsdfDiffuse',-285,20);wire(b,0,base);wire(b,1,.12)
 c=add('MixShader',-40,220);wire(c,0,shadow);wire(c,1,a.outputs[0]);wire(c,2,b.outputs[0])
 if gloss:
  g=add('BsdfAnisotropic',-50,-100);wire(g,0,(.97,.88,1.,1));wire(g,'Roughness',.105)
  d=add('MixShader',175,200);wire(d,0,gloss);wire(d,1,c.outputs[0]);wire(d,2,g.outputs[0]);c=d
 out=add('OutputMaterial',450,220);wire(out,0,c.outputs[0])
 if hasattr(m,'cycles') and hasattr(m.cycles,'emission_sampling'):m.cycles.emission_sampling='NONE'
 return m

def put(t,n,i,k):
 if isinstance(k,bpy.types.NodeSocket):t.links.new(k,n.inputs[i])
 elif k is not None:n.inputs[i].default_value=k
def nd(t,ty,x,y,description=''):
 n=t.nodes.new('ShaderNode'+ty);n.location=x,y;n.label=description
 return n
def fmath(t,op,x,y,a,b=None):
 n=nd(t,'Math',x,y);n.operation=op
 put(t,n,0,a);put(t,n,1,b);return n.outputs[0]
def vec(t,op,x,y,a,b=None):
 n=nd(t,'VectorMath',x,y);n.operation=op
 put(t,n,0,a);put(t,n,1,b);return n.outputs['Value' if op in ['LENGTH','DOT_PRODUCT'] else 'Vector']
def ramp(t,x,y,a,lo,hi,v0,v1):
 n=nd(t,'MapRange',x,y,'Feather');n.interpolation_type='SMOOTHSTEP'
 for i,b in enumerate((a,lo,hi,v0,v1)):put(t,n,i,b)
 return n.outputs[0]
def target(m):
 t=m.node_tree
 return next(n for n in t.nodes if n.type=='OUTPUT_MATERIAL' and n.is_active_output)
def shade(mats,name,color,areas):
 """Still-preview mask. Use without_contacts for baking and capture."""
 if not mats:raise ValueError(name)
 g=B.node_groups.new(label+' • '+name,'ShaderNodeTree')
 g.interface.new_socket(name='Tone',in_out='OUTPUT',socket_type='NodeSocketFloat')
 weights=[]
 for j,(caster,center,hx,hy,r,soft,amt,axes) in enumerate(areas):
  y=-450*j
  coord=nd(g,'TexCoord',-1750,y,caster.name);coord.object=caster
  dim=tuple(1. if ax in axes else 0. for ax in 'xyz')
  size=tuple((hx if ax==axes[0] else hy) if ax in axes else 0 for ax in 'xyz')
  if axes=='xz':dim=(1.,1.,1.);size=(hx,.18,hy)
  a=vec(g,'SUBTRACT',-1510,y,coord.outputs['Object'],center)
  a=vec(g,'MULTIPLY',-1300,y,a,dim)
  if r=='ellipse':
   a=vec(g,'MULTIPLY',-1090,y,a,tuple(1/e if e>0 else 0 for e in size))
   radius=1;soft=soft/min(hx,hy)
  else:
   a=vec(g,'ABSOLUTE',-1080,y,a)
   a=vec(g,'SUBTRACT',-870,y,a,tuple(max(k-r,0) for k in size))
   a=vec(g,'MAXIMUM',-660,y,a,(0.,0.,0.))
   radius=r
  a=vec(g,'LENGTH',-430,y,a)
  weights.append(ramp(g,-210,y,a,radius-soft,radius+soft,amt,0.))
 w=weights[0]
 for i,b in enumerate(weights[1:]):w=fmath(g,'MAXIMUM',40+180*i,-240*(i+1),w,b)
 end=g.nodes.new('NodeGroupOutput');end.location=(200+180*len(weights),-190*(len(weights)-1));put(g,end,0,w)
 for m in mats:
  t=m.node_tree;out=target(m);shader=out.inputs['Surface'].links[0].from_socket
  x=out.location.x;y=out.location.y
  n=nd(t,'Group',x-56,y+322,name);n.node_tree=g
  e=nd(t,'Emission',x-60,y-95,'Painted umbra');put(t,e,0,rgb(color))
  mx=nd(t,'MixShader',x+185,y+60,'Cast shadow');put(t,mx,0,n.outputs[0]);put(t,mx,1,shader);put(t,mx,2,e.outputs[0]);put(t,out,'Surface',mx.outputs[0]);out.location=(x+408,y)
 return g
