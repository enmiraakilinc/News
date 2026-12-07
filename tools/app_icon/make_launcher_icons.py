import sys, math
from PIL import Image, ImageDraw, ImageFilter
SRC=sys.argv[1]; OUT=sys.argv[2]
BG=(12,23,38)
src=Image.open(SRC).convert('RGB')
W=2048
# 1) beyaz kose dolgusu: koyu zemine yuvarlak kose maskesiyle yapistir
rr=Image.new('L',(W,W),0); ImageDraw.Draw(rr).rounded_rectangle((4,4,W-5,W-5),radius=380,fill=255)
rr=rr.filter(ImageFilter.GaussianBlur(2))
art=Image.new('RGB',(W,W),BG); art.paste(src,(0,0),rr)
# 2) icerik merkezli radyal yumusatma
cx,cy=1024,1124
fm=Image.new('L',(W,W),0); d=ImageDraw.Draw(fm)
for r in range(1260,1090,-2):
    a=int(255*min(1,max(0,(1260-r)/170)))
    d.ellipse((cx-r,cy-r,cx+r,cy+r),fill=a)
fg_rgba=art.convert('RGBA'); fg_rgba.putalpha(fm)
# 3) 108dp katman, sanat 61dp, icerik merkezi katman merkezine
dens={'mdpi':1,'hdpi':1.5,'xhdpi':2,'xxhdpi':3,'xxxhdpi':4}
for k,m in dens.items():
    L=round(108*m); S=round(61*m)
    a=fg_rgba.resize((S,S),Image.LANCZOS)
    layer=Image.new('RGBA',(L,L),(0,0,0,0))
    ox=round(L/2-cx*S/W); oy=round(L/2-cy*S/W)
    layer.alpha_composite(a,(ox,oy))
    import os; os.makedirs(f'{OUT}/mipmap-{k}',exist_ok=True)
    layer.save(f'{OUT}/mipmap-{k}/ic_neural_foreground.png',optimize=True)
    # eski (API<26) simge: 48dp, yuvarlatilmis kare, seffaf koseler, icerik tam
    l=round(48*m); big=Image.new('RGBA',(l*4,l*4),BG+(255,))
    s4=round(l*4*0.86); a4=fg_rgba.resize((s4,s4),Image.LANCZOS)
    big.alpha_composite(a4,(round(l*2-cx*s4/W),round(l*2-cy*s4/W)))
    msk=Image.new('L',(l*4,l*4),0); ImageDraw.Draw(msk).rounded_rectangle((8,8,l*4-9,l*4-9),radius=round(l*4*0.2),fill=255)
    big.putalpha(msk); big.resize((l,l),Image.LANCZOS).save(f'{OUT}/mipmap-{k}/ic_neural.png',optimize=True)
    # yuvarlak eski simge
    big2=big.copy(); msk2=Image.new('L',(l*4,l*4),0); ImageDraw.Draw(msk2).ellipse((8,8,l*4-9,l*4-9),fill=255)
    # dairede tam sigmasi icin icerigi biraz kucult
    bigr=Image.new('RGBA',(l*4,l*4),BG+(255,)); s5=round(l*4*0.74); a5=fg_rgba.resize((s5,s5),Image.LANCZOS)
    bigr.alpha_composite(a5,(round(l*2-cx*s5/W),round(l*2-cy*s5/W))); bigr.putalpha(msk2)
    bigr.resize((l,l),Image.LANCZOS).save(f'{OUT}/mipmap-{k}/ic_neural_round.png',optimize=True)
