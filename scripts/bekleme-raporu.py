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

# ---------------------------------------------------------------------------------------------------------------------
# Faz 3: yeni kural (çekirdek kapasitesi) ile karşılaştırma.
#   1. Gölge kayıtları (golge olayları, basladi'daki golge/golgeIlk): yeni kural ne zaman başlatırdı, ne kadar bekleme
#      azalırdı; eski kuralın başlattığı ama yeni kuralın bekleteceği işler ve o anlardaki kasma ölçüsü.
#   2. Geriye dönük benzetim (gölge kaydı olmayan Faz 1 verisi): olcum.jsonl'deki dakikalık işlemci ölçüsü ve bitti
#      kayıtlarındaki çekirdek ölçüleriyle yeni kural her bekleme anında ne derdi. Tek adımlı: öbür işler gerçek
#      zamanlarında koşmuş sayılır (erken başlayan işin sonrakileri nasıl etkileyeceği hesaba girmez).
# Sabitler Sources/HeadroomCore/Kapasite.swift ile aynı tutulmalı.
KAPASITE = 4 + 4 * 0.5 - 0.5
KAP = [KAPASITE]  # benzetimin kullandığı kapasite (duyarlılık tablosu değiştirir)
CEKIRDEK = 8
KASMA_ESIGI, KASMA_EN_AZ_ISLEMCI, DENEME_SN, DENEME_BOS = 1.0, 3.0, 30, 1.0
TAVAN_AGIR, TAVAN_TOPLAM = 5, 6
SAYI_NEDENLERI = {"sinifDolu", "toplamDolu", "onundeki", "islemci"}

def oran_metni(xs):
    xs = sorted(xs)
    if not xs: return "veri yok"
    return f"ortanca {xs[len(xs) // 2]:.2f}  %90 {xs[min(len(xs) - 1, int(len(xs) * .9))]:.2f}  (n={len(xs)})"

bitti = {o.get("id"): o for o in olaylar if o.get("olay") == "bitti"}
def yavaslama(o):
    t = o.get("tekBasinaSure")
    return o["sure"] / t if t and t >= 3 and o.get("sure") is not None else None

print("\n=== Yeni kural (çekirdek kapasitesi): gölge kayıtları ===")
golgeli = [o for o in basladi if o.get("golge")]
if not golgeli:
    print("gölge kaydı yok (yeni kural bu dönemde gölgede koşmadı); aşağıdaki benzetime bakın")
else:
    eski_top = yeni_top = 0
    erken = []
    for o in golgeli:
        bek = o.get("kuyruktaSn", o.get("bekleme", 0)) or 0
        olus = o["zaman"] - bek
        eski_top += bek
        ilk = o.get("golgeIlk")
        yeni = max(0, ilk - olus) if ilk else bek if o.get("golge") == "basla" else None
        if yeni is None:
            # Yeni kural başladığı anda da bekletirdi: en az eski kadar beklerdi (alt sınır).
            yeni = bek
        yeni_top += min(yeni, bek)
        if ilk and o["zaman"] - ilk >= 1: erken.append((o["zaman"] - ilk, o))
    print(f"{len(golgeli)} iş: toplam bekleme eski kuralla {sure(eski_top)}, yeni kuralla {sure(yeni_top)}"
          f" ({(1 - yeni_top / eski_top) * 100 if eski_top else 0:.0f}% az)")
    print(f"yeni kuralın daha erken başlatacağı iş: {len(erken)}")
    for fark, o in sorted(erken, key=lambda x: -x[0])[:en]:
        print(f"  {zaman(o['zaman'])}  {o.get('fis', ''):5} {ad(o):34} {sure(fark):>11} erken  dolu {o.get('dolu', '?')}, yeni işe {o.get('bosCekirdek', '?')} boş")
    tutar = [o for o in golgeli if o.get("golge") == "bekle"]
    c = collections.Counter(o.get("golgeTur") for o in tutar)
    print(f"eski kuralın başlattığı ama yeni kuralın bekleteceği iş: {len(tutar)} ({', '.join(f'{k} {v}' for k, v in c.most_common())})")
    for grup, liste in (("yeni kuralın bekleteceği", tutar), ("yeni kuralın da başlatacağı", [o for o in golgeli if o.get("golge") == "basla"])):
        ys = [y for y in (yavaslama(bitti[o["id"]]) for o in liste if o["id"] in bitti) if y]
        bo = [bitti[o["id"]]["beklemeOrani"] for o in liste if o["id"] in bitti and bitti[o["id"]].get("beklemeOrani") is not None]
        yk = [o["yuk1"] / CEKIRDEK for o in liste if o.get("yuk1") is not None]
        print(f"  {grup}: yavaşlama (süre / tek başına) {oran_metni(ys)}; çekirdek sırası beklemesi {oran_metni(bo)};"
              f" yük/çekirdek {oran_metni(yk)}")
    gol = [o for o in olaylar if o.get("olay") == "golge"]
    if gol:
        c = collections.Counter((o.get("golge"), o.get("golgeTur")) for o in gol)
        print("gölge karar değişimleri: " + ", ".join(f"{k[0]}{'/' + k[1] if k[1] else ''} {v}" for k, v in c.most_common()))

# --- Geriye dönük benzetim ---
olcumler = []
for ad_ in ("olcum.jsonl.1", "olcum.jsonl"):
    yol_ = os.path.join(dizin, ad_)
    if not os.path.exists(yol_): continue
    for satir in open(yol_, encoding="utf-8"):
        try:
            o = json.loads(satir)
            if "kullanici" in o: olcumler.append((o["zaman"], (o["kullanici"] + o.get("sistem", 0)) / 100 * CEKIRDEK))
        except ValueError: pass
olcumler.sort()
import bisect
olc_z = [z for z, _ in olcumler]
def dolu_an(t, pencere=90):
    i = bisect.bisect_left(olc_z, t)
    aday = [olcumler[j] for j in (i - 1, i) if 0 <= j < len(olcumler) and abs(olcumler[j][0] - t) <= pencere]
    return min(aday, key=lambda x: abs(x[0] - t))[1] if aday else None

bas_z = {o.get("id"): o["zaman"] for o in basladi}
araliklar = [(bas_z[i], b["zaman"], b) for i, b in bitti.items() if i in bas_z and "cekirdek" in b]
faz1 = [b for b in bitti.values() if "cekirdek" in b]
if not faz1:
    print("\nbenzetim: Faz 1 ölçümlü iş yok"); sys.exit(0)
bas_faz1 = min(b["zaman"] for b in faz1)

def anahtar(o): return (o.get("proje"), o.get("isAdi") or o.get("komut"))
gecmis = collections.defaultdict(list)  # anahtar → [(zaman, cekirdek, sure)]
for b in sorted(faz1, key=lambda b: b["zaman"]): gecmis[anahtar(b)].append((b["zaman"], b["cekirdek"], b.get("sure", 0)))
def tahmin(o, t):
    k = [x for x in gecmis[anahtar(o)] if x[0] < t][-5:]
    if not k: return 2.0 if o.get("sinif") != "tarayici" else 1.5, None
    return max(max(x[1] for x in k), 0.0) or 2.0, max(x[2] for x in k)

def yeni_kural(o, t, olus, istek, sure_t):
    KAPASITE = KAP[0]
    kosan = [x for x in araliklar if x[0] <= t < x[1] and x[2].get("id") != o.get("id")]
    dolu = dolu_an(t)
    olculu = dolu is not None
    kuyruk = sum(x[2]["cekirdek"] for x in kosan)
    if dolu is None: dolu = kuyruk + 1.3  # ölçüm yoksa kuyruk boşken ortanca kuyruk dışı yük (1,3)
    dis = max(0.0, dolu - kuyruk)
    rezerv = 0.0
    for x in kosan:
        ist, _ = tahmin(x[2], x[0])
        rezerv += max(ist, x[2]["cekirdek"])
    bos = max(0.0, KAPASITE - dis - rezerv)
    olc_bos = max(0.0, KAPASITE - dolu)
    kasma = [x for x in kosan if (x[2].get("islemciSn") or 0) >= KASMA_EN_AZ_ISLEMCI and (x[2].get("beklemeOrani") or 0) >= KASMA_ESIGI]
    sayi = [x for x in kosan if x[2].get("sinif") != "tarayici"]
    yer = len([x for x in sayi if x[2].get("sinif") == o.get("sinif")]) < (TAVAN_AGIR if o.get("sinif") == "agir" else 1) \
        and (o.get("sinif") == "tarayici" or len(sayi) < TAVAN_TOPLAM)
    ist = min(istek, KAPASITE / 2) if not kosan else istek
    durum = dict(dolu=dolu, olculu=olculu, bos=bos, kosan=len(kosan), kasma=bool(kasma))
    if not kasma and yer and ist <= bos + 1e-9: return "basla", durum
    if not kasma and (sure_t is None or sure_t <= DENEME_SN) and olc_bos >= DENEME_BOS: return "deneme", durum
    if not kosan and t - olus >= 300: return "ackalma", durum
    return ("kasma" if kasma else "tavan" if not yer else "cekirdek"), durum

print(f"\n=== Geriye dönük benzetim: yeni kural {zaman(bas_faz1)} – {zaman(olaylar[-1]['zaman'])} arasında ne yapardı ===")
print(f"kapasite {KAPASITE:g} çekirdek; dakikalık işlemci ölçüsü {sum(1 for z in olc_z if z >= bas_faz1)} örnek"
      " (ölçüm yoksa dolu = kuyruk işleri + 1,3); yük ortalaması bu dönemde kaydedilmedi, kasma yalnız çekirdek sırası beklemesinden")
def benzet():
    donem = [o for o in basladi if o["zaman"] >= bas_faz1]
    eski_top = yeni_top = 0
    sayi_bekleyen = erken_n = 0
    erkenler, kararlar_basta = [], collections.Counter()
    tutar = []
    for o in donem:
        bek = o.get("kuyruktaSn", o.get("bekleme", 0)) or 0
        olus = o["zaman"] - bek
        istek, sure_t = tahmin(o, olus)
        # Başladığı anda yeni kural ne derdi (eski kuralın başlattığı ama yeni kuralın bekleteceği işler).
        k0, d0 = yeni_kural(o, o["zaman"], olus, istek, sure_t)
        kararlar_basta[k0] += 1
        if k0 in ("kasma", "cekirdek", "tavan"): tutar.append((o, k0, d0))
        eski_top += bek
        dag = o.get("dagilim") or {}
        sayi_sn = sum(v for k, v in dag.items() if k in SAYI_NEDENLERI)
        if bek < 1 or sayi_sn < 1:
            yeni_top += bek
            continue
        sayi_bekleyen += 1
        diger = bek - sayi_sn
        t_yeni = None
        t = olus
        while t < o["zaman"]:
            k, d = yeni_kural(o, t, olus, istek, sure_t)
            if k in ("basla", "deneme", "ackalma"):
                t_yeni = (t, k, d)
                break
            t += 15
        if t_yeni:
            yeni = min(bek, (t_yeni[0] - olus) + diger)
            erken_n += 1
            erkenler.append((bek - yeni, o, t_yeni))
        else:
            yeni = bek
        yeni_top += yeni
    return donem, eski_top, yeni_top, sayi_bekleyen, erken_n, erkenler, kararlar_basta, tutar

donem, eski_top, yeni_top, sayi_bekleyen, erken_n, erkenler, kararlar_basta, tutar = benzet()
print(f"{len(donem)} iş başladı; {sayi_bekleyen}'i sınır/işlemci yüzünden bekledi. Toplam bekleme eski kuralla {sure(eski_top)},"
      f" yeni kuralla {sure(yeni_top)} ({(1 - yeni_top / eski_top) * 100 if eski_top else 0:.0f}% az)")
print(f"sınır yüzünden bekleyenlerden yeni kuralın daha erken başlatacağı: {erken_n}"
      f" (deneme yerinde {sum(1 for x in erkenler if x[2][1] == 'deneme')}, aç kalma {sum(1 for x in erkenler if x[2][1] == 'ackalma')})")
for fark, o, (t, k, d) in sorted(erkenler, key=lambda x: -x[0])[:en]:
    print(f"  {zaman(o['zaman'])}  {o.get('fis', ''):5} {ad(o):34} {sure(fark):>11} az  ({k}; dolu {d['dolu']:.1f}"
          f"{'' if d['olculu'] else ' tahmini'}, yeni işe {d['bos']:.1f} boş, koşan {d['kosan']})")
print("eski kuralın başlattığı işlerde yeni kuralın o anki kararı: " + ", ".join(f"{k} {v}" for k, v in kararlar_basta.most_common()))
if tutar:
    c = collections.Counter(k for _, k, _ in tutar)
    print(f"yeni kuralın bekleteceği {len(tutar)} iş ({', '.join(f'{k} {v}' for k, v in c.most_common())}); o anlarda kasma ölçüsü:")
    for grup, ids in (("bekleteceği", {o['id'] for o, _, _ in tutar}), ("öbürleri", {o['id'] for o in donem} - {o['id'] for o, _, _ in tutar})):
        bs = [bitti[i] for i in ids if i in bitti and "cekirdek" in bitti[i]]
        ys = [y for y in map(yavaslama, bs) if y]
        bo = [b["beklemeOrani"] for b in bs if b.get("beklemeOrani") is not None]
        dl = [d["dolu"] / CEKIRDEK for o, _, d in tutar if d["olculu"]] if grup == "bekleteceği" else []
        ek = f"; başlarken dolu/çekirdek {oran_metni(dl)}" if dl else ""
        print(f"  {grup}: yavaşlama (süre / tek başına) {oran_metni(ys)}; çekirdek sırası beklemesi {oran_metni(bo)}{ek}")
# Kasma ölçüsü: birlikte koşma sayısına göre (genel tablo).
print("birlikte koşan iş sayısına göre (Faz 1 bitti kayıtları):")
for n in sorted({min(b.get("birlikte", 0), 2) for b in faz1}):
    bs = [b for b in faz1 if min(b.get("birlikte", 0), 2) == n]
    print(f"  {n}{'+' if n == 2 else ''} başka işle: yavaşlama {oran_metni([y for y in map(yavaslama, bs) if y])};"
          f" çekirdek sırası beklemesi {oran_metni([b['beklemeOrani'] for b in bs if b.get('beklemeOrani') is not None])}")

# Duyarlılık: kapasite varsayımı değişirse (E çekirdeği tam sayılırsa, arayüz payı kalkarsa) sonuç nasıl değişir.
print("kapasite varsayımına duyarlılık (tek adımlı benzetim):")
for kap, aciklama in ((KAPASITE, "4P + 4E/2 − 0,5 (kural)"), (6.0, "4P + 4E/2"), (7.0, "8 − 1"), (7.5, "8 − 0,5")):
    KAP[0] = kap
    d_, e_, y_, sb_, en_, _, kb_, tu_ = benzet()
    print(f"  kapasite {kap:g} ({aciklama}): bekleme {sure(e_)} → {sure(y_)} ({(1 - y_ / e_) * 100 if e_ else 0:.0f}% az),"
          f" erken başlayan {en_}/{sb_}, eski kuralın başlattığından bekleteceği {len(tu_)}/{len(d_)}")
KAP[0] = KAPASITE
