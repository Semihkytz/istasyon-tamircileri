# İstasyon Tamircileri (prototip)

1–4 kişilik co-op: Kurtarma gemisi gelene kadar (5 dk) arızalanan uzay istasyonunu ayakta tutun.
Oksijen biterse kaybedersiniz.

## Arızalar
| Arıza | Ne yapar | Nasıl onarılır |
|---|---|---|
| Yangın | Oksijeni yer, zamanla büyür | Yangın tüpü al, sol tık basılı tutarak söndür |
| Gövde sızıntısı | Oksijeni hızla boşaltır | E basılı tut; çıkan kaynak ayarında ibre yeşildeyken Sol Tık (+%20, ıskalarsan -%15). 2 kişi birlikte daha hızlı |
| Jeneratör sigortası | Oksijen üretimi durur | Depodan sigorta getir, panele tak |
| Aydınlatma sigortası | Bütün istasyon kararır | Sigorta tak, o zamana kadar F ile fener |
| İletişim sigortası | Arızaların yerini göremezsiniz | Sigorta tak (Kontrol Odası) |

## Haritalar
Lobide host **1** / **2** tuşuyla haritayı seçer (herkese anında yüklenir):
1. **İstasyon Alfa:** uzun koridor, altı oda.
2. **Araştırma Üssü:** ortada Merkez Salonu, dört yanda Kontrol / Jeneratör / Depo / Rıhtım. Daha kısa mesafeler, daha çok sıçrama.

## Ek görevler (iki haritada da)
| Arıza | Ne yapar | Nasıl onarılır |
|---|---|---|
| Kısa devre (kablo kutusu) | Oksijeni yavaş yavaş boşaltır | E'ye bas, açılan bulmacada soldaki kabloyu sağdaki aynı renkli uçla eşleştir (Esc: vazgeç) |
| Reaktör aşırı ısındı | Oksijeni boşaltır | Odadaki **iki soğutma vanasını** E basılı tutarak çevir. Tek vana yavaş, iki kişi aynı anda 3 kat hızlı |

## Baskı ve olaylar
- **Yangın yayılır:** %100'e ulaşan yangın 6 sn söndürülmezse yayılır (Kontrol→iletişim sigortası, Makine→ışıklar, Mürettebat→koridor yangını, Koridor→jeneratör sigortası).
- **Meteor yağmuru** (1:20, 3:50, 4:35 civarı): 6 sn önce uyarı, sonra aynı anda 2–3 gövde sızıntısı.
- **Güç dalgalanması** (2:40 civarı): birden fazla sigorta yanar.
- **Oksijen tüpü (yan görev):** Rıhtım'daki tüpü taşı (ağır: yavaş yürürsün, koşamazsın), Jeneratör'deki TÜP GİRİŞİ'ne bağla → +%20 oksijen. 30 sn sonra yenisi gelir.
- **Bitiş puanı:** kalan oksijene göre 1–3 yıldız.

## Ses ve efektler
Hiç ses dosyası yok: tüm sesler oyun açılırken koddan üretilir (`scripts/sfx.gd`, ~1,5 sn).
- **Üç ses kanalı:** Ortam (uğultu, jeneratör, alarm, gıcırtılar), Efekt (yangın, tıslama, adımlar, eşyalar), Arayüz (tıklamalar).
  Esc menüsünde **Genel / Efekt / Ortam** kaydırıcıları var, ayarın kaydedilir (`user://settings.cfg`).
  Ana menüde tek "Ses" kaydırıcısı.
- **Yankı:** istasyonun metal koridorları gibi hafif yankı; ani gürültülere karşı sınırlayıcı.
- **Duvar etkisi:** başka odadaki yangın, jeneratör ya da buhar sesi duvarın ardından kısık ve boğuk gelir; kapıdan görünce açılır.
- **Alarm:** tek hoparlörden değil, odalardaki alarm lambalarından gelir (yönlüdür, mesafeyle azalır).
- **Çeşitlilik:** 4 farklı ayak sesi, 2 çeşit eşya alma/bırakma, zıplayıp inince iniş sesi; her çalışta ton biraz değişir.
- **Canlı istasyon:** her 14-32 sn'de uzaktan rastgele metal gıcırtısı ya da boru vuruşu.
- **Dinamik karışım:** oksijen %22'nin altına inince sesler boğuklaşır (kulak tıkanması), kalp atışı ve nefes başlar; kaybedince tamamen boğuk. Meteor çarpması ve güç dalgalanmasında ortam sesleri bir an kısılır. Meteor yaklaşırken derin gürleme duyulur.
- **Soğutma vanaları:** vanaların her biri buhar tıslar, görev bitince susar.
- Bütün seslerin ortalama seviyesi eşitlenip karışım tablosundan ayarlanır (`MIX` tablosu), ayarı oradan değiştirebilirsin.

## Harita
Sağ altta küçük harita her zaman açık. **Tab** (veya M) basılı tutunca büyük harita.
Arızalar, oyuncular ve yerdeki eşyalar görünür. İletişim sigortası yanarsa arızalar haritadan da kaybolur.

## Kontroller
WASD hareket · Fare bak · Shift koş · Boşluk zıpla · E etkileşim · Sol tık kullan · Q bırak · F fener · Tab harita · Esc menü

## Arkadaşlarla oynama (şimdilik)
- Biri **Sunucu Kur**'a basar; ekranda IP adresi görünür.
- Diğerleri o IP'yi yazıp **Katıl**'a basar.
- Aynı ev ağında (Wi-Fi) doğrudan çalışır. İnternet üzerinden şimdilik host'un 7777 portunu açması gerekir.
  Steam entegrasyonundan sonra buna gerek kalmayacak (Steam davet / lobi sistemi).
- Herkes gelince host **Enter** ile vardiyayı başlatır.

## Steam
Hazır ama eklentiler kurulana kadar kapalı. Adımlar: [STEAM-KURULUM.md](STEAM-KURULUM.md)

## Geliştirici testleri
```
godot --headless --path . -- --selftest            (--map=1: 2. harita)
godot --headless --path . -- --nettest --autohost      (bir pencerede)
godot --headless --path . -- --nettest --autojoin=127.0.0.1   (diğerinde)
godot --path . -- --shots=KLASÖR
```
