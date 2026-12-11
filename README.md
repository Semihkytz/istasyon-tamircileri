# 🛰️ İstasyon Tamircileri

**1–4 kişilik co-op** oyun (prototip): kurtarma gemisi gelene kadar (5 dk) sürekli arızalanan uzay istasyonunu ayakta tutun. Oksijen biterse kaybedersiniz.

## Teknolojiler
- **Godot 4**, GDScript
- Yüksek seviye çok oyunculu API (ENet) ile host/katıl; Steam lobi entegrasyonu üzerinde çalışılıyor (GodotSteam)

## Öne çıkan sistemler
- **Arıza sistemi:** yangın (yayılır), gövde sızıntısı (zamanlama mini oyunu), sigortalar, kablo eşleştirme bulmacası, reaktör soğutma vanaları (iki kişi aynı anda = 3 kat hız).
- **Olaylar:** meteor yağmuru, güç dalgalanması; kalan oksijene göre 1–3 yıldız.
- **Tamamen prosedürel ses:** hiç ses dosyası yok; tüm sesler açılışta koddan üretilir (`scripts/sfx.gd`). Üç kanal, yankı, duvar arkası boğuklaşma, yönlü alarm, düşük oksijende dinamik karışım.
- **İki harita**, mini harita ve büyük harita görünümü.

## Çalıştırma
1. Godot 4 ile `project.godot` dosyasını aç.
2. Bir oyuncu **Sunucu Kur**, diğerleri IP ile **Katıl**. Host **Enter** ile başlatır.

Ayrıntılar: [OKU-BENI.md](OKU-BENI.md)

## Kontroller
WASD · Fare · Shift koş · Boşluk zıpla · E etkileşim · Sol tık kullan · Q bırak · F fener · Tab harita · Esc menü
