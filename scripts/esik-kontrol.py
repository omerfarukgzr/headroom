#!/usr/bin/env python3
"""Bellek kapısının iki kademesini ölçümle karşılaştırır: `python3 -I scripts/esik-kontrol.py`

`~/.config/headroom/olcum.jsonl` (yoksa eski `~/.config/sira`; ve `.1`) içindeki dakikalık hızları okur. Mac'in gerçekten zorlandığı anları sistem
işlemci payından çıkarır (>= %45 zorlanıyor, < %30 rahat) ve iki kademenin eşiklerini (ayarlar.json ya da varsayılan)
ve birkaç adayı bu anlarla karşılaştırır: zorlananı ne kadar yakalıyor, rahatken ne kadar tetikleniyor.
  hafif ("zorlanıyor", işler tek tek): swapin > swapinKapat YA DA decompress > decompKapat
  ağır  ("sıkıştı", iş başlamaz):     (swapin > agirSwapin VE swapout > agirSwapout) YA DA decompress > agirDecomp
Tablo anlık ölçümdür (histerezissiz): kapı bir kademeye çıkınca `sakinSure` sn daha orada kalır, bu yüzden kapının
o kademede geçirdiği süre tablodaki tetiklenmeden biraz uzundur. Yalnız okur, hiçbir şeyi değiştirmez.

Ölçüm dosyası 300 KB'ta döner (yaklaşık üç gün tutar); karşılaştırma o pencereyle sınırlıdır. Tek günlük veriyle
eşik seçerken aşırı uydurmaya dikkat: sınırı rahat dakikaların en yükseğinden belirgin yukarıda tut.
"""
import json
import os
import time

DIZIN = (os.environ.get("HEADROOM_DIZIN") or os.environ.get("SIRA_DIZIN")
         or next((d for d in map(os.path.expanduser, ("~/.config/headroom", "~/.config/sira")) if os.path.isdir(d)),
                 os.path.expanduser("~/.config/headroom")))
ZOR, RAHAT = 45, 30
VARSAYILAN = {"swapinKapat": 2500, "decompKapat": 80000, "agirSwapin": 4000, "agirSwapout": 2000, "agirDecomp": 100000}


def oku():
    yol = os.path.join(DIZIN, "olcum.jsonl")
    satirlar = []
    for dosya in (yol + ".1", yol):
        if os.path.exists(dosya):
            for s in open(dosya, encoding="utf-8"):
                try:
                    j = json.loads(s)
                except ValueError:
                    continue
                if "sistem" in j:
                    j.setdefault("swapout", 0)
                    satirlar.append(j)
    return sorted(satirlar, key=lambda j: j["zaman"])


def esikler():
    a = {}
    try:
        a = json.load(open(os.path.join(DIZIN, "ayarlar.json"), encoding="utf-8"))
    except (OSError, ValueError):
        pass
    e = {k: a.get(k, v) for k, v in VARSAYILAN.items()}
    # Sürüm 1 dosyası: eski varsayılan decompKapat 150 000 yeni varsayılana taşınır (Ayarlar.surum1den2ye).
    sakin = a.get("sakinSure", 15)
    if a.get("surum", 1) < 2:
        if e["decompKapat"] == 150000:
            e["decompKapat"] = VARSAYILAN["decompKapat"]
        if sakin == 30:
            sakin = 15
    return e, sakin


def hafif(si, de):
    return lambda j: j["swapin"] > si or j["decomp"] > de


def agir(si, so, de):
    return lambda j: (j["swapin"] > si and j["swapout"] > so) or j["decomp"] > de


def ozet(ad, liste, alan):
    v = sorted(j[alan] for j in liste)
    if not v:
        return f"  {ad:12} {alan:8} veri yok"
    return f"  {ad:12} {alan:8} ortanca {v[len(v) // 2]:>7}  %90 {v[int(len(v) * 0.9)]:>7}  en çok {v[-1]:>7}"


def tablo(baslik, kurallar, r, zor, orta, rahat):
    n = len(r)
    print(f"\n{baslik:52} zorlananı yakalar   arada   rahatken tetiklenir   hepsi")
    for ad, f in kurallar:
        print(f"{ad:52} {sum(map(f, zor)):>3}/{len(zor):<3} %{100 * sum(map(f, zor)) / max(1, len(zor)):<3.0f}"
              f"   {sum(map(f, orta)):>3}/{len(orta):<3}   {sum(map(f, rahat)):>3}/{len(rahat):<3} %{100 * sum(map(f, rahat)) / max(1, len(rahat)):<4.1f}"
              f"        %{100 * sum(map(f, r)) / n:.0f}")


def main():
    r = oku()
    if not r:
        print("ölçüm yok:", DIZIN)
        return
    n = len(r)
    saat = lambda t: time.strftime("%d.%m %H:%M", time.localtime(t))
    zor = [j for j in r if j["sistem"] >= ZOR]
    rahat = [j for j in r if j["sistem"] < RAHAT]
    orta = [j for j in r if RAHAT <= j["sistem"] < ZOR]
    print(f"ölçüm {n} | {saat(r[0]['zaman'])} – {saat(r[-1]['zaman'])}")
    print(f"zorlanan {len(zor)} (%{100 * len(zor) / n:.0f}) | arada {len(orta)} | rahat {len(rahat)} (%{100 * len(rahat) / n:.0f})")
    kapali = sum(1 for j in r if j["sikisma"])
    print(f"kayıttaki 'sikisma' (eski satırda tek kademeli kapı, yenide ağır kademe): {kapali} (%{100 * kapali / n:.0f})"
          f" | rahatken {sum(1 for j in rahat if j['sikisma'])} | zorlanırken açık {sum(1 for j in zor if not j['sikisma'])}")
    yeni = [j for j in r if "kademe" in j]
    if yeni:
        say = {k: sum(1 for j in yeni if j["kademe"] == k) for k in ("sakin", "zorlaniyor", "sikisti")}
        print(f"kademeli kayıt {len(yeni)}: sakin {say['sakin']}, zorlanıyor {say['zorlaniyor']}, sıkıştı {say['sikisti']}"
              f" | rahatken sıkıştı {sum(1 for j in yeni if j['kademe'] == 'sikisti' and j['sistem'] < RAHAT)}")

    print("\nsinyallerin dağılımı (sayfa/sn)")
    for alan in ("swapin", "swapout", "decomp"):
        print(ozet("rahatken", rahat, alan))
        print(ozet("zorlanırken", zor, alan))

    e, sakin = esikler()
    print(f"\nşimdiki eşikler: hafif swapin>{e['swapinKapat']} | decomp>{e['decompKapat']}; ağır (swapin>{e['agirSwapin']} &"
          f" swapout>{e['agirSwapout']}) | decomp>{e['agirDecomp']}; sakinSure {sakin}")
    tablo("hafif (zorlanıyor), anlık", [
        (f"şimdiki: swapin>{e['swapinKapat']} | decomp>{e['decompKapat']}", hafif(e["swapinKapat"], e["decompKapat"])),
        ("swapin>2500 | decomp>70k", hafif(2500, 70000)),
        ("swapin>2500 | decomp>90k", hafif(2500, 90000)),
        ("swapin>3000 | decomp>80k", hafif(3000, 80000)),
    ], r, zor, orta, rahat)
    tablo("ağır (sıkıştı), anlık", [
        (f"şimdiki: (si>{e['agirSwapin']} & so>{e['agirSwapout']}) | de>{e['agirDecomp']}",
         agir(e["agirSwapin"], e["agirSwapout"], e["agirDecomp"])),
        ("(si>4000 & so>2000) | de>110k", agir(4000, 2000, 110000)),
        ("(si>3000 & so>2000) | de>100k", agir(3000, 2000, 100000)),
        ("(si>5000 & so>3000) | de>110k", agir(5000, 3000, 110000)),
        ("eski tek kapı: swapin>2500 | decomp>80k", hafif(2500, 80000)),
    ], r, zor, orta, rahat)
    sert = [j for j in r if j["sistem"] >= 55]
    f = agir(e["agirSwapin"], e["agirSwapout"], e["agirDecomp"])
    print(f"\nsistem payı >= %55 olan {len(sert)} ölçümden ağır kademe {sum(map(f, sert))} tanesini yakalıyor")
    hepsi = [j for j in rahat if hafif(e["swapinKapat"], e["decompKapat"])(j) or f(j)]
    for j in hepsi:
        print(f"  rahatken tetiklenen: {saat(j['zaman'])} sistem %{j['sistem']} swapin {j['swapin']} swapout {j['swapout']}"
              f" decomp {j['decomp']}")


if __name__ == "__main__":
    main()
