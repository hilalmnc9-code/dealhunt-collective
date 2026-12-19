# DealHunt Collective

**Kalabalık arttıkça ucuzlayan, emanet (escrow) korumalı grup bilet havuzu. Monad Testnet üzerinde tamamen zincir üstü çalışır.**

> Monad Blitz Kayseri · 19 Aralık 2026

- 🌐 **Canlı demo:** https://hilalmnc9-code.github.io/dealhunt-collective/
- 📜 **Kontrat adresi (Monad Testnet):** `BURAYA_KONTRAT_ADRESI`
- 🎥 **Demo videosu:** (teslim formunda)

---

## Sorun

Grup alımlarında erken gelen en pahalıya alır, geç gelen indirimi kapar. Parayı toplayan kişiye güvenmek zorundasınız: hedef tutmazsa paranın geri geleceğini kimse garanti etmez.

## Çözüm

DealHunt Collective'de fiyat katılımcı sayısı arttıkça **herkes için** düşer. Erken girenler cezalandırılmaz; ödedikleri fiyatla son fiyat arasındaki fark onlara geri ödenir. İlk iki alıcı ayrıca **Öncü Ödülü** alır. Para bir kişide değil, **akıllı sözleşmede** durur ve kurallar kodda sabittir.

## Nasıl çalışır?

| Bilet | Ödenen fiyat |
|---|---|
| #1 – #2 | 100 birim (0.01 MON) |
| #3 – #4 | 80 birim (0.008 MON) · %20 indirim |
| #5 | 68 birim (0.0068 MON) · %32 indirim |

*1 birim = 0.0001 MON*

- Kampanya bitince geçerli **nihai fiyat**, toplam bilet sayısına göre belirlenir. Herkes aradaki farkı geri çeker.
- Toplam 5 bilet olursa ilk 2 bilete ek **+5 birim Öncü Ödülü** verilir. Bu ödül satıcının hasılatından düşülür, dışarıdan para gerekmez.
- **3 bilet dolmazsa** kampanya başarısızdır: herkes ödediğinin **tamamını** geri alır, satıcı hiçbir şey alamaz.

### 5 biletlik örnek (zincir üstünde test edildi)

| | Tutar |
|---|---|
| Kasada toplanan | 428 birim (0.0428 MON) |
| #1 ve #2 geri alır | 37'şer birim (32 fiyat farkı + 5 ödül) |
| #3 ve #4 geri alır | 12'şer birim |
| #5 geri alır | 0 |
| Satıcı net kazancı | 330 birim (0.033 MON) |
| Tüm çekimlerden sonra kasa | **0** (eksiksiz dağıtım) |

## Güvenlik kuralları (kontratta sabit)

- **Kimse kampanyayı elle bitiremez.** Kampanya 5. bilette veya kurulumda belirlenen süre dolunca kendiliğinden kapanır.
- Satıcı kendi kampanyasından bilet alamaz; her cüzdan en fazla 1 bilet alabilir.
- Satıcı, sadece kampanya kapandıktan ve en az 3 bilet satıldıktan sonra, **bir kez** ve sadece net kazancını çekebilir.
- Çift çekime ve yeniden girişe (reentrancy) karşı: önce "çekildi" işaretlenir, sonra ödeme yapılır; ek kilit vardır.
- Kontrata doğrudan para gönderimi reddedilir, kasa hesabı bozulamaz.
- Harici kütüphane yok; tek dosya, okunabilir Solidity.

## Neden Monad?

Grup alımında birçok kişi aynı anda işlem yapar. Monad'ın hızlı onayı sayesinde her bilet saniyeler içinde kesinleşir; arayüz her işlemin onay süresini ekranda gösterir. EVM uyumlu olduğu için MetaMask ile doğrudan çalışır.

## Dosyalar

| Dosya | Açıklama |
|---|---|
| `DealHuntCollective.sol` | Akıllı sözleşme (Solidity ^0.8.20, MIT) |
| `index.html` | Tek sayfalık arayüz (HTML + CSS + JS, ethers.js v6). Kurulum gerektirmez. |

## Kullanım

1. Siteyi MetaMask yüklü bir tarayıcıda açın ve **Cüzdan Bağla**'ya basın. Site cüzdanı Monad Testnet'e geçirir.
2. **Satıcı:** "Kontratı Monad Testnet'e Yükle" ile süreyi (dakika) seçip kontratı yükler. Yükleyen cüzdan satıcıdır.
3. **Alıcılar:** paylaşılan linkten girip **Bilet Al** ile bilet alır.
4. Kampanya kapanınca alıcılar **İademi ve Ödülümü Çek** (veya hedef tutmadıysa **Tam İade Al**), satıcı **Satıcı Net Kazancını Çek** butonunu kullanır.

Kontrat Remix ile de yüklenebilir: `_durationMinutes` parametresine kampanya süresini dakika olarak yazın, çıkan adresi `index.html` içindeki `CONTRACT_ADDRESS` satırına yapıştırın.

## Dürüstlük notu (MVP)

Bu prototip Monad Testnet üzerinde canlı çalışır. Gerçek TL ödeme geçişi ve bot/kimlik doğrulama katmanı henüz eklenmemiştir. "Her cüzdana 1 bilet" kuralı tek başına çoklu hesap açmayı engellemez; kimlik doğrulama bir sonraki adımdır.

## Yol haritası

- TL / stablecoin ile ödeme
- Kimlik doğrulama ve bot koruması
- Organizatörlerin kendi kademelerini belirleyebildiği kampanya fabrikası
- Etkinlik biletinin zincir üstü (NFT) olarak verilmesi

---

### English summary

DealHunt Collective is an on-chain group-buy ticket pool on Monad Testnet. The price drops for **everyone** as more people join (100 → 80 → 68 units); early buyers get the difference refunded plus a pioneer bonus. Funds are held in escrow by the smart contract; nobody can end the campaign manually; if fewer than 3 tickets sell, everyone gets a full refund.
