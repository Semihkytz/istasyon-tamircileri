# Steam

## Durum
- **GodotSteam GDExtension v4.24** projeye kurulu (`addons/godotsteam`). Kendi içinde `SteamMultiplayerPeer`
  ağ sınıfını da taşıdığı için ayrı bir eklentiye gerek yok.
- Steam istemcisi açıkken oyun Steam'e bağlanıyor ve Steam adını otomatik alıyor.
- Test edildi: Steam lobisi açılıyor, host olarak lobiye giriliyor (`--steamhost` testi).
- **Test edilmedi:** ikinci bir hesabın lobiye katılması ve arkadaş daveti. Bunun için iki Steam hesabı gerekir.
- GodotSteam sayfasında v4.24 "kararsız (unstable)" işaretli. Sorun çıkarsa `addons/godotsteam` klasörünü
  [Asset Store sayfasından](https://store.godotengine.org/asset/godotsteam/godotsteam-gdextension/) önceki bir sürümle (ör. 4.23.2) değiştir.

## Arkadaşınla dene
1. İkiniz de Steam'e giriş yapmış olun ve birbirinizin arkadaşı olun.
2. Host oyunu açar, **"Steam ile Oyna (arkadaş davet et)"** düğmesine basar.
3. Host **Esc**'e basar: duraklatma menüsünde çevrimiçi Steam arkadaşları listelenir, **"Davet et"** düğmesi davet yollar. (Steam'in `Shift+Tab` penceresi Godot'ta çoğu zaman açılmaz.)
4. Arkadaş **önce oyunu kendi açar** (Steam açıkken), sonra Steam sohbetindeki daveti kabul eder. Oyun kapalıyken davet kabul edilirse Steam oyunumuzu değil Spacewar'ı başlatır, bu yüzden "açılmıyor" gibi görünür.
   - Davet gelmezse yedek yol: host menüde **"Lobi kodunu kopyala"** der, arkadaş menüdeki kutuya kodu yapıştırıp **Katıl** der.
   (Oyun zaten açıksa, menüdeki kutuya ekranda yazan **lobi kodunu** yazıp **Katıl**'a basabilir.)
5. Herkes gelince host **Enter** ile vardiyayı başlatır.

Her iki bilgisayarda da oyunun aynı sürümü ve `addons/godotsteam` klasörü olmalı.
Şu an test için Valve'ın herkese açık "Spacewar" uygulaması (`steam_appid.txt` içinde `480`) kullanılıyor;
oynarken arkadaş listesinde "Spacewar oynuyor" görünürsün.

## Oyunu Steam'de satmak için (senin yapacakların)
1. [Steamworks](https://partner.steamgames.com) hesabı aç, **Steam Direct** ücretini öde (uygulama başına 100 USD),
   vergi ve banka bilgilerini doldur.
2. Uygulamayı oluşturunca **kendi App ID**'ni al; `steam_appid.txt` içindeki 480'i değiştir.
   Yayınlanan sürümde `steam_appid.txt` olmamalı, Steam oyunu kendisi başlatınca ID'yi verir.
3. Mağaza sayfası: kapak görselleri, fragman, açıklama, fiyat. Valve incelemesi birkaç gün sürer.
4. Godot'tan Windows için dışa aktar (Export). **Normal Godot şablonlarını kullan**, GodotSteam'in
   özel şablonlarını değil. Steamworks'te `SteamPipe` ile yükle.

Para ve hesap işleri olduğu için bu kısımlar sana kalıyor.

## Nasıl çalışıyor
- `scripts/net.gd`: eklenti varsa `Steam` ve `SteamMultiplayerPeer`'i çalışma anında bulur; yoksa oyun IP ile
  eskisi gibi çalışır.
- Host önce Steam lobisi açar, sonra ağ sunucusu olur. İstemci lobiye girer, sonra host'a bağlanır.
- Oyun mantığı (host kararları, RPC'ler) ENet ve Steam için aynıdır.
