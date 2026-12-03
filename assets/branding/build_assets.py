"""Zen Studyo logo varlıklarını tek kaynaktan üretir (SVG -> Edge headless -> PNG).

Kullanım: python -I build_assets.py <repo_kökü> <çalışma_klasörü>
"""
import os
import subprocess
import sys
import time

from PIL import Image

EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
REPO = sys.argv[1]
WORK = sys.argv[2]

FOREST = "#1A3626"
OAT = "#F4F1EA"
SAGE = "#8A9A5B"
NIGHT = "#0F1F16"
NIGHT_GREEN = "#6B9A7B"
NIGHT_BACK = "#3E5E47"
# İkon zemini: #1A3626 koyu temalı başlatıcılarda arka plana karışıyordu; bir ton açık orman yeşili
ICON_BG = "#2E5C40"

LEAF = ("M0 -290 C 104 -196, 182 -70, 170 52 C 160 156, 84 232, 0 254 "
        "C -84 232, -160 156, -170 52 C -182 -70, -104 -196, 0 -290 Z")
CARD = 'x="322" y="262" width="380" height="500" rx="56"'
LEAF_TF = "translate(512 500) rotate(28) scale(0.6)"


def mark_color(back, front, leaf, rib):
    """Renkli işaret, 1024x1024 tuvalde merkez (512,512)."""
    return f'''
    <rect {CARD} fill="{back}" transform="rotate(-11 512 512)"/>
    <g transform="rotate(5 512 512)">
      <rect {CARD} fill="{front}"/>
      <g transform="{LEAF_TF}">
        <path d="{LEAF}" fill="{leaf}"/>
        <path d="M0 250 L0 -150" stroke="{rib}" stroke-width="30" stroke-linecap="round"/>
        <path d="M0 240 L0 330" stroke="{leaf}" stroke-width="30" stroke-linecap="round"/>
      </g>
    </g>'''


def mark_mono(color, gap=14, with_back=True, tilt=5):
    """Tek renk siluet: yaprak oyuk. Temalı ikonda arka kart ince bir boşlukla ayrılır;
    bildirim simgesinde (24 dp) arka kart yok ve kart düz durur ki küçük boyutta net kalsın."""
    back = f'''
      <mask id="back" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">
        <rect width="1024" height="1024" fill="#fff"/>
        <rect {CARD} fill="#000" stroke="#000" stroke-width="{gap * 2}" transform="rotate({tilt} 512 512)"/>
      </mask>''' if with_back else ''
    back_card = f'<rect {CARD} fill="{color}" transform="rotate(-11 512 512)" mask="url(#back)"/>' if with_back else ''
    return f'''
    <defs>
      <mask id="front" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">
        <rect width="1024" height="1024" fill="#fff"/>
        <g transform="rotate({tilt} 512 512) {LEAF_TF}">
          <path d="{LEAF}" fill="#000"/>
          <path d="M0 250 L0 -150" stroke="#fff" stroke-width="30" stroke-linecap="round"/>
          <path d="M0 240 L0 330" stroke="#000" stroke-width="30" stroke-linecap="round"/>
        </g>
      </mask>{back}
    </defs>
    {back_card}
    <rect {CARD} fill="{color}" transform="rotate({tilt} 512 512)" mask="url(#front)"/>'''


def svg(body, scale=1.0, bg=None):
    inner = f'<g transform="translate(512 512) scale({scale}) translate(-512 -512)">{body}</g>'
    back = f'<rect width="1024" height="1024" fill="{bg}"/>' if bg else ''
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{back}{inner}</svg>'


def render(svg_text, size, out_path):
    """SVG'yi Edge ile size x size PNG'ye çizer (saydam zemin)."""
    html = os.path.join(WORK, "render.html")
    with open(html, "w", encoding="utf-8") as f:
        f.write('<!doctype html><html><head><style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}'
                f'svg{{display:block;width:{size}px;height:{size}px}}</style></head><body>{svg_text}</body></html>')
    shot = os.path.join(WORK, "shot.png")
    if os.path.exists(shot):
        os.remove(shot)
    subprocess.run([EDGE, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                    "--default-background-color=00000000", f"--window-size={size},{size}",
                    f"--screenshot={shot}", "file:///" + html.replace("\\", "/")],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False, timeout=60)
    for _ in range(20):
        if os.path.exists(shot):
            break
        time.sleep(0.3)
    img = Image.open(shot).convert("RGBA")
    if img.size != (size, size):
        raise SystemExit(f"beklenmeyen boyut {img.size} ({out_path})")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    img.save(out_path, optimize=True)
    return img


def save_resized(src_img, size, out_path, opaque_bg=None):
    img = src_img.resize((size, size), Image.LANCZOS)
    if opaque_bg:
        base = Image.new("RGBA", img.size, opaque_bg)
        base.alpha_composite(img)
        img = base.convert("RGB")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    img.save(out_path, optimize=True)


A = lambda *p: os.path.join(REPO, "assets", *p)
icon_colors = dict(back=SAGE, front=OAT, leaf=FOREST, rib=OAT)
light_colors = dict(back=SAGE, front=FOREST, leaf=OAT, rib=FOREST)
dark_colors = dict(back=NIGHT_BACK, front=NIGHT_GREEN, leaf=NIGHT, rib=NIGHT_GREEN)

# Kaynak SVG (marka dosyası, uygulamaya paketlenmez)
os.makedirs(A("branding"), exist_ok=True)
with open(A("branding", "logo.svg"), "w", encoding="utf-8") as f:
    f.write(svg(mark_color(**icon_colors), bg=ICON_BG))
with open(A("branding", "logo_mark_mono.svg"), "w", encoding="utf-8") as f:
    f.write(svg(mark_mono("#000000")))

# Uygulama ikonu: tam kare yeşil zemin (iOS ve eski Android kendi şeklini uygular)
full = render(svg(mark_color(**icon_colors), scale=1.1, bg=ICON_BG), 1024, A("app_icon.png"))
save_resized(full, 512, A("branding", "play_store_icon_512.png"), opaque_bg=ICON_BG)
# Uyarlanabilir ikon ön planı ve temalı ikon (Android 8+ / 13+): 66 dp güvenli alanın içinde.
# 0.8: işaret görünen dairenin ~%60'ını doldurur (sistem ikonlarıyla aynı yoğunluk; 0.68 küçük kalıyordu)
render(svg(mark_color(**icon_colors), scale=0.8), 1024, A("app_icon_foreground.png"))
# Temalı ikon tek renk: arka kartın ince şeridi tek renkte çentik gibi görünüyordu, yalnızca ön kart
render(svg(mark_mono("#FFFFFF", with_back=False), scale=0.8), 1024, A("app_icon_monochrome.png"))

# Açılış: yalnızca işaret, 4 px/dp -> işaret ~120 dp. Android 12+ görseli 288 dp tuval (1152),
# eski Android / iOS ve uygulama içi nefes animasyonu 240 dp tuval (960)
# İşaret ölçek 1'de ~520 birim genişliğinde; hedef 480 px (= 120 dp). Tuval C px ise ölçek 945 / C.
for canvas, light_name, dark_name in [(960, "splash_logo.png", "splash_logo_dark.png"),
                                      (1152, "splash_android12.png", "splash_android12_dark.png")]:
    render(svg(mark_color(**light_colors), scale=945 / canvas), canvas, A(light_name))
    render(svg(mark_color(**dark_colors), scale=945 / canvas), canvas, A(dark_name))

# Bildirim simgesi (durum çubuğu, kilit ekranı sayacı): beyaz siluet, 24 dp
mono_big = render(svg(mark_mono("#FFFFFF", with_back=False, tilt=0), scale=1.8), 768, os.path.join(WORK, "notif_768.png"))
for folder, px in [("mdpi", 24), ("hdpi", 36), ("xhdpi", 48), ("xxhdpi", 72), ("xxxhdpi", 96)]:
    save_resized(mono_big, px, os.path.join(REPO, "android", "app", "src", "main", "res", f"drawable-{folder}", "ic_stat_zen.png"))

print("tamam")
