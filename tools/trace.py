#!/usr/bin/env python3
"""Dessine un combat vu de dessus, image par image (déplacements, contournements, projections).

Usage : trace.py <graine> <équipe A> <équipe B> <sortie.png> [début] [durée d'une vignette]
Exemple : tools/trace.py 7 Gorath,Kaien,Seraphine Nyx,Ignis,Lyra build/trace.png 0 2.5
"""
import sys, subprocess, collections, math, pathlib
from PIL import Image, ImageDraw, ImageFont
root = pathlib.Path(__file__).resolve().parent.parent
build = root / 'build'
build.mkdir(exist_ok=True)
seed, a, b, out = sys.argv[1:5]
start = float(sys.argv[5]) if len(sys.argv) > 5 else 0
window = float(sys.argv[6]) if len(sys.argv) > 6 else 2.5
subprocess.run([sys.executable,root/'tools/bundle.py',root/'default.project.json',root/'tests/trace.luau',build/'trace.bundle.luau'],check=True)
txt=subprocess.run(['luau','-O2','--codegen',str(build/'trace.bundle.luau'),'-a',seed,a,b],capture_output=True,text=True).stdout
F={};P=collections.defaultdict(list);E=[]
for l in txt.splitlines():
    k,_,r=l.partition('\t')
    if k=='F':
        i,t,*n=r.split('\t');F[int(i)]=(int(t),n[0],float(n[2]))
    elif k=='P':
        q=r.split(' ');P[int(q[1])].append((float(q[0]),float(q[2]),float(q[3]),float(q[4]),float(q[5]),q[6],float(q[7]),int(q[8])))
    elif k=='E':
        E.append(dict(x.split('=',1) for x in r.split('|')))
    elif k=='R': print('résultat',r)
cols={1:['#4aa3ff','#6fe3ff','#2f62d9'],2:['#ff6b5e','#ffb03b','#d6336c']}
idx={};c=collections.Counter()
for i,(t,n,_) in F.items(): idx[i]=cols[t][c[t]];c[t]+=1
W=430;H=430;N=4;M=4
img=Image.new('RGB',(W*N,(H+0)*M),'#10131a');d=ImageDraw.Draw(img)
font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',12)
sc=W/116
for k in range(N*M):
    t0=start+k*window;t1=t0+window;ox=(k%N)*W;oy=(k//N)*H
    tr=lambda x,z:(ox+W/2+x*sc,oy+H/2+z*sc)
    d.ellipse([ox+W/2-52*sc,oy+H/2-52*sc,ox+W/2+52*sc,oy+H/2+52*sc],outline='#333a4a')
    d.text((ox+6,oy+4),f'{t0:.1f}-{t1:.1f}s',fill='#aab',font=font)
    for e in E:
        t=float(e['T'])
        if not(t0<=t<t1):continue
        if e['K']=='Hit' and int(e['Flags'])<2048 and e['A']!=e['V']:
            pa=next((p for p in P[int(e['A'])] if p[0]>=t),None);pv=next((p for p in P[int(e['V'])] if p[0]>=t),None)
            if pa and pv:d.line([tr(pa[1],pa[3]),tr(pv[1],pv[3])],fill='#5a5030',width=int(e['Weight']))
        if e['K'] in('Clash','Struggle'):
            x,y=tr(float(e['X']),float(e['Z']));d.ellipse([x-7,y-7,x+7,y+7],outline='#fff',width=2)
    for i,(t,n,r) in F.items():
        pts=[p for p in P[i] if t0<=p[0]<t1]
        if not pts:continue
        for u,v in zip(pts,pts[1:]):
            if math.hypot(u[1]-v[1],u[3]-v[3])<12:
                d.line([tr(u[1],u[3]),tr(v[1],v[3])],fill=idx[i],width=3 if v[2]>1.5 else 1)
        p=pts[-1];x,y=tr(p[1],p[3]);R=r*sc
        if p[7]:
            d.ellipse([x-R,y-R,x+R,y+R],fill=idx[i])
            d.line([x,y,x-math.sin(p[4])*14,y-math.cos(p[4])*14],fill='#fff',width=2)
            d.text((x+8,y-14),f'{n[:4]} {p[5][:5]} {int(p[6]*100)}',fill='#dde',font=font)
        else:d.text((x-4,y-6),'x',fill=idx[i],font=font)
img.save(out)
