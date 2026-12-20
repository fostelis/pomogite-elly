"""Rebuild original room/monster/audio assets; pass the supplied sprite sheet path."""
from PIL import Image,ImageDraw,ImageOps
from pathlib import Path
import math,random,sys,wave,struct
from collections import deque
A=Path(__file__).resolve().parents[1]/'assets'
A.mkdir(exist_ok=True)
sheet=Image.open(sys.argv[1]).convert('RGB')
frames=[]
for x,w in [(94,296),(484,290),(869,297),(1258,265),(1684,264)]:
    cut=sheet.crop((x,138,x+w,557)).resize((round(w/12.6),33),Image.Resampling.NEAREST)
    pix=Image.new('RGBA',(28,36))
    # Separate near-white backdrop from actual enclosed highlights. The source
    # has a pale matte around the ink and is deliberately not an alpha sheet.
    for j in range(cut.height):
        for i in range(cut.width):
            pix.putpixel((i+(28-cut.width)//2,j+1),(*cut.getpixel((i,j)),255))
    def pale(p):
        r,g,b,a=p
        return not a or (min(r,g,b)>166 and max(r,g,b)-min(r,g,b)<47)
    links=[(0,-1),(-1,0),(1,0),(0,1)]
    outer=set(); queue=deque([(0,0)])
    while queue:
        q=queue.popleft()
        if q in outer or not (0<=q[0]<28 and 0<=q[1]<36) or not pale(pix.getpixel(q)):continue
        outer.add(q)
        queue.extend((q[0]+u,q[1]+v) for u,v in links)
    for x,y in outer:pix.putpixel((x,y),(0,0,0,0))
    # Near-white/pastel edge samples often include a partial background pixel;
    # remove those and restore contour pixels wherever two body pixels support it.
    raw=pix.copy()
    for y in range(1,35):
        for x in range(1,27):
            r,g,b,a=raw.getpixel((x,y))
            if not a:continue
            neighbors=[raw.getpixel((x+u,y+v)) for u,v in links]
            if any(not p[3] for p in neighbors) and min(r,g,b)>127:
                ink=sum(p[3]>0 and max(p[:3])<131 for p in neighbors)
                pix.putpixel((x,y),(68,41,40,255) if ink or sum(p[3]>0 for p in neighbors)>=3 else (0,0,0,0))
    frames.append(pix)
def save(im,n): im.save(A/(n+'.png'))
def flip(im):return ImageOps.mirror(im)
def profile_pose(original, facing, pose):
    """Reuse the supplied side drawing and full-front pajama pixels for the cycle."""
    if pose == 'a':
        return original.copy()
    out = original.copy()
    out.paste((0,0,0,0),(0,26,28,36))
    axis = 14 if facing == 1 else 12
    if pose == 'b':
        # The leading and trailing slipper shapes trade places. Keep every
        # original bright cuff, foot thickness, and dark contour rather than
        # reducing the legs to a skinny X. Subtle shading shows overlap.
        for y in range(26,33):
            for x in range(28):
                r,g,b,a = original.getpixel((x,y))
                if not a:
                    continue
                xx = 2*axis-x + (facing if y >= 28 else 0)
                if (x-axis)*facing > 0 and min(r,g,b)>110:
                    r,g,b = round(r*.93),round(g*.90),round(b*.93)
                out.putpixel((xx,y),(r,g,b,a))
        return out
    # In a profile stance the slippers partly overlap. Transplant the
    # standing source's two solid pajama cuffs, shading one further away.
    shift = 2 if facing == 1 else -1
    for y in range(26,33):
        for x in range(9,18):
            r,g,b,a = frames[0].getpixel((x,y))
            if not a:
                continue
            near = (x-13)*facing < 0
            lift = 1 if pose=='mid' and not near and y>=28 else 0
            xx = x+shift+(facing if pose=='mid' and not near and y>=30 else 0)
            if not near and min(r,g,b)>110:
                r,g,b=round(r*.90),round(g*.86),round(b*.88)
            out.putpixel((xx,y-lift),(r,g,b,a))
    if pose == 'mid':
        # The lifted slipper exposes one old surface highlight on the seam.
        out.putpixel((14 if facing == 1 else 13,31),(142,83,86,255))
    return out

for n,im in dict(idle=frames[0],down_a=frames[2],down_b=flip(frames[2]),up_a=frames[1],up_b=flip(frames[1])).items():
    save(im,'elly_'+n)
for original,direction,facing in [(frames[3],'right',1),(frames[4],'left',-1)]:
    for pose in ('a','mid','b','idle'):
        save(profile_pose(original,facing,pose),'elly_'+direction+'_'+pose)
upidle=frames[1].copy()
upidle.paste(frames[0].crop((0,25,28,36)),(0,25))
save(upidle,'elly_up_idle')
for n in ('smile','tears'):
    im=frames[0].copy();d=ImageDraw.Draw(im)
    if n=='smile':
        d.point((13,14),fill='#9d6266');d.line((14,15,15,15),fill='#9d6266');d.point((16,14),fill='#9d6266')
    else:
        d.line((10,14,10,16),fill='#99bfe1');d.line((16,14,16,16),fill='#bad6ec')
    save(im,'elly_'+n)
def clamp(v):return max(0,min(255,round(v)))
def rgb(hex):return tuple(bytes.fromhex(hex.lstrip('#')))
def tint(c,k):return tuple(clamp(v*k) for v in (rgb(c) if isinstance(c,str) else c))
rooms=[
    dict(wall='391e38',floor='453041',mood='6f4763',rug='774153',edge='d09874',lamp=(68,88),window=(222,30),title='bedroom'),
    dict(wall='253241',floor='313842',mood='536577',rug='525478',edge='a88972',lamp=(67,97),window=(260,29),title='hall'),
    dict(wall='262f39',floor='3c3b42',mood='655b69',rug='623c51',edge='baa07b',lamp=(67,88),window=(302,31),title='living')]
lights=[[(68,100),(210,48)],[(69,111),(229,120)],[(68,100),(325,58)]]
W,H=384,216
for k,p in enumerate(rooms):
    rand=random.Random(310+k)
    im=Image.new('RGB',(W,H));d=ImageDraw.Draw(im)
    wall,floor,mood,rug,edge=map(rgb,(p['wall'],p['floor'],p['mood'],p['rug'],p['edge']))
    R=lambda box,col:d.rectangle(tuple(box),fill=col)
    L=lambda co,col,width=1:d.line(co,fill=col,width=width)
    def rect(x,y,w,h,top,face,deep):
        d.polygon([(x,y+5),(x+6,y),(x+w-6,y),(x+w,y+5),(x+w,y+h),(x,y+h)],fill=deep)
        R((x+1,y+6,x+w-1,y+h-4),face)
        d.polygon([(x+1,y+5),(x+6,y+1),(x+w-6,y+1),(x+w-1,y+5)],fill=top)
        L((x+2,y+h-4,x+w-2,y+h-4),deep)
    R((0,0,W,H),'#13131d')
    R((14,14,369,68),wall)
    for x in range(20,370,8):
        L((x,20,x,62),tint(wall,1.14))
        if x%24==4: R((x-1,37,x+1,39),tint(wall,1.26));R((x,42,x,43),tint(wall,1.21))
    R((14,15,369,18),tint(wall,1.48));R((14,66,369,71),tint(wall,.65));L((17,66,366,66),tint(wall,1.6))
    R((15,72,368,190),floor)
    for y in range(73,186,8):
        L((16,y,367,y),tint(floor,.71));L((16,y+1,367,y+1),tint(floor,1.12))
        for x in range(19+((y*7)%41),367,39):L((x,y+2,x,y+7),tint(floor,.74))
    for i in range(450):
        x,y=rand.randrange(17,365),rand.randrange(74,187);sz=rand.choice([1,1,2,3])
        L((x,y,x+sz,y),tint(floor,rand.choice([.91,.96,1.07,1.13])))
    R((10,17,14,188),tint(wall,.72));R((369,17,373,188),tint(wall,.72))
    L((15,190,369,190),tint(floor,1.45));L((15,193,369,193),tint(wall,.72))
    def rug_at(x,y,w,h):
        d.polygon([(x+5,y),(x+w-5,y),(x+w,y+5),(x+w,y+h-5),(x+w-5,y+h),(x+5,y+h),(x,y+h-5),(x,y+5)],fill=tint(rug,.78))
        R((x+4,y+4,x+w-4,y+h-4),rug)
        for j in range(7,h-4,4):
            for i in range(7,w-4,4):
                if (i+j)%12==0:R((x+i,y+j,x+i+1,y+j),tint(rug,1.19))
        L((x+5,y+5,x+w-5,y+5),tint(edge,.58));L((x+5,y+h-5,x+w-5,y+h-5),tint(edge,.58))
        for i in range(5,w-4,3):
            L((x+i,y-2,x+i,y),tint(rug,1.22));L((x+i,y+h,x+i,y+h+2),tint(rug,1.22))
        cx,cy=x+w//2,y+h//2
        d.polygon([(cx-19,cy),(cx,cy-7),(cx+19,cy),(cx,cy+7)],outline=tint(edge,.7))
        d.polygon([(cx-9,cy),(cx,cy-3),(cx+9,cy),(cx,cy+3)],fill=tint(rug,1.27))
    def window(x,y):
        rect(x-4,y-4,42,33,'#674c5c','#514752','#1c1b2b')
        R((x,y+2,x+34,y+23),'#25304a')
        R((x+2,y+4,x+32,y+21),'#394761')
        for u,v in [(3,6),(15,15),(12,4),(25,12),(30,17),(5,17)]:R((x+u,y+v,x+u,y+v),'#a2aac0')
        d.ellipse((x+23,y+5,x+29,y+11),fill='#c7c5c4')
        R((x+17,y+2,x+18,y+23),'#534353');L((x,y+19,x+34,y+19),'#534353')
        d.polygon([(x-8,y-5),(x+5,y-5),(x+4,y+8),(x+1,y+15),(x+3,y+26),(x-8,y+28)],fill=tint(rug,1.24))
        d.polygon([(x+29,y-5),(x+42,y-5),(x+42,y+28),(x+32,y+26),(x+34,y+15),(x+30,y+8)],fill=tint(rug,1.24))
        L((x-5,y-2,x-5,y+23),tint(rug,1.47));L((x+39,y-2,x+39,y+23),tint(rug,.77))
    def picture(x,y,col):
        R((x,y,x+17,y+17),'#382938');R((x+1,y+1,x+16,y+16),tint(edge,.8));R((x+3,y+3,x+14,y+14),col)
        d.polygon([(x+3,y+12),(x+7,y+6),(x+11,y+10),(x+14,y+8),(x+14,y+14),(x+3,y+14)],fill=tint(col,.65))
        R((x+12,y+5,x+13,y+6),tint(edge,1.25))
    def door(y,side):
        # Stepped wooden casing and threshold, not a free-standing cupboard.
        # Art stays on the same origin; the nearer edge borrows the room trim.
        x=15 if side=='l' else 347
        shadow='#221b2a'; trim=tint(edge,.62); top=tint(edge,.95)
        hinge = x+2 if side=='l' else x+19
        knob=x+15 if side=='l' else x+6
        R((x-2,y-22,x+23,y+17),shadow)
        R((x-1,y-22,x+22,y-20),top)
        R((x,y-19,x+21,y+13),trim)
        R((x+3,y-17,x+18,y+13),'#59404a')
        R((x+4,y-15,x+17,y+12),'#735254')
        for u in (6,9,13,16):
            L((x+u,y-14,x+u,y+11),'#80595a')
        for iy,h in ((-13,11),(2,8)):
            R((x+6,y+iy,x+15,y+iy+h),'#553d49')
            R((x+7,y+iy+1,x+14,y+iy+h-1),'#67464e')
            L((x+7,y+iy+h-1,x+14,y+iy+h-1),'#80595c')
        for h in (-12,7):
            R((hinge,y+h,hinge+1,y+h+3),'#9e7a6a')
        R((knob-1,y-1,knob+1,y+4),'#533745')
        R((knob-1,y,knob+1,y+1),'#e2b383')
        L((x-1,y+14,x+22,y+14),top)
        L((x-2,y+16,x+23,y+16),trim)
    def table(x,y,w,h):
        R((x+2,y+h-3,x+5,y+h+4),'#291e2a');R((x+w-5,y+h-3,x+w-2,y+h+4),'#291e2a')
        rect(x,y,w,h,tint(edge,.86),'#65434a','#392a36');L((x+3,y+9,x+w-3,y+9),'#9d7160')
    def lamp(x,y):
        L((x,y+6,x,y+22),'#ccb080',2);L((x-5,y+22,x+5,y+22),'#a98664',2)
        d.polygon([(x-4,y),(x+4,y),(x+9,y+13),(x-9,y+13)],fill='#b29475',outline='#634e54')
        L((x-7,y+12,x+7,y+12),'#d9b685')
    def shelf(x,y,w):
        rect(x,y,w,42,'#906d61','#5c4354','#392a3c')
        for j in [8,22]:
            R((x+4,y+j,x+w-4,y+j+10),'#292637')
            q=x+6
            while q<x+w-7:
                bh=rand.randrange(4,10); bw=rand.randrange(2,5)
                c=rand.choice(['#a96976','#7b8f91','#b08c64','#6d617b','#93646e'])
                R((q,y+j+10-bh,q+bw,y+j+9),c);L((q+1,y+j+11-bh,q+bw,y+j+11-bh),'#c4a292')
                q+=bw+2
    def pot(x,y):
        d.ellipse((x-9,y-7,x+9,y+4),fill='#292a35')
        d.polygon([(x-6,y-2),(x+6,y-2),(x+4,y+6),(x-4,y+6)],fill='#7c5559')
        L((x,y,x,y-17),'#4e766f')
        for dx,dy in [(-7,-12),(6,-14),(-6,-18),(4,-21)]:
            d.ellipse((x+dx-3,y+dy-2,x+dx+3,y+dy+2),fill='#547b72')
            L((x,y-8,x+dx,y+dy),'#4f6e68')
    def sofa(x,y,w,base):
        rect(x,y,w,37,tint(base,1.47),base,'#332331')
        R((x+4,y+6,x+w-4,y+20),tint(base,1.19))
        for t in (x+7,x+w//2+1):
            R((t,y+21,t+w//2-8,y+30),tint(base,1.35));L((t,y+21,t+w//2-8,y+21),tint(base,1.6))
        for t in (x+1,x+w-8):
            R((t,y+16,t+7,y+32),tint(base,1.08));L((t+1,y+17,t+6,y+17),tint(base,1.55))
        L((x+6,y+34,x+w-6,y+34),tint(base,.72))
    window(*p['window']);picture(111,35,'#73667b');picture(133,37,'#667381');picture(92,29,'#7f6870')
    if k==0:
        rug_at(106,111,156,62);door(141,'r')
        rect(27,76,37,48,'#846474','#624c67','#34293d')
        R((30,77,60,93),'#d0b1aa');R((33,79,56,89),'#ecd4c4');R((30,93,61,119),'#915a73')
        for yy in range(97,119,5):
            for xx in range(32,59,5):
                if (xx+yy)%3:R((xx,yy,xx+2,yy+1),'#b47186')
        L((30,115,61,115),'#d99a95');table(64,102,22,18);lamp(74,82)
        shelf(279,67,46);table(260,143,32,14);pot(320,163)
        # A linen rabbit sits on the low table; details read at native-scale.
        d.ellipse((265,144,281,149),fill='#5b3d4d')
        d.polygon([(269,146),(268,142),(269,139),(269,134),(272,134),(273,139),(274,139),(275,133),(278,133),(278,140),(280,143),(279,147),(276,148),(271,148)],fill='#583f4a')
        R((270,135,271,140),'#c39988');R((275,134,277,141),'#d0a592')
        R((270,141,278,145),'#e2b7a0');R((271,145,277,147),'#be8e8b')
        R((270,147,272,148),'#d5a694');R((277,147,279,148),'#d5a694')
        d.point((272,142),fill='#6b4952');d.point((276,142),fill='#6b4952')
        L((273,144,275,144),'#986c72')
        R((169,66,187,69),'#80626d')
    elif k==1:
        rug_at(94,117,185,48);door(141,'l');door(141,'r')
        table(56,94,27,19)
        R((63,88,77,97),'#403747')
        for i,c in enumerate(['#caa47d','#9386bd','#85aba0']): R((64+4*i,91,66+4*i,93),c)
        lamp(86,78)
        d.ellipse((129,38,145,54),fill='#aa8779',outline='#3e354a',width=2); L((137,41,137,47),'#4d3e51'); L((137,47,141,48),'#4d3e51'); R((132,61,141,66),'#b29891'); L((133,63,140,63),'#665368')
        shelf(176,63,38);shelf(220,63,33)
        rect(312,78,29,30,'#64798b','#4a566c','#29293c')
        R((318,84,334,100),'#293244');L((326,85,326,98),'#bac2bb')
        pot(305,170);picture(302,42,'#776c89')
        table(114,159,30,15)
        d.polygon([(122,162),(125,156),(135,157),(132,163)],fill='#d4ae94',outline='#69515b')
        L((126,158,132,159),'#a47671');L((125,160,130,161),'#a47671')
        d.point((129,157),fill='#f0cbb0')
    else:
        rug_at(84,108,222,70);door(141,'l');door(141,'r')
        table(60,102,25,17);lamp(70,82)
        sofa(103,64,76,rgb('784f68'));shelf(203,64,55)
        # Tiny brass bell tucked between upright books on the lower shelf.
        R((231,87,245,96),'#3c2c3b')
        R((237,86,239,88),'#b88a65')
        d.polygon([(236,88),(240,88),(242,92),(243,94),(233,94),(234,92)],fill='#c39a70',outline='#74546a')
        L((236,89,235,92),'#e6bb86');L((234,93,242,93),'#e2b17b')
        d.point((238,95),fill='#edb985')
        sofa(284,75,54,rgb('625d78'));pot(314,167)
        table(163,132,52,19);R((179,134,196,141),'#85758c')
        R((181,135,187,139),'#bfaa9d');R((190,135,195,139),'#bfaa9d')
        picture(266,28,'#71647b')
        d.ellipse((133,37,147,51),fill='#b08a71',outline='#483347')
        L((140,40,140,45),'#49364e');L((140,45,144,46),'#49364e')
    raw=im.load()
    for lit in (False,True):
        out=Image.new('RGB',(W,H));o=out.load()
        for y in range(H):
            for x in range(W):
                r,g,b=raw[x,y]
                if lit:
                    lx,ly=lights[k][0]
                    glow=math.exp(-((x-lx)**2+(y-ly)**2)/(110**2))
                    o[x,y]=(clamp(r*(1.02+glow*.23)+glow*27),clamp(g*(1.02+glow*.12)+glow*14),clamp(b*(1.03+glow*.01)+glow*2))
                else:
                    wx,wy=p['window']; glow=math.exp(-((x-wx-15)**2+(y-wy-42)**2)/(106**2))
                    o[x,y]=(clamp(r*(.42+.12*glow)+4),clamp(g*(.56+.21*glow)+4),clamp(b*(.74+.28*glow)+7))
        save(out,'room%d_%s'%(k,'light' if lit else 'dark'))
for frame in range(3):
    im=Image.new('RGBA',(50,54));d=ImageDraw.Draw(im)
    d.ellipse((4,42,47,51),fill='#12132384' if False else (9,10,23,130))
    lift=[0,1,0][frame]
    def poly(a,c):d.polygon([(x,y-lift) for x,y in a],fill=c)
    poly([(3,44),(8,36),(9,20),(11,5),(21,13),(32,13),(40,4),(44,22),(45,38),(48,45),(35,46),(26,48),(9,46)],'#282337')
    poly([(8,44),(13,22),(14,10),(22,18),(33,16),(39,10),(40,28),(42,43),(30,45),(22,43)],'#3c354c')
    poly([(11,39),(19,34),(25,39),(31,39),(40,35),(42,44),(34,46),(15,44)],'#4b3b53')
    poly([(15,13),(19,17),(18,23),(14,21)],'#5d4b69');poly([(35,16),(39,12),(40,23),(36,22)],'#5d4b69')
    col='#dbc9a6' if frame!=2 else '#947c96'
    d.rectangle((17,26-lift,19,29-lift),fill=col);d.rectangle((31,26-lift,33,29-lift),fill=col)
    d.line((23,34-lift,26,34-lift),fill='#aa859b')
    save(im,'monster%d'%frame)
for frame in range(3):
    # Мотылёк: lantern-eyed, with layered velvety wings, antennae and dust.
    im=Image.new('RGBA',(50,54));d=ImageDraw.Draw(im)
    flap=[0,-3,1][frame]
    d.ellipse((9,44,41,50),fill=(14,11,26,125))
    def wing(sign):
        def w(points, color):
            d.polygon([(25+sign*x,y+(flap if x>=10 else 0)) for x,y in points],fill=color)
        w([(3,32),(8,21),(15,19),(21,23),(22,28),(20,34),(16,38),(11,40),(9,44),(4,43)],'#392738')
        w([(4,31),(10,22),(15,21),(19,25),(19,31),(16,35),(11,37),(5,38)],'#956775')
        w([(9,28),(13,24),(16,24),(17,28),(15,31),(12,31)],'#d39a9c')
        w([(7,34),(11,31),(13,32),(13,35),(9,38),(7,37)],'#704d66')
        w([(4,37),(10,36),(10,40),(7,42),(5,41)],'#7a576e')
        for x,y in [(15,26),(18,28),(12,34),(16,35),(8,39)]:
            d.point((25+sign*x,y+(flap if x>=10 else 0)),fill='#f0bdad')
    wing(-1);wing(1)
    d.line([(22,26),(18,19),(15,18)],fill='#b38786',width=1)
    d.line([(27,26),(31,19),(34,18)],fill='#b38786',width=1)
    d.point((15,18),fill='#e8bba4');d.point((34,18),fill='#e8bba4')
    d.polygon([(22,25),(27,25),(31,29),(31,36),(28,43),(26,45),(23,45),(20,41),(18,34),(19,28)],fill='#3d2c44')
    d.polygon([(21,28),(27,27),(29,30),(29,34),(27,41),(23,41),(20,34)],fill='#b38289')
    d.line([(22,38),(27,38)],fill='#714d6a')
    for x in (22,27):
        d.line((x,30,x,30+(1 if frame!=2 else 0)),fill='#ffe3ad')
    for x,y in [(7,25),(11,17),(39,18),(43,27),(14,43)]:
        if (x+y+frame)%3==0:d.point((x,y),fill='#a787a3')
    save(im,'moth%d'%frame)

    # Складка: a long crooked hanging fabric-dweller; no beak or round body.
    im=Image.new('RGBA',(50,54));d=ImageDraw.Draw(im)
    sway=(0,1,-1)[frame]
    d.ellipse((7,44,44,51),fill=(7,13,22,139))
    def f(points,c):d.polygon([(x+(sway if y<23 else 0),y) for x,y in points],fill=c)
    f([(12,5),(21,2),(29,4),(36,10),(34,18),(36,28),(37,38),(43,46),(39,48),(31,45),(28,49),(21,46),(14,48),(7,45),(13,37),(12,28),(15,16)],'#202533')
    f([(15,6),(21,4),(29,7),(33,11),(31,18),(33,30),(35,40),(38,45),(30,43),(26,46),(23,44),(13,45),(16,37),(15,27),(18,14)],'#526674')
    f([(19,7),(23,5),(29,9),(28,15),(24,17),(25,23),(24,33),(28,43),(25,45),(20,41),(19,30),(20,24),(18,16)],'#80928e')
    f([(28,18),(31,14),(33,29),(31,35),(36,43),(32,42),(28,36),(29,29)],'#3c4d63')
    f([(24,18),(29,18),(32,20),(29,25),(25,26),(22,23)],'#26303d')
    for x in (25,29): d.point((x+sway,21),fill='#e5c4a0' if frame!=2 else '#987d80')
    d.line((18,30,18,37),fill='#9ba296')
    for x,y in [(14,43),(28,42),(34,43),(31,45)]:d.point((x,y),fill='#b69d91')
    save(im,'fold%d'%frame)

def parent(kind):
    im=Image.new('RGBA',(30,42));d=ImageDraw.Draw(im)
    mom=kind=='mom'
    ink='#432e37'; shade='#c38b80'; skin='#efbea3'; glow='#f7d1b3'
    hair,hair_light,hair_dark=('#9b624c','#c68c62','#744553') if mom else ('#6a4d4a','#9a6953','#4f3d48')
    gown,gown_light,gown_shadow=('#a86781','#c2869a','#764861') if mom else ('#657388','#8a99a7','#48556d')
    P=lambda coords,c:d.polygon(coords,fill=c)
    R=lambda coords,c:d.rectangle(coords,fill=c)
    L=lambda coords,c,w=1:d.line(coords,fill=c,width=w)
    # Whole hair silhouette; shoulders and cape follow the shape, rather than a square.
    P([(6,6),(9,4),(19,4),(23,6),(26,10),(27,17),(26,23),(23,25),(21,22),(8,22),(5,24),(3,21),(3,12)],ink)
    P([(5,13),(6,9),(9,7),(11,6),(20,6),(23,8),(25,12),(25,18),(24,23),(21,23),(7,23),(5,21)],hair_dark)
    if mom:
        P([(7,9),(8,5),(12,3),(18,3),(22,5),(25,8),(26,13),(24,22),(21,23),(20,26),(16,25),(15,21),(8,22),(8,25),(4,25),(3,22),(4,16),(4,12)],ink)
        P([(6,12),(8,7),(12,5),(18,5),(23,7),(25,11),(23,20),(21,22),(20,24),(18,23),(18,19),(10,20),(7,23),(5,23),(5,17)],hair)
        L([(6,13),(8,9),(13,6),(17,6)],hair_light)
        L([(6,17),(6,21)],hair_light)
        L([(23,12),(22,16),(22,19)],hair_light)
    else:
        P([(5,12),(6,8),(9,6),(20,6),(23,8),(25,11),(25,16),(21,16),(18,14),(10,16),(8,18),(5,17)],hair)
        L([(7,11),(10,8),(15,7),(18,7)],hair_light)
        L([(11,11),(15,9),(19,9)],hair_light)
    # Face, ears, cheek bounce and warm outline match the heroine's large eyes.
    P([(8,14),(10,12),(18,11),(22,13),(23,16),(25,16),(25,20),(22,21),(20,24),(10,24),(7,21),(5,20),(5,17),(7,17)],shade)
    P([(8,16),(10,14),(18,13),(21,14),(22,17),(22,21),(19,23),(11,23),(8,21)],skin)
    R((11,14,18,16),glow)
    if mom:
        P([(6,14),(8,10),(11,8),(17,8),(20,10),(23,12),(24,17),(22,18),(21,15),(18,14),(17,12),(14,12),(12,14),(9,15),(8,18),(6,17)],hair)
        L([(9,11),(13,9),(17,9),(20,11)],hair_light)
        d.point((8,20),fill='#ebc991');d.point((22,20),fill='#ebc991')
    else:
        P([(6,15),(8,12),(10,10),(15,10),(17,9),(22,10),(24,12),(24,16),(21,16),(20,13),(17,13),(14,14),(11,14),(8,17)],hair_dark)
        L([(9,13),(12,11),(16,11)],hair_light)
        L([(15,20),(15,19)],'#c48a7c'); L((11,22,19,22),'#c79785')
    for x in (10,18):
        R((x,16,x+2,18),'#63464b')
        R((x,17,x+1,19),'#65795c' if mom else '#617789')
        d.point((x+1,16),fill='#e9ddd2')
    d.point((9,20),fill='#d7938a');d.point((21,20),fill='#d7938a')
    L((14,21,16,21),'#916268')
    # Hem, slippers, hands, collar and tapered body.
    P([(10,23),(19,23),(24,25),(25,30),(26,34),(24,36),(22,36),(22,40),(20,41),(16,41),(15,39),(14,41),(9,41),(7,40),(7,36),(5,36),(3,34),(4,30),(5,26)],ink)
    P([(9,25),(12,24),(17,24),(21,25),(23,28),(23,32),(21,34),(21,37),(17,37),(15,36),(12,37),(8,37),(8,34),(6,32),(6,28)],gown)
    P([(8,27),(9,25),(12,25),(15,28),(18,25),(20,25),(22,27),(20,30),(20,34),(17,35),(13,35),(9,34),(9,30)],gown_light)
    L((9,35,20,35),gown_shadow);L((14,29,14,34),gown_shadow)
    L([(11,25),(14,27),(17,27),(19,25)],skin if mom else '#aab4bc')
    R((5,32,7,34),skin);R((22,32,24,34),skin)
    L((9,37,12,37),gown_shadow);L((17,37,20,37),gown_shadow)
    R((9,38,12,39),'#ae8490' if mom else '#847a86')
    R((17,38,20,39),'#b88c9a' if mom else '#8a808b')
    if mom:
        for x,y in [(11,29),(18,31),(11,33),(17,33)]:d.point((x,y),fill='#d8a2ac')
    else:
        for y in (28,31,34):d.point((15,y),fill='#e2bcac')
        L((18,29,20,29),gown_shadow)
    return im

for kind in ('mom','dad'):
    save(parent(kind),kind)
rate=22050
def wav(name,dur,fn):
    with wave.open(str(A/(name+'.wav')),'wb') as f:
        f.setparams((1,2,rate,0,'NONE','not compressed'))
        f.writeframes(b''.join(struct.pack('<h',max(-32767,min(32767,int(32767*fn(i/rate))))) for i in range(round(dur*rate))))
tau=math.tau
def tone(t,f):return math.sin(tau*t*f)
def sfx(name,fr,dur,vol):
    wav(name,dur,lambda t:vol*(tone(t,fr)+.24*tone(t,fr*1.5))*min(1,t/.01)*math.exp(-t*28)*min(1,(dur-t)/.02))
sfx('blip',330,.09,.13);sfx('click',150,.16,.17);sfx('success',440,.23,.17);sfx('step',86,.09,.10)
def music(t):
    env=min(1,t/1.1,(32-t)/1.1); bar=int(t/4)%8;tp=t%4
    chord=[(110,130.81,164.81),(98,123.47,146.83),(87.31,110,130.81),(98,116.54,146.83),
           (110,130.81,164.81),(82.41,110,130.81),(87.31,110,146.83),(98,123.47,146.83)][bar]
    pad=sum(tone(t,f)+.18*tone(t,f*2.002) for f in chord)*.022*min(1,tp/.65,(4-tp)/.65)
    a=tp%1.0; note=chord[int(tp)%3]*2
    return env*(pad+.05*tone(a,note)*min(1,a/.035)*math.exp(-a*4.4)*min(1,(1-a)/.1)+.018*tone(t,55))
wav('ambience',32,music)
