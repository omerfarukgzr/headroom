#!/usr/bin/env python3
"""Kuyrukta bekleme raporu: hangi iş ne kadar, hangi nedenle bekledi; takılma ve sırası gelmeme izleri.

Yalnız okur: ~/.config/headroom/gunluk.jsonl (ve döndürülmüş .1). Kullanım:
    python3 -I scripts/bekleme-raporu.py [--saat 24] [--en 15]

Günlük olayları (19 Kas 2026'dan beri):
    bekliyor  bekleme nedeni değişti (tur, neden, yer, koşan/bekleyen sayısı, kademe, oda)
    ayrildi   ön planda bekleme süresi doldu, iş 75 ile döndü (dagilim: nedenlere göre saniye)
    takildi   kuyrukta iş koşmuyor, bellek sakin, iş 10 dk'dır başlamadı (digerleri: öndeki biletler)
    basladi   kuyruktaSn (bilet oluşturulalı geçen) ve dagilim
"""
import json, os, sys, time, collections, datetime

saat = 24.0
en = 15
a = sys.argv[1:]
if "--saat" in a: saat = float(a[a.index("--saat") + 1])
if "--en" in a: en = int(a[a.index("--en") + 1])

dizin = os.environ.get("HEADROOM_DIZIN") or os.path.expanduser("~/.config/headroom")
olaylar = []
for ad in ("gunluk.jsonl.1", "gunluk.jsonl"):
    yol = os.path.join(dizin, ad)
    if not os.path.exists(yol): continue
    for satir in open(yol, encoding="utf-8"):
        try: olaylar.append(json.loads(satir))
        except ValueError: pass
sinir = time.time() - saat * 3600
olaylar = [o for o in olaylar if o.get("zaman", 0) >= sinir]
olaylar.sort(key=lambda o: o.get("zaman", 0))

def zaman(t): return datetime.datetime.fromtimestamp(t).strftime("%d.%m %H:%M")
def sure(s):
    s = int(s or 0)
    return f"{s // 60} dk {s % 60} sn" if s >= 60 else f"{s} sn"
def ad(o): return (o.get("isAdi") or o.get("komut") or "?")[:34]

basladi = [o for o in olaylar if o.get("olay") == "basladi"]
print(f"son {saat:g} saat: {len(basladi)} iş başladı")
if not basladi: sys.exit(0)

bek = sorted((o.get("kuyruktaSn", o.get("bekleme", 0)) or 0) for o in basladi)
n = len(bek)
print(f"kuyrukta bekleme  ortanca {sure(bek[n // 2])}  %90 {sure(bek[int(n * .9)])}  en çok {sure(bek[-1])}"
      f"  | 1 dk üstü {sum(b > 60 for b in bek)}  5 dk üstü {sum(b > 300 for b in bek)}  15 dk üstü {sum(b > 900 for b in bek)}")

toplam = collections.Counter()
for o in basladi:
    for k, v in (o.get("dagilim") or {}).items(): toplam[k] += v
if toplam:
    print("bekleme süresinin nedenlere dağılımı (yeni kayıtlarda):",
          ", ".join(f"{k} {sure(v)}" for k, v in toplam.most_common()))

print(f"\nen uzun bekleyen {en} iş")
for o in sorted(basladi, key=lambda o: -(o.get("kuyruktaSn", o.get("bekleme", 0)) or 0))[:en]:
    b = o.get("kuyruktaSn", o.get("bekleme", 0))
    d = o.get("dagilim")
    dd = (" · " + ", ".join(f"{k} {sure(v)}" for k, v in sorted(d.items(), key=lambda x: -x[1]))) if d else ""
    print(f"  {zaman(o['zaman'])}  {o.get('fis', ''):5} {ad(o):34} {sure(b):>11}  {o.get('oturum', '')[:22]}{dd}")

# Bir biletin bekleme yolculuğu: bekliyor geçişleri ve ayrılmalar.
yol = collections.defaultdict(list)
for o in olaylar:
    if o.get("olay") in ("bekliyor", "ayrildi", "takildi", "basladi", "bitti"): yol[o.get("id")].append(o)

tak = [o for o in olaylar if o.get("olay") == "takildi"]
print(f"\ntakılma: {len(tak)}")
for o in tak:
    print(f"  {zaman(o['zaman'])}  {o.get('fis', ''):5} {ad(o)}  {sure(o.get('beklenen'))} bekledi, neden {o.get('tur')}: {o.get('neden', '')[:120]}")
    for x in o.get("digerleri") or []: print(f"      öndeki/yanındaki: {x}")

ayr = [o for o in olaylar if o.get("olay") == "ayrildi"]
if ayr:
    c = collections.Counter(o.get("tur") for o in ayr)
    print(f"\nön planda 75 ile dönen: {len(ayr)} ({', '.join(f'{k} {v}' for k, v in c.most_common())})")

# Sırası gelmeyen: bekliyor kaydı olup hiç başlamayan ve artık kuyrukta olmayan biletler.
canli = {os.path.splitext(f)[0] for f in os.listdir(os.path.join(dizin, "biletler"))} if os.path.isdir(os.path.join(dizin, "biletler")) else set()
basla_id = {o.get("id") for o in basladi}
gelmedi = [(i, v) for i, v in yol.items() if i not in basla_id and any(x.get("olay") == "bekliyor" for x in v)]
print(f"\nhiç başlamayan (kuyruğa girip bekledi, başlamadan gitti ya da hâlâ bekliyor): {len(gelmedi)}")
for i, v in gelmedi[-en:]:
    son = v[-1]
    durum = "hâlâ kuyrukta" if i in canli else "kuyruktan çıktı"
    turlar = " → ".join(dict.fromkeys(x.get("tur", "?") for x in v if x.get("olay") == "bekliyor"))
    print(f"  {zaman(v[0]['zaman'])}  {son.get('fis', ''):5} {ad(son):34} {durum:15} {turlar}")
