#!/usr/bin/env python3
"""Go Dépanne — publicité motion design verticale.

Les écrans reprennent les vraies pages, les textes, les données de démonstration,
la palette et la typographie Outfit du projet Flutter. Aucune dépendance réseau
n'est nécessaire pendant le rendu.

Usage:
  python promo/render_video.py --stills
  python promo/render_video.py --video
"""
from __future__ import annotations

import argparse
import math
import os
from pathlib import Path
import subprocess
import wave

import imageio.v2 as imageio
import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "promo"
ASSETS = ROOT / "assets"
BUILD = OUT / "build"
W, H = 1080, 1920
FPS = 30
DURATION = 30.0

# Palette exacte de lib/core/theme.dart
FOREST = "#0F6E56"
FOREST_DARK = "#0B3D31"
FOREST_DEEP = "#08261F"
LEAF = "#1F8A64"
GOLD = "#E4B423"
GOLD_DEEP = "#B8890C"
SAND = "#F3EEE4"
SAND_DEEP = "#E7DFD0"
INK = "#14221C"
MUTED = "#5E6E66"
LINE = "#E4DDD0"
DANGER = "#C44536"
WHITE = "#FFFCF8"
ORANGE = "#F47B20"
MOOV = "#1877C9"

FONT_FILES = {
    "regular": ASSETS / "fonts/Outfit-Regular.ttf",
    "medium": ASSETS / "fonts/Outfit-Medium.ttf",
    "semibold": ASSETS / "fonts/Outfit-SemiBold.ttf",
    "bold": ASSETS / "fonts/Outfit-Bold.ttf",
}
_font_cache: dict[tuple[str, int], ImageFont.FreeTypeFont] = {}


def font(size: float, weight: str = "regular") -> ImageFont.FreeTypeFont:
    key = (weight, round(size))
    if key not in _font_cache:
        _font_cache[key] = ImageFont.truetype(str(FONT_FILES[weight]), round(size))
    return _font_cache[key]


def rgb(value: str | tuple) -> tuple:
    if isinstance(value, tuple):
        return value
    value = value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))


def rgba(value: str | tuple, alpha: int = 255) -> tuple:
    base = rgb(value)
    return (base[0], base[1], base[2], alpha)


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return max(lo, min(hi, v))


def progress(t: float, start: float, duration: float = 0.7) -> float:
    return clamp((t - start) / duration)


def smooth(v: float) -> float:
    v = clamp(v)
    return v * v * (3 - 2 * v)


def out_cubic(v: float) -> float:
    return 1 - (1 - clamp(v)) ** 3


def in_out_cubic(v: float) -> float:
    v = clamp(v)
    return 4 * v ** 3 if v < 0.5 else 1 - ((-2 * v + 2) ** 3) / 2


def out_back(v: float) -> float:
    v = clamp(v)
    c1, c3 = 1.70158, 2.70158
    return 1 + c3 * (v - 1) ** 3 + c1 * (v - 1) ** 2


def lerp(a: float, b: float, v: float) -> float:
    return a + (b - a) * v


def alpha_composite_at(base: Image.Image, layer: Image.Image, xy=(0, 0)) -> None:
    base.alpha_composite(layer, (round(xy[0]), round(xy[1])))


def rounded_mask(size: tuple[int, int], radius: int) -> Image.Image:
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius, fill=255)
    return mask


def wrap_text(draw: ImageDraw.ImageDraw, text: str, fnt: ImageFont.FreeTypeFont, width: int) -> list[str]:
    lines: list[str] = []
    for paragraph in text.split("\n"):
        if not paragraph:
            lines.append("")
            continue
        words = paragraph.split()
        current = words[0]
        for word in words[1:]:
            trial = current + " " + word
            if draw.textlength(trial, font=fnt) <= width:
                current = trial
            else:
                lines.append(current)
                current = word
        lines.append(current)
    return lines


def text_block(draw: ImageDraw.ImageDraw, xy: tuple[float, float], text: str,
               size: float, fill: str, weight: str = "regular", width: int | None = None,
               spacing: float = 1.12, anchor: str = "la", align: str = "left") -> float:
    fnt = font(size, weight)
    lines = wrap_text(draw, text, fnt, width) if width else text.split("\n")
    x, y = xy
    line_h = size * spacing
    for i, line in enumerate(lines):
        a = anchor
        tx = x
        if align == "center":
            a = "ma"
        elif align == "right":
            a = "ra"
        draw.text((tx, y + i * line_h), line, font=fnt, fill=fill, anchor=a, align=align)
    return y + len(lines) * line_h


class Page:
    """Dessin en coordonnées logiques Flutter (390 × 844), rendu retina ×2."""
    def __init__(self, width=390, height=844, scale=2, bg=SAND):
        self.w, self.h, self.s = width, height, scale
        self.image = Image.new("RGBA", (width * scale, height * scale), rgba(bg))
        self.d = ImageDraw.Draw(self.image)

    def box(self, b):
        return tuple(round(v * self.s) for v in b)

    @staticmethod
    def _draw_color(value):
        value = rgba(value) if isinstance(value, str) else value
        # Un remplissage transparent doit rester transparent, et non devenir noir
        # lors de la conversion RGB du plan final.
        if isinstance(value, tuple) and len(value) == 4 and value[3] == 0:
            return None
        return value

    def rr(self, b, r, fill, outline=None, width=1):
        fill, outline = self._draw_color(fill), self._draw_color(outline)
        translucent = any(isinstance(c, tuple) and len(c) == 4 and c[3] < 255 for c in (fill, outline) if c)
        target = Image.new("RGBA", self.image.size, (0,0,0,0)) if translucent else self.image
        draw = ImageDraw.Draw(target) if translucent else self.d
        draw.rounded_rectangle(self.box(b), round(r * self.s), fill=fill, outline=outline,
                               width=max(1, round(width * self.s)))
        if translucent:
            self.image.alpha_composite(target)
            self.d = ImageDraw.Draw(self.image)

    def rect(self, b, fill):
        self.d.rectangle(self.box(b), fill=self._draw_color(fill))

    def circle(self, cx, cy, r, fill, outline=None, width=1):
        fill, outline = self._draw_color(fill), self._draw_color(outline)
        translucent = any(isinstance(c, tuple) and len(c) == 4 and c[3] < 255 for c in (fill, outline) if c)
        target = Image.new("RGBA", self.image.size, (0,0,0,0)) if translucent else self.image
        draw = ImageDraw.Draw(target) if translucent else self.d
        draw.ellipse(self.box((cx-r, cy-r, cx+r, cy+r)), fill=fill, outline=outline,
                     width=max(1, round(width * self.s)))
        if translucent:
            self.image.alpha_composite(target)
            self.d = ImageDraw.Draw(self.image)

    def line(self, pts, fill, width=1, joint="curve"):
        self.d.line([(round(x*self.s), round(y*self.s)) for x, y in pts],
                    fill=rgba(fill) if isinstance(fill, str) else fill,
                    width=max(1, round(width*self.s)), joint=joint)

    def text(self, x, y, value, size=14, fill=INK, weight="regular", anchor="la", width=None,
             spacing=1.25, align="left"):
        fnt = font(size*self.s, weight)
        lines = wrap_text(self.d, value, fnt, round(width*self.s)) if width else value.split("\n")
        for i, line in enumerate(lines):
            a = anchor
            if align == "center":
                a = "ma"
            self.d.text((round(x*self.s), round((y+i*size*spacing)*self.s)), line,
                        font=fnt, fill=fill, anchor=a, align=align)
        return y + len(lines)*size*spacing

    def icon(self, name, cx, cy, size=22, color=FOREST, stroke=1.8):
        """Petites icônes vectorielles inspirées des Material Icons utilisés dans l'app."""
        s = size / 24
        def p(x, y): return (cx + (x-12)*s, cy + (y-12)*s)
        c = color
        if name == "bolt":
            self.d.polygon([(round(x*self.s), round(y*self.s)) for x, y in
                            [p(13,2),p(5,14),p(11,14),p(9,22),p(19,9),p(13,9)]], fill=rgba(c))
        elif name == "drop":
            pts = [p(12,2),p(5,12),p(5,16),p(7,20),p(12,22),p(17,20),p(19,16),p(19,12)]
            self.line(pts+[pts[0]], c, stroke)
            self.line([p(8,16),p(10,18),p(13,18)], c, stroke)
        elif name == "car":
            self.rr((cx-10*s,cy-5*s,cx+10*s,cy+7*s),3*s,(0,0,0,0),c,stroke)
            self.line([p(6,7),p(8,3),p(16,3),p(19,8)],c,stroke)
            self.circle(*p(7,17),2*s,c)
            self.circle(*p(17,17),2*s,c)
            self.line([p(2,10),p(22,10)],c,stroke)
        elif name == "snow":
            for ang in (0,60,120):
                dx=math.cos(math.radians(ang))*10*s; dy=math.sin(math.radians(ang))*10*s
                self.line([(cx-dx,cy-dy),(cx+dx,cy+dy)],c,stroke)
            self.circle(cx,cy,2*s,c)
        elif name == "devices":
            self.rr((cx-10*s,cy-9*s,cx+5*s,cy+5*s),1.5*s,(0,0,0,0),c,stroke)
            self.rr((cx+3*s,cy-2*s,cx+10*s,cy+10*s),1.5*s,(0,0,0,0),c,stroke)
            self.line([p(3,10),p(12,10),p(12,6)],c,stroke)
        elif name == "tools":
            self.line([p(4,20),p(18,6)],c,3*stroke)
            self.circle(*p(5,19),3*s,(0,0,0,0),c,stroke)
            self.line([p(14,4),p(20,10)],c,3*stroke)
        elif name == "pin":
            self.d.ellipse(self.box((cx-8*s,cy-10*s,cx+8*s,cy+6*s)),outline=rgba(c),width=round(stroke*self.s))
            self.circle(cx,cy-2*s,2.5*s,c)
            self.d.polygon([(round(x*self.s),round(y*self.s)) for x,y in [p(5,3),p(19,3),p(12,12)]],fill=rgba(c))
        elif name == "star":
            pts=[]
            for i in range(10):
                a=-math.pi/2+i*math.pi/5; r=(10 if i%2==0 else 4.5)*s
                pts.append((round((cx+math.cos(a)*r)*self.s),round((cy+math.sin(a)*r)*self.s)))
            self.d.polygon(pts,fill=rgba(c))
        elif name == "check":
            self.line([p(4,12),p(9,17),p(20,6)],c,stroke*1.25)
        elif name == "shield":
            pts=[p(12,2),p(20,5),p(19,14),p(16,19),p(12,22),p(8,19),p(5,14),p(4,5),p(12,2)]
            self.line(pts,c,stroke)
            self.line([p(8,12),p(11,15),p(17,9)],c,stroke)
        elif name == "camera":
            self.rr((cx-10*s,cy-7*s,cx+10*s,cy+8*s),3*s,(0,0,0,0),c,stroke)
            self.circle(cx,cy,4*s,(0,0,0,0),c,stroke)
            self.line([p(7,5),p(9,2),p(15,2),p(17,5)],c,stroke)
        elif name == "send":
            pts=[p(3,4),p(22,12),p(3,20),p(7,12),p(3,4)]
            self.d.polygon([(round(x*self.s),round(y*self.s)) for x,y in pts],fill=rgba(c))
            self.line([p(7,12),p(20,12)],WHITE,stroke)
        elif name == "chat":
            self.rr((cx-10*s,cy-9*s,cx+10*s,cy+7*s),5*s,(0,0,0,0),c,stroke)
            self.line([p(7,15),p(5,21),p(12,16)],c,stroke)
        elif name == "phone":
            self.line([p(6,3),p(3,7),p(5,14),p(10,19),p(17,21),p(21,18),p(16,13),p(13,16),p(8,11),p(11,8),p(6,3)],c,stroke*1.3)
        elif name == "home":
            self.line([p(3,11),p(12,3),p(21,11)],c,stroke)
            self.rr((cx-7*s,cy-1*s,cx+7*s,cy+10*s),1*s,(0,0,0,0),c,stroke)
        elif name == "map":
            self.line([p(3,6),p(9,3),p(15,6),p(21,3),p(21,18),p(15,21),p(9,18),p(3,21),p(3,6)],c,stroke)
            self.line([p(9,3),p(9,18)],c,stroke); self.line([p(15,6),p(15,21)],c,stroke)
        elif name == "receipt":
            self.rr((cx-7*s,cy-10*s,cx+7*s,cy+10*s),1*s,(0,0,0,0),c,stroke)
            for yy in (6,10,14): self.line([p(8,yy),p(16,yy)],c,stroke)
        elif name == "person":
            self.circle(cx,cy-5*s,4*s,(0,0,0,0),c,stroke)
            self.d.arc(self.box((cx-9*s,cy+1*s,cx+9*s,cy+18*s)),180,360,fill=rgba(c),width=round(stroke*self.s))
        elif name == "back":
            self.line([p(15,4),p(7,12),p(15,20)],c,stroke)
        elif name == "help":
            self.circle(cx,cy,10*s,(0,0,0,0),c,stroke)
            self.text(cx,cy-9*s,"?",14*s,c,"semibold",anchor="ma")
        elif name == "card":
            self.rr((cx-10*s,cy-7*s,cx+10*s,cy+7*s),2*s,(0,0,0,0),c,stroke)
            self.line([p(2,8),p(22,8)],c,stroke)

    def status_bar(self, dark=False):
        color = WHITE if dark else INK
        self.text(20, 7, "9:41", 11, color, "semibold")
        # signal, wifi, batterie
        for i in range(4):
            self.rect((330+i*4, 16-i*2, 332+i*4, 19), color)
        self.line([(346,12),(351,7),(356,12)],color,1.2)
        self.rr((362,8,381,19),3,(0,0,0,0),color,1)
        self.rect((364,10,377,17),color)

    def appbar(self, title, help=False):
        self.status_bar()
        self.icon("back",24,50,22,INK)
        self.text(60,38,title,20,INK,"bold")
        if help: self.icon("help",362,50,22,INK)
        self.line([(0,73),(390,73)],LINE,0.6)

    def button(self, y, label, secondary=False, icon=None, x=20, w=350, h=54):
        fill = WHITE if secondary else FOREST
        color = FOREST if secondary else WHITE
        self.rr((x,y,x+w,y+h),16,fill,FOREST if secondary else None,1)
        if icon:
            self.icon(icon,x+w/2-self.d.textlength(label,font=font(16*self.s,"bold"))/self.s/2-16,y+h/2,19,color)
        self.text(x+w/2,y+16,label,16,color,"bold",anchor="ma")

    def card(self, b, radius=20):
        self.rr(b,radius,WHITE,LINE,1)

    def chip(self, x, y, label, color=FOREST, fill=None, size=12, pad=10, h=28):
        f=font(size*self.s,"bold")
        tw=self.d.textlength(label,font=f)/self.s
        self.rr((x,y,x+tw+2*pad,y+h),99,fill or rgba(color,28))
        self.text(x+pad,y+(h-size)/2-2,label,size,color,"bold")
        return tw+2*pad

    def field(self, y, label, value="", h=62, icon=None, multiline=False):
        self.rr((20,y,370,y+h),16,WHITE,LINE,1)
        self.text(36 if not icon else 58,y+10,label,12,MUTED,"semibold")
        if icon: self.icon(icon,38,y+h/2+5,20,MUTED)
        if value:
            self.text(36 if not icon else 58,y+30,value,14,INK,"medium",width=292 if not icon else 275)


SERVICES = [
    ("Électricité","Courant, tableau, prises","bolt",FOREST),
    ("Plomberie","Fuites, robinets, canalisations","drop","#1B6E86"),
    ("Mécanique","Auto, moto, dépannage route","car","#8A5A12"),
    ("Climatisation","Split, entretien, gaz","snow","#2F6D86"),
    ("Informatique","PC, réseau, téléphones","devices","#3E4C86"),
    ("Autres","Serrure, menuiserie, divers","tools","#6B4A3E"),
]


def service_tile(p: Page, x, y, service, selected=False):
    label, short, icon, color = service
    p.card((x,y,x+169,y+142))
    if selected:
        p.rr((x,y,x+169,y+142),20,rgba(GOLD,24),GOLD,2)
    p.rr((x+14,y+14,x+56,y+56),14,rgba(color,28))
    p.icon(icon,x+35,y+35,23,color)
    p.text(x+14,y+79,label,14,INK,"bold")
    p.text(x+14,y+101,short,11,MUTED,"regular",width=142,spacing=1.18)


def bottom_nav(p: Page, active=0):
    p.rect((0,774,390,844),WHITE)
    p.line([(0,774),(390,774)],LINE,0.7)
    items=[("home","Accueil"),("map","Carte"),("receipt","Demandes"),("person","Profil")]
    for i,(ic,label) in enumerate(items):
        cx=49+i*98
        if i==active: p.rr((cx-28,781,cx+28,809),99,SAND_DEEP)
        p.icon(ic,cx,795,22,FOREST if i==active else MUTED)
        p.text(cx,816,label,10,FOREST if i==active else MUTED,"semibold" if i==active else "medium",anchor="ma")


def page_home() -> Image.Image:
    p=Page()
    p.status_bar()
    p.rr((20,34,370,204),28,FOREST_DEEP)
    p.text(38,49,"Bonjour Awa",13,"#B6CDC4","semibold")
    p.text(38,72,"Qui doit passer ?",28,WHITE,"bold")
    p.rr((38,143,224,177),99,rgba(WHITE,20))
    p.icon("pin",53,160,17,GOLD)
    p.text(68,150,"Ouagadougou",12,WHITE,"semibold")
    p.text(20,226,"Quel dépannage ?",18,INK,"bold")
    for i,s in enumerate(SERVICES):
        x=20+(i%2)*181; y=260+(i//2)*154
        service_tile(p,x,y,s,selected=i==0)
    bottom_nav(p)
    return p.image


def page_request() -> Image.Image:
    p=Page(); p.appbar("Nouvelle demande")
    p.text(20,88,"Demande ouverte",26,INK,"bold")
    p.text(20,124,"Les dépanneurs disponibles dans leur zone pourront accepter.",13,MUTED,width=350)
    p.field(171,"Métier","Électricité",62)
    p.icon("bolt",338,208,20,FOREST)
    p.field(245,"Que se passe-t-il ?","Le disjoncteur saute dès\nqu’on allume le salon.",102,multiline=True)
    p.field(359,"Adresse ou repère","Gounghin, Ouagadougou",62,"pin")
    p.icon("camera",38,446,20,FOREST)
    p.text(64,434,"Ajouter une photo",14,FOREST,"semibold")
    p.text(20,482,"Budget indicatif : 5 000 F CFA",14,INK,"bold")
    # Slider Material
    p.line([(28,531),(362,531)],SAND_DEEP,5)
    p.line([(28,531),(92,531)],FOREST,5)
    p.circle(92,531,10,FOREST)
    p.text(20,557,"Ce n’est pas un paiement. Le montant est confirmé à l’acceptation, puis réglé en Mobile Money ou en espèces.",12,MUTED,width=350,spacing=1.28)
    p.button(654,"Envoyer la demande",icon="send")
    return p.image


def avatar(p: Page,cx,cy,r,initials):
    p.circle(cx,cy,r,FOREST)
    p.text(cx,cy-r*.58,initials,r*.62,WHITE,"bold",anchor="ma")


def stars(p:Page,x,y,value=4.8,size=13):
    for i in range(5):
        p.icon("star",x+i*(size+2),y,size,GOLD_DEEP)


def page_technician() -> Image.Image:
    p=Page(); p.appbar("Profil")
    avatar(p,56,123,36,"IO")
    p.text(106,91,"Issa Ouédraogo",21,INK,"bold")
    stars(p,116,139,4.8,13)
    p.text(190,131,"26 avis",12,MUTED)
    x=20
    x+=p.chip(x,176,"Terminée",LEAF)+8
    x+=p.chip(x,176,"Disponible",FOREST)+8
    x+=p.chip(x,176,"1,1 km",MUTED)+8
    p.chip(20,214,"Ouagadougou",MUTED)
    p.card((20,260,370,382))
    p.text(36,275,"Prix indicatif",12,MUTED)
    p.text(36,297,"5 000 F CFA",26,FOREST_DARK,"bold")
    p.text(36,339,"Le prix final est confirmé quand le dépanneur accepte. La commission Go Dépanne est de 10 %.",11,MUTED,width=318)
    p.text(20,405,"Tableaux, disjoncteurs et prises à Ouagadougou.",15,INK,width=350)
    p.text(20,466,"Métiers",18,INK,"bold")
    p.rr((20,505,153,542),9,SAND_DEEP)
    p.icon("bolt",39,523,18,FOREST)
    p.text(56,513,"Électricité",12,INK,"medium")
    p.text(20,561,"Zone d’intervention : 25 km",12,MUTED)
    p.button(626,"Demander une intervention",icon="send")
    return p.image


def page_mission() -> Image.Image:
    p=Page(); p.appbar("Électricité")
    x=20
    x+=p.chip(x,91,"Acceptée",FOREST)+8
    p.chip(x,91,"Non payée",GOLD_DEEP)
    p.text(20,143,"Le disjoncteur saute dès qu’on allume le salon.",18,INK,"semibold",width=350)
    p.text(20,207,"Gounghin, Ouagadougou",13,MUTED)
    p.text(20,231,"Aujourd’hui · 09:41",12,MUTED)
    p.card((20,274,370,396))
    p.text(36,289,"Montant",12,MUTED)
    p.text(36,313,"5 000 F CFA",28,FOREST_DARK,"bold")
    p.text(36,353,"Confirmé par le dépanneur",11,MUTED)
    p.text(36,374,"Commission plateforme : 500 F CFA",12,INK)
    p.card((20,414,370,480))
    p.icon("phone",44,447,22,FOREST)
    p.text(62,431,"Appeler Issa Ouédraogo",13,INK,"bold")
    p.text(62,453,"+226 76 00 11 22",11,MUTED)
    p.button(502,"Ouvrir le chat",secondary=True,icon="chat")
    return p.image


def page_chat() -> Image.Image:
    p=Page(); p.appbar("Discussion")
    p.text(195,93,"Issa Ouédraogo",13,MUTED,"semibold",anchor="ma")
    p.circle(195,122,4,LEAF)
    p.text(205,114,"Disponible",11,LEAF,"semibold")
    # Messages du vrai composant ChatScreen.
    p.rr((20,173,282,254),16,WHITE,LINE,1)
    p.text(36,188,"Bonjour Awa, j’ai bien reçu\nvotre demande.",14,INK,"medium",spacing=1.3)
    p.text(36,233,"09:42",10,MUTED)
    p.rr((99,277,370,341),16,FOREST)
    p.text(115,291,"Merci ! Vous arrivez quand ?",14,WHITE,"medium")
    p.text(115,321,"09:43",10,"#C5DDD4")
    p.rr((20,365,300,447),16,WHITE,LINE,1)
    p.text(36,380,"Je suis en route. J’arrive\ndans environ 15 minutes.",14,INK,"medium",spacing=1.3)
    p.text(36,426,"09:44",10,MUTED)
    p.rr((128,478,370,542),16,FOREST)
    p.text(144,492,"Parfait, je vous attends.",14,WHITE,"medium")
    p.text(144,522,"09:44",10,"#C5DDD4")
    p.rr((20,704,318,770),16,WHITE,LINE,1)
    p.text(36,729,"Votre message",13,MUTED,"medium")
    p.circle(348,737,25,FOREST)
    p.icon("send",348,737,20,WHITE)
    return p.image


def page_payment() -> Image.Image:
    p=Page(); p.appbar("Paiement",help=True)
    p.text(20,90,"Mobile Money",28,INK,"bold")
    p.text(20,132,"Règlement de l’intervention. La plateforme retient sa commission, le reste est reversé au dépanneur.",12,MUTED,width=350)
    p.card((20,202,370,282))
    p.text(36,216,"Le disjoncteur saute dès qu’on allume le salon.",11,MUTED,width=318)
    p.text(36,243,"5 000 F CFA",28,FOREST_DARK,"bold")
    # SegmentedButton : option « Sur mon numéro » sélectionnée.
    p.rr((20,304,370,350),99,SAND_DEEP)
    p.rr((194,307,367,347),99,FOREST)
    p.text(107,316,"Page SasPay",12,MUTED,"semibold",anchor="ma")
    p.text(280,316,"Sur mon numéro",12,WHITE,"semibold",anchor="ma")
    p.field(368,"Réseau","Orange Money",62)
    p.circle(338,406,8,ORANGE)
    p.field(442,"Numéro à débiter","+226  70 11 22 33",62)
    p.button(530,"Envoyer la demande")
    p.button(594,"Vérifier le paiement",secondary=True)
    p.text(20,680,"Paiement hors application",14,INK,"bold")
    p.text(20,709,"Pour une intervention physique, Google Play autorise le règlement direct. Si le client paie en espèces, la commission reste due par le dépanneur.",11,MUTED,width=350)
    return p.image


def logo_image(size: int) -> Image.Image:
    src=Image.open(ASSETS/"brand/logo.png").convert("RGBA").crop((190,185,835,835))
    src=src.resize((size,size),Image.Resampling.LANCZOS)
    src.putalpha(rounded_mask((size,size),round(size*.24)))
    return src


def make_gradient(top: str, bottom: str, glow: str | None = None) -> Image.Image:
    y=np.linspace(0,1,H,dtype=np.float32)[:,None,None]
    a=np.array(rgb(top),dtype=np.float32)[None,None,:]
    b=np.array(rgb(bottom),dtype=np.float32)[None,None,:]
    arr=np.repeat(a*(1-y)+b*y,W,axis=1)
    if glow:
        yy,xx=np.mgrid[0:H,0:W]
        dist=((xx-W*.82)/(W*.8))**2+((yy-H*.15)/(H*.45))**2
        alpha=np.exp(-dist*5)[...,None]*.20
        gc=np.array(rgb(glow),dtype=np.float32)[None,None,:]
        arr=arr*(1-alpha)+gc*alpha
    return Image.fromarray(np.uint8(np.clip(arr,0,255)),"RGB").convert("RGBA")


BG_SAND=make_gradient("#FAF7F0",SAND,GOLD)
BG_GREEN=make_gradient(FOREST_DARK,FOREST_DEEP,LEAF)
BG_DEEP=make_gradient(FOREST_DEEP,"#041712",FOREST)


def add_texture(im: Image.Image, t: float, dark=False, intensity=1.0):
    d=ImageDraw.Draw(im,"RGBA")
    col=(228,180,35,round(28*intensity)) if dark else (15,110,86,round(18*intensity))
    # Grand cercle technique discret, inspiré du bouclier du logo.
    cx=W*.88+math.sin(t*.35)*20; cy=H*.20
    for r in (230,310,390):
        d.ellipse((cx-r,cy-r,cx+r,cy+r),outline=col,width=2)
    d.arc((-240,H*.67-240,240,H*.67+240),round(t*8)%360,round(t*8)%360+190,fill=col,width=3)
    for i in range(12):
        x=(i*173+90)%W; y=(i*257+160)%H
        a=round((12+8*math.sin(t+i))*intensity)
        d.ellipse((x,y,x+4,y+4),fill=(228,180,35,a) if dark else (15,110,86,a))


def headline(im: Image.Image, t: float, kicker: str, lines: list[str], sub: str = "", dark=False,
             y=104, size=68, center=False):
    layer=Image.new("RGBA",(W,H),(0,0,0,0)); d=ImageDraw.Draw(layer)
    color=WHITE if dark else INK
    x=W/2 if center else 70
    align="center" if center else "left"
    anchor="ma" if center else "la"
    p=progress(t,.05,.55); e=out_cubic(p)
    d.text((x,y-14+(1-e)*16),kicker.upper(),font=font(20,"bold"),fill=GOLD if dark else FOREST,anchor=anchor)
    # Suivi typographique léger pour le surtitre.
    for i,line in enumerate(lines):
        p=progress(t,.15+i*.12,.65); e=out_back(p)
        yy=y+62+i*(size*1.02)+(1-e)*60
        layer_line=Image.new("RGBA",(W,round(size*1.5)),(0,0,0,0))
        ld=ImageDraw.Draw(layer_line)
        ld.text((x,0),line,font=font(size,"bold"),fill=color,anchor=anchor)
        layer_line.putalpha(layer_line.getchannel("A").point(lambda a:round(a*clamp(p))))
        alpha_composite_at(layer,layer_line,(0,yy))
    if sub:
        p=progress(t,.48,.65)
        yy=y+62+len(lines)*(size*1.02)+20
        d.text((x,yy),sub,font=font(27,"medium"),fill="#C4D8D0" if dark else MUTED,anchor=anchor,align=align)
        # L'opacité est appliquée au sous-titre via un calque dédié pour éviter tout artefact.
    alpha_composite_at(im,layer)


def floating_chip(im:Image.Image,x,y,text,icon="check",dark=False,p=1.0,accent=FOREST):
    p=clamp(p)
    if p<=0:return
    e=out_back(p)
    f=font(23,"bold"); tw=f.getlength(text)
    w=round(tw+82); h=58
    layer=Image.new("RGBA",(w+30,h+30),(0,0,0,0)); d=ImageDraw.Draw(layer)
    d.rounded_rectangle((10,12,w+10,h+12),29,fill=(0,0,0,30))
    d.rounded_rectangle((5,5,w+5,h+5),29,fill=rgba(WHITE if not dark else FOREST_DARK,245),outline=rgba(LINE if not dark else LEAF,180),width=1)
    d.ellipse((18,17,42,41),fill=rgba(accent,30))
    # Icône check minimaliste.
    d.line((24,29,28,33,36,24),fill=accent,width=3,joint="curve")
    d.text((53,15),text,font=f,fill=INK if not dark else WHITE)
    layer=layer.resize((max(1,round(layer.width*e)),max(1,round(layer.height*e))),Image.Resampling.LANCZOS)
    alpha_composite_at(im,layer,(x+(w+30-layer.width)/2,y+(h+30-layer.height)/2))


def phone_image(page: Image.Image, width: int) -> Image.Image:
    ph=round(width*844/390)
    bezel=18
    body=Image.new("RGBA",(width+bezel*2,ph+bezel*2),(0,0,0,0))
    d=ImageDraw.Draw(body)
    d.rounded_rectangle((0,0,body.width-1,body.height-1),round(width*.105),fill=rgba("#10221C"),outline=rgba("#355047"),width=2)
    scr=page.resize((width,ph),Image.Resampling.LANCZOS)
    scr.putalpha(rounded_mask((width,ph),round(width*.075)))
    body.alpha_composite(scr,(bezel,bezel))
    # Boutons latéraux et reflet très léger du châssis.
    d.rounded_rectangle((body.width-3,body.height*.20,body.width,body.height*.31),2,fill=rgba("#527066"))
    d.rounded_rectangle((0,body.height*.17,2,body.height*.25),2,fill=rgba("#527066"))
    return body


def place_phone(im: Image.Image, phone: Image.Image, cx: float, y: float, angle=0, scale=1.0,
                opacity=1.0, shadow=True):
    obj=phone
    if abs(scale-1)>0.001:
        obj=obj.resize((round(obj.width*scale),round(obj.height*scale)),Image.Resampling.LANCZOS)
    if abs(angle)>.01:
        obj=obj.rotate(angle,Image.Resampling.BICUBIC,expand=True)
    if opacity<1:
        obj=obj.copy(); obj.putalpha(obj.getchannel("A").point(lambda a:round(a*clamp(opacity))))
    x=round(cx-obj.width/2); yy=round(y)
    if shadow:
        sh=Image.new("RGBA",obj.size,(0,0,0,0))
        alpha=obj.getchannel("A").point(lambda a:round(a*.32))
        sh.putalpha(alpha)
        sh=sh.filter(ImageFilter.GaussianBlur(24))
        alpha_composite_at(im,sh,(x+8,yy+28))
    alpha_composite_at(im,obj,(x,yy))


def tap_feedback(im:Image.Image,x,y,p):
    if not 0<p<1:return
    d=ImageDraw.Draw(im,"RGBA")
    r=lerp(12,70,p); a=round(150*(1-p))
    d.ellipse((x-r,y-r,x+r,y+r),outline=(228,180,35,a),width=5)
    if p<.35:d.ellipse((x-13,y-13,x+13,y+13),fill=(228,180,35,round(180*(1-p/.35))))


def scene_intro(t:float)->Image.Image:
    im=BG_DEEP.copy(); add_texture(im,t,True,1.5)
    d=ImageDraw.Draw(im,"RGBA")
    # Rayons dorés animés.
    cx,cy=W/2,650
    for i in range(20):
        a=i*math.tau/20+t*.13
        r1,r2=300,460+40*math.sin(i*2.1)
        d.line((cx+math.cos(a)*r1,cy+math.sin(a)*r1,cx+math.cos(a)*r2,cy+math.sin(a)*r2),fill=(228,180,35,25),width=3)
    p=out_back(progress(t,.05,.8)); size=max(1,round(230*p))
    if size>1:
        lg=logo_image(size)
        # Halo lumineux.
        halo=Image.new("RGBA",(size+160,size+160),(0,0,0,0)); hd=ImageDraw.Draw(halo)
        hd.ellipse((30,30,size+130,size+130),fill=(228,180,35,70)); halo=halo.filter(ImageFilter.GaussianBlur(45))
        alpha_composite_at(im,halo,(cx-halo.width/2,cy-halo.height/2))
        alpha_composite_at(im,lg,(cx-size/2,cy-size/2))
    # Le titre arrive après le logo.
    p1=out_cubic(progress(t,.45,.65)); p2=out_cubic(progress(t,.65,.65))
    d.text((cx,935+(1-p1)*70),"Une panne ?",font=font(94,"bold"),fill=rgba(WHITE,round(255*p1)),anchor="ma")
    d.text((cx,1050+(1-p2)*70),"Respirez.",font=font(108,"bold"),fill=rgba(GOLD,round(255*p2)),anchor="ma")
    p3=smooth(progress(t,1.15,.65))
    d.text((cx,1205),"Le bon dépanneur, sans tourner en rond.",font=font(30,"medium"),fill=rgba("#D3E1DB",round(255*p3)),anchor="ma")
    # Trois points qui rythment la promesse.
    for i in range(3):
        a=round(255*smooth(progress(t,1.55+i*.12,.4)))
        d.ellipse((cx-42+i*42,1340,cx-30+i*42,1352),fill=(228,180,35,a))
    d.text((cx,1720),"GO DÉPANNE",font=font(24,"bold"),fill=rgba(WHITE,round(180*smooth(progress(t,1.6,.5)))),anchor="ma")
    d.text((cx,1765),"OUAGADOUGOU · BURKINA FASO",font=font(18,"medium"),fill=rgba("#A9C4B9",round(180*smooth(progress(t,1.7,.5)))),anchor="ma")
    return im


def scene_home(t:float)->Image.Image:
    im=BG_SAND.copy(); add_texture(im,t)
    headline(im,t,"L’application Go Dépanne",["Le bon pro,","tout près de vous."],"Électricité, plomberie, mécanique et plus.",y=95,size=72)
    e=out_cubic(progress(t,.25,.85)); bob=math.sin(t*1.8)*7
    place_phone(im,PHONES["home"],W/2,515+(1-e)*260+bob,angle=lerp(-5,0,e),opacity=e)
    # Chips de services, synchronisés avec la grille de la vraie page.
    labels=[("Électricité",FOREST),("Plomberie","#1B6E86"),("Mécanique","#8A5A12")]
    totalw=950; start=(W-totalw)/2
    for i,(label,c) in enumerate(labels):
        floating_chip(im,start+i*325,1725,label,p=progress(t,1+i*.15,.5),accent=c)
    return im


def scene_request(t:float)->Image.Image:
    im=BG_SAND.copy(); add_texture(im,t)
    headline(im,t,"Simple et rapide",["Votre demande","en quelques gestes."],"Décrivez le problème, on s’occupe de la suite.",y=90,size=69)
    e=out_cubic(progress(t,.18,.8))
    place_phone(im,PHONES["request"],W/2,480+(1-e)*250,angle=lerp(4,0,e),opacity=e)
    # Retour tactile sur le bouton réel « Envoyer la demande ».
    tap_feedback(im,W/2,480+681*(570/390),progress(t,2.35,.7))
    steps=[("1","Décrivez"),("2","Localisez"),("3","Envoyez")]
    for i,(num,label) in enumerate(steps):
        p=progress(t,.8+i*.35,.55); e2=out_back(p)
        if p<=0:continue
        x=55+i*345; y=1720
        layer=Image.new("RGBA",(310,110),(0,0,0,0));d=ImageDraw.Draw(layer)
        d.rounded_rectangle((0,0,300,96),28,fill=rgba(WHITE,245),outline=rgba(LINE),width=2)
        d.ellipse((18,20,74,76),fill=FOREST)
        d.text((46,29),num,font=font(28,"bold"),fill=WHITE,anchor="ma")
        d.text((91,30),label,font=font(26,"bold"),fill=INK)
        layer=layer.resize((max(1,round(layer.width*e2)),max(1,round(layer.height*e2))),Image.Resampling.LANCZOS)
        alpha_composite_at(im,layer,(x+(310-layer.width)/2,y+(110-layer.height)/2))
    return im


def scene_technician(t:float)->Image.Image:
    im=BG_GREEN.copy();add_texture(im,t,True)
    headline(im,t,"La confiance, dès le départ",["Des dépanneurs","validés."],"Des profils vérifiés par l’équipe Go Dépanne.",dark=True,y=90,size=72)
    e=out_cubic(progress(t,.2,.85))
    place_phone(im,PHONES["technician"],W*.53,490+(1-e)*260,angle=lerp(-4,0,e),opacity=e)
    floating_chip(im,65,1120,"Profil vérifié",dark=True,p=progress(t,1.05,.55),accent=LEAF)
    floating_chip(im,560,1270,"4,8 / 5 · 26 avis",dark=True,p=progress(t,1.35,.55),accent=GOLD_DEEP)
    floating_chip(im,85,1450,"À 1,1 km",dark=True,p=progress(t,1.65,.55),accent=FOREST)
    return im


def scene_tracking(t:float)->Image.Image:
    im=BG_SAND.copy();add_texture(im,t)
    headline(im,t,"Du premier message à l’arrivée",["Restez en contact,","à chaque étape."],"Suivez la mission et échangez dans le chat.",y=88,size=66)
    e=out_cubic(progress(t,.18,.75))
    place_phone(im,PHONES["mission"],W*.37,510+(1-e)*210,angle=-4,scale=.93,opacity=e)
    e2=out_cubic(progress(t,1.35,.8))
    place_phone(im,PHONES["chat"],W*.76+(1-e2)*350,625,angle=lerp(9,3,e2),scale=.93,opacity=e2)
    # Notification discrète au-dessus du second téléphone.
    floating_chip(im,495,1570,"Issa arrive dans 15 min",p=progress(t,2.3,.6),accent=FOREST)
    return im


def scene_payment(t:float)->Image.Image:
    im=BG_GREEN.copy();add_texture(im,t,True)
    headline(im,t,"Après l’intervention",["Payez en toute","simplicité."],"Mobile Money ou espèces, directement dans l’app.",dark=True,y=90,size=72)
    e=out_cubic(progress(t,.2,.85))
    place_phone(im,PHONES["payment"],W/2,480+(1-e)*250,angle=lerp(4,0,e),opacity=e)
    # Logos textuels, sans ajouter de marques graphiques non fournies.
    p=progress(t,1.05,.6)
    if p>0:
        layer=Image.new("RGBA",(850,100),(0,0,0,0));d=ImageDraw.Draw(layer)
        d.rounded_rectangle((0,0,400,88),28,fill=rgba(WHITE,245))
        d.ellipse((25,19,75,69),fill=ORANGE)
        d.text((94,23),"Orange Money",font=font(30,"bold"),fill=INK)
        d.rounded_rectangle((430,0,830,88),28,fill=rgba(WHITE,245))
        d.ellipse((455,19,505,69),fill=MOOV)
        d.text((525,23),"Moov Money",font=font(30,"bold"),fill=INK)
        layer=layer.resize((max(1,round(layer.width*out_back(p))),max(1,round(layer.height*out_back(p)))),Image.Resampling.LANCZOS)
        alpha_composite_at(im,layer,((W-layer.width)/2,1720))
    return im


def scene_outro(t:float)->Image.Image:
    im=BG_DEEP.copy();add_texture(im,t,True,1.5)
    d=ImageDraw.Draw(im,"RGBA")
    # Vagues de soulagement et petites étincelles.
    for i in range(5):
        r=320+i*115+math.sin(t*.8+i)*12
        d.arc((W/2-r,410-r,W/2+r,410+r),195,345,fill=(228,180,35,30-i*3),width=3)
    e=out_back(progress(t,.05,.8));sz=max(1,round(200*e))
    if sz>1:alpha_composite_at(im,logo_image(sz),(W/2-sz/2,225))
    p=progress(t,.35,.7)
    d.text((W/2,525+(1-out_cubic(p))*55),"Go Dépanne",font=font(96,"bold"),fill=rgba(WHITE,round(255*p)),anchor="ma")
    p2=smooth(progress(t,.65,.6))
    d.text((W/2,650),"Le bon dépanneur,",font=font(43,"semibold"),fill=rgba(GOLD,round(255*p2)),anchor="ma")
    d.text((W/2,710),"sans tourner en rond.",font=font(43,"semibold"),fill=rgba(GOLD,round(255*p2)),anchor="ma")
    p3=out_back(progress(t,1.0,.65))
    if p3>0:
        bw,bh=round(760*p3),104
        x=(W-bw)/2;y=885
        d.rounded_rectangle((x,y,x+bw,y+bh),52,fill=GOLD)
        if p3>.75:
            d.text((W/2,y+24),"TÉLÉCHARGEZ L’APPLICATION",font=font(31,"bold"),fill=FOREST_DEEP,anchor="ma")
    p4=smooth(progress(t,1.3,.6))
    d.text((W/2,1060),"Disponible sur Android",font=font(30,"semibold"),fill=rgba(WHITE,round(255*p4)),anchor="ma")
    d.text((W/2,1115),"Ouagadougou et les villes du Burkina",font=font(25,"medium"),fill=rgba("#B9D0C6",round(255*p4)),anchor="ma")
    # Rappel des trois bénéfices.
    benefits=[("validated","Pros validés"),("fast","Demande rapide"),("payment","Paiement simple")]
    for i,(_,label) in enumerate(benefits):
        p=progress(t,1.55+i*.13,.5)
        if p<=0:continue
        x=225+i*315
        d.ellipse((x-8,1325,x+8,1341),fill=rgba(GOLD,round(255*p)))
        d.text((x,1370),label,font=font(22,"semibold"),fill=rgba(WHITE,round(255*p)),anchor="ma")
    d.line((160,1620,920,1620),fill=(255,255,255,35),width=2)
    d.text((W/2,1680),"UNE PANNE ? GO DÉPANNE.",font=font(22,"bold"),fill=rgba(WHITE,200),anchor="ma")
    return im


PAGES: dict[str,Image.Image]={}
PHONES: dict[str,Image.Image]={}
SCENES=[
    (0.0,3.5,scene_intro),
    (3.5,8.5,scene_home),
    (8.5,13.0,scene_request),
    (13.0,18.0,scene_technician),
    (18.0,22.5,scene_tracking),
    (22.5,26.5,scene_payment),
    (26.5,30.0,scene_outro),
]


def prepare():
    BUILD.mkdir(parents=True,exist_ok=True)
    makers={"home":page_home,"request":page_request,"technician":page_technician,
            "mission":page_mission,"chat":page_chat,"payment":page_payment}
    widths={"home":600,"request":570,"technician":590,"mission":540,"chat":540,"payment":575}
    for name,maker in makers.items():
        PAGES[name]=maker()
        PHONES[name]=phone_image(PAGES[name],widths[name])


def render_frame(time_s:float)->Image.Image:
    idx=len(SCENES)-1
    for i,(start,end,_) in enumerate(SCENES):
        if start<=time_s<end:
            idx=i;break
    start,end,fn=SCENES[idx]
    local=time_s-start
    current=fn(local)
    # Fondu enchaîné de 12 images entre chaque chapitre.
    transition=.4
    if idx>0 and local<transition:
        ps,pe,pfn=SCENES[idx-1]
        previous=pfn(pe-ps+local)
        current=Image.blend(previous.convert("RGB"),current.convert("RGB"),smooth(local/transition)).convert("RGBA")
    return current.convert("RGB")


def save_stills():
    prepare()
    for name,page in PAGES.items():
        page.convert("RGB").save(BUILD/f"page-{name}.png")
    # Planche de contrôle : une image par chapitre.
    times=[2.2,6.2,11.2,16.0,21.2,25.0,28.7]
    thumbs=[]
    for i,t in enumerate(times):
        frame=render_frame(t)
        frame.save(BUILD/f"scene-{i+1}.jpg",quality=92)
        thumb=frame.resize((270,480),Image.Resampling.LANCZOS)
        thumbs.append(thumb)
    board=Image.new("RGB",(270*4,480*2+80),rgb(FOREST_DEEP))
    d=ImageDraw.Draw(board)
    for i,thumb in enumerate(thumbs):
        x=(i%4)*270;y=(i//4)*480
        board.paste(thumb,(x,y))
        d.text((x+14,y+14),str(i+1),font=font(20,"bold"),fill=GOLD)
    board.save(BUILD/"storyboard.jpg",quality=92)
    render_frame(28.7).save(OUT/"Go-Depanne-Affiche.jpg",quality=95)
    print(f"Plans et pages enregistrés dans {BUILD}")


def add_tone(track, start, duration, freq, amp=.1, kind="pluck", pan=0.0):
    sr=48000
    n=round(duration*sr); off=round(start*sr)
    if off>=len(track) or n<=0:return
    n=min(n,len(track)-off)
    t=np.arange(n,dtype=np.float64)/sr
    if kind=="kick":
        phase=2*np.pi*(75*t+55*(1-np.exp(-t*24))/24)
        sig=np.sin(phase)*np.exp(-t*9)
        sig+=np.random.default_rng(off+3).normal(0,.10,n)*np.exp(-t*45)
    elif kind=="snare":
        rng=np.random.default_rng(off+19)
        sig=(rng.normal(0,.65,n)+.25*np.sin(2*np.pi*185*t))*np.exp(-t*17)
    elif kind=="hat":
        rng=np.random.default_rng(off+31)
        raw=rng.normal(0,1,n)
        sig=np.concatenate(([0],np.diff(raw)))*np.exp(-t*65)
    elif kind=="bass":
        sig=(np.sin(2*np.pi*freq*t)+.22*np.sin(2*np.pi*freq*2*t))*np.exp(-t*2.8)
        sig*=np.minimum(t*60,1)
    elif kind=="pad":
        sig=(np.sin(2*np.pi*freq*t)+.35*np.sin(2*np.pi*freq*2*t)+.15*np.sin(2*np.pi*freq*3*t))
        sig*=np.minimum(t*3,1)*np.minimum((duration-t)*2,1)
    else:
        sig=(np.sin(2*np.pi*freq*t)+.38*np.sin(2*np.pi*freq*2*t)+.13*np.sin(2*np.pi*freq*3*t))*np.exp(-t*5.5)
        sig*=np.minimum(t*120,1)
    sig*=amp
    track[off:off+n,0]+=sig*(1-pan)*.72
    track[off:off+n,1]+=sig*(1+pan)*.72


def make_soundtrack(path:Path):
    sr=48000; n=round(DURATION*sr)
    track=np.zeros((n,2),dtype=np.float64)
    bpm=112; beat=60/bpm
    # Chaleureux, léger et original : kalimba synthétique + rythme Afro-pop.
    roots=[146.832,130.813,116.541,130.813]  # D3, C3, Bb2, C3
    chords=[(1,1.2599,1.4983),(1,1.2599,1.4983),(1,1.1892,1.4983),(1,1.2599,1.4983)]
    total_beats=math.ceil(DURATION/beat)
    for b in range(total_beats):
        start=b*beat; bar=(b//4)%4
        root=roots[bar]
        add_tone(track,start,.42,70,.24,"kick")
        if b%2==1:add_tone(track,start,.22,180,.10,"snare",pan=.08)
        add_tone(track,start,.18,root/2,.11,"bass",pan=-.05)
        if b%4 in (1,3):add_tone(track,start+beat*.5,.15,root/2,.075,"bass")
        for half in (0,.5):
            add_tone(track,start+half*beat,.12,0,.023 if half else .032,"hat",pan=(-.35 if (b+round(half*2))%2 else .35))
        chord=chords[bar]
        for j,ratio in enumerate(chord):
            add_tone(track,start+.018*j,beat*3.7,root*ratio*2,.018,"pad",pan=(j-1)*.3)
        # Motif de kalimba syncopé.
        pattern=[0,2,1,2]
        ratio=chord[pattern[b%4]]
        add_tone(track,start+beat*.25,.52,root*ratio*4,.053,"pluck",pan=math.sin(b)*.45)
        if b%2==0:add_tone(track,start+beat*.75,.40,root*chord[(b+1)%3]*4,.035,"pluck",pan=.3)
    # Carillons de logo et ponctuations des transitions.
    for start,notes in [(0.12,[587.33,739.99,880]),(26.65,[587.33,739.99,880,1174.66])]:
        for i,f in enumerate(notes):add_tone(track,start+i*.11,1.5,f,.07,"pluck",pan=(i-1)*.2)
    for s in [3.5,8.5,13,18,22.5]:
        # Whoosh doux synthétique.
        dur=.38; nn=round(dur*sr); off=round((s-.15)*sr)
        rng=np.random.default_rng(round(s*100))
        raw=rng.normal(0,1,nn); smooth_noise=np.convolve(raw,np.ones(16)/16,mode="same")
        env=np.sin(np.linspace(0,np.pi,nn))**2
        sig=smooth_noise*env*.035
        track[off:off+nn,0]+=sig
        track[off:off+nn,1]+=sig[::-1]
    # Fondu d’entrée/sortie et normalisation anti-écrêtage.
    fade_in=np.minimum(np.arange(n)/(sr*.25),1)
    fade_out=np.minimum((n-np.arange(n))/(sr*.8),1)
    track*=np.minimum(fade_in,fade_out)[:,None]
    peak=np.max(np.abs(track))
    track*=.88/max(peak,1e-9)
    pcm=(np.clip(track,-1,1)*32767).astype("<i2")
    with wave.open(str(path),"wb") as wf:
        wf.setnchannels(2);wf.setsampwidth(2);wf.setframerate(sr);wf.writeframes(pcm.tobytes())


def render_video():
    prepare()
    output=OUT/"Go-Depanne-Motion-Design.mp4"
    silent=BUILD/"go-depanne-silent.mp4"
    audio=BUILD/"go-depanne-soundtrack.wav"
    print("Génération de la bande-son originale…",flush=True)
    make_soundtrack(audio)
    print(f"Rendu de {round(DURATION*FPS)} images en {W}×{H}…",flush=True)
    writer=imageio.get_writer(str(silent),fps=FPS,codec="libx264",quality=8,pixelformat="yuv420p",
                              macro_block_size=1,ffmpeg_params=["-preset","medium","-movflags","+faststart"])
    try:
        for i in range(round(DURATION*FPS)):
            writer.append_data(np.asarray(render_frame(i/FPS)))
            if i%90==0 or i==round(DURATION*FPS)-1:
                print(f"  {i+1}/{round(DURATION*FPS)} images ({(i+1)/FPS:.1f} s)",flush=True)
    finally:
        writer.close()
    print("Encodage final avec son AAC…",flush=True)
    ffmpeg=imageio_ffmpeg.get_ffmpeg_exe()
    subprocess.run([ffmpeg,"-y","-i",str(silent),"-i",str(audio),"-c:v","copy","-c:a","aac","-b:a","192k",
                    "-shortest","-movflags","+faststart",str(output)],check=True)
    render_frame(28.7).save(OUT/"Go-Depanne-Affiche.jpg",quality=95)
    print(f"Vidéo terminée : {output}",flush=True)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--stills",action="store_true",help="Génère les pages, les scènes et la planche de contrôle")
    parser.add_argument("--video",action="store_true",help="Génère le MP4 Full HD avec bande-son")
    args=parser.parse_args()
    if not args.stills and not args.video:args.video=True
    if args.stills:save_stills()
    if args.video:render_video()


if __name__=="__main__":
    main()
