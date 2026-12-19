// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/*
    DealHunt Collective
    -------------------
    Kalabalik arttikca fiyatin HERKES icin dustugu, erken girenleri odullendiren,
    emanet (escrow) tabanli grup bilet havuzu.

    Olcek: 1 birim = 0.0001 MON = 100000000000000 wei

    Fiyat kademeleri (bilet numarasina gore, odenen fiyat):
      Bilet #1 ve #2  -> 100 birim (0.01   MON)
      Bilet #3 ve #4  ->  80 birim (0.008  MON)
      Bilet #5 ve ...  ->  68 birim (0.0068 MON)

    Kampanya bitince HERKES icin gecerli "nihai fiyat", toplam bilet sayisina
    gore belirlenir. Herkes odedigi fiyat ile nihai fiyat arasindaki farki geri alir.
    Toplam bilet >= 5 ise ilk 2 bilete ayrica 5 birim (0.0005 MON) Oncu Odulu verilir.
    Bu odul saticinin hasilatindan dusulur, disaridan para gerekmez.

    Toplam bilet < 3 ise kampanya basarisizdir: herkes odedigi tutari tam geri alir,
    satici hicbir sey alamaz.

    Kampanyayi KIMSE elle bitiremez. Kampanya su iki durumdan biri olunca kendiliginden kapanir:
      - 5. bilet alindiginda (MAX_TICKETS), veya
      - kurulumda belirlenen sure (deadline) doldugunda.
    Satici kendi kampanyasindan bilet alamaz, her cuzdan en fazla 1 bilet alabilir.
*/
contract DealHuntCollective {
    // ---------------------------------------------------------------
    // SABITLER
    // ---------------------------------------------------------------
    uint256 public constant UNIT = 0.0001 ether;          // 1 birim
    uint256 public constant PRICE_TIER_1 = 0.01 ether;    // 100 birim
    uint256 public constant PRICE_TIER_2 = 0.008 ether;   // 80 birim
    uint256 public constant PRICE_TIER_3 = 0.0068 ether;  // 68 birim
    uint256 public constant MIN_TICKETS = 3;              // minimum basari esigi
    uint256 public constant TIER_2_START = 3;             // 3. biletten itibaren 80 birim
    uint256 public constant TIER_3_START = 5;             // 5. biletten itibaren 68 birim
    uint256 public constant PIONEER_BONUS = 0.0005 ether; // 5 birim, ilk 2 bilete
    uint256 public constant PIONEER_COUNT = 2;            // Oncu sayisi (bilet #1 ve #2)
    uint256 public constant MAX_TICKETS = 5;              // ust sinir: 5. bilette kampanya kapanir

    // ---------------------------------------------------------------
    // DURUM DEGISKENLERI
    // ---------------------------------------------------------------
    address public immutable owner;   // kontrati yukleyen kisi = satici
    uint256 public immutable deadline; // kampanyanin bitis zamani (unix saniye), degistirilemez
    bool public sellerWithdrawn;      // satici parasini cekti mi?
    uint256 public totalCollected;    // toplanan toplam tutar (wei), kasa hesabinin esas kaynagi

    struct Ticket {
        address buyer;
        uint256 ticketNumber;   // 1'den baslar
        uint256 paidAmount;     // bilet alinirken odenen tutar (wei)
        bool claimed;           // iade/odul cekildi mi?
    }

    Ticket[] public tickets;
    mapping(address => uint256[]) private userTicketIndices;

    // Arayuzun tek cagrida okumasi icin ozet
    struct CampaignSummary {
        uint256 totalTickets;
        uint256 maxTickets;
        uint256 deadline;
        uint256 timeLeft;       // kalan saniye (sure dolduysa 0)
        uint256 nextTicketPrice;
        uint256 currentTierPrice;
        uint256 firstBuyerReturn;
        uint256 sellerNetRevenue;
        uint256 totalCollected;
        uint256 contractBalance;
        bool ended;
        bool success;
        bool sellerWithdrawn;
        address owner;
    }

    // ---------------------------------------------------------------
    // OLAYLAR
    // ---------------------------------------------------------------
    event TicketBought(address indexed buyer, uint256 ticketNumber, uint256 paidAmount, uint256 totalTickets);
    event RebateClaimed(address indexed buyer, uint256 amount);
    event RefundClaimed(address indexed buyer, uint256 amount);
    event SellerWithdrawn(address indexed seller, uint256 amount);

    // ---------------------------------------------------------------
    // KORUMALAR
    // ---------------------------------------------------------------
    modifier onlyOwner() {
        require(msg.sender == owner, unicode"Sadece satici (owner) yapabilir");
        _;
    }

    // Yeniden giris (reentrancy) icin ek kilit
    bool private _locked;
    modifier nonReentrant() {
        require(!_locked, unicode"Islem devam ediyor");
        _locked = true;
        _;
        _locked = false;
    }

    // _durationMinutes: kampanya suresi (dakika). Satici sureyi sadece kurulumda belirler.
    constructor(uint256 _durationMinutes) {
        require(_durationMinutes > 0, unicode"Sure en az 1 dakika olmali");
        owner = msg.sender;
        deadline = block.timestamp + (_durationMinutes * 1 minutes);
    }

    // ---------------------------------------------------------------
    // ANA FONKSIYONLAR
    // ---------------------------------------------------------------

    // Bilet al: tam olarak siradaki fiyat gonderilmeli
    function buyTicket() external payable {
        require(!isCampaignEnded(), unicode"Kampanya kapandi, bilet alinamaz");
        require(msg.sender != owner, unicode"Satici kendi kampanyasindan bilet alamaz");
        require(userTicketIndices[msg.sender].length == 0, unicode"Her cuzdan en fazla 1 bilet alabilir");
        require(tickets.length < MAX_TICKETS, unicode"5 biletlik kontenjan doldu");
        uint256 price = getNextTicketPrice();
        require(msg.value >= price, unicode"Eksik tutar gonderdiniz, guncel bilet fiyatini gonderin");
        require(msg.value <= price, unicode"Fazla tutar gonderdiniz, guncel bilet fiyatini gonderin");

        uint256 number = tickets.length + 1;
        tickets.push(Ticket({buyer: msg.sender, ticketNumber: number, paidAmount: msg.value, claimed: false}));
        userTicketIndices[msg.sender].push(tickets.length - 1);
        totalCollected += msg.value;

        emit TicketBought(msg.sender, number, msg.value, tickets.length);
    }

    // Basarili kampanyada fiyat farki + (varsa) Oncu Odulu iadesini cek
    function claimMyRebate() external nonReentrant {
        require(isCampaignEnded(), unicode"Kampanya henuz kapanmadi");
        require(tickets.length >= MIN_TICKETS, unicode"Kampanya basarisiz, tam iade alin");

        uint256[] storage idx = userTicketIndices[msg.sender];
        uint256 total = 0;

        // 1) ONCE hesapla ve hepsini "cekildi" isaretle
        for (uint256 i = 0; i < idx.length; i++) {
            Ticket storage t = tickets[idx[i]];
            if (!t.claimed) {
                t.claimed = true;
                total += _rebateOf(idx[i]);
            }
        }
        require(total > 0, unicode"Cekilebilecek iade veya odul yok");

        // 2) SONRA tek seferde ode
        (bool ok, ) = msg.sender.call{value: total}("");
        require(ok, unicode"Odeme gonderilemedi");
        emit RebateClaimed(msg.sender, total);
    }

    // Basarisiz kampanyada (3 bilet dolmadi) odedigin tutarin tamamini geri al
    function claimFullRefund() external nonReentrant {
        require(isCampaignEnded(), unicode"Kampanya henuz kapanmadi");
        require(tickets.length < MIN_TICKETS, unicode"Kampanya basarili, tam iade yok");

        uint256[] storage idx = userTicketIndices[msg.sender];
        uint256 total = 0;

        // 1) ONCE hesapla ve hepsini "cekildi" isaretle
        for (uint256 i = 0; i < idx.length; i++) {
            Ticket storage t = tickets[idx[i]];
            if (!t.claimed) {
                t.claimed = true;
                total += t.paidAmount;
            }
        }
        require(total > 0, unicode"Cekilebilecek iade yok");

        // 2) SONRA tek seferde ode
        (bool ok, ) = msg.sender.call{value: total}("");
        require(ok, unicode"Odeme gonderilemedi");
        emit RefundClaimed(msg.sender, total);
    }

    // Satici net kazancini ceker (sadece basarili ve bitmis kampanyada, bir kez)
    function withdrawSellerRevenue() external onlyOwner nonReentrant {
        require(isCampaignEnded(), unicode"Kampanya henuz kapanmadi");
        require(tickets.length >= MIN_TICKETS, unicode"Kampanya basarisiz, satici odeme alamaz");
        require(!sellerWithdrawn, unicode"Satici kazanci zaten cekildi");

        uint256 amount = getSellerNetRevenue();
        require(amount > 0, unicode"Cekilecek kazanc yok");

        sellerWithdrawn = true; // ONCE isaretle
        (bool ok, ) = owner.call{value: amount}(""); // SONRA ode
        require(ok, unicode"Odeme gonderilemedi");
        emit SellerWithdrawn(owner, amount);
    }

    // Disaridan dogrudan para gonderilirse reddet (kasa hesabi bozulmasin)
    receive() external payable {
        revert(unicode"Dogrudan para gonderilemez, buyTicket kullanin");
    }

    fallback() external payable {
        revert(unicode"Bilinmeyen islem");
    }

    // ---------------------------------------------------------------
    // OKUMA (VIEW) FONKSIYONLARI
    // ---------------------------------------------------------------

    // Kampanya kapandi mi? 5 bilet dolduysa veya sure bittiyse true. Elle kapatilamaz.
    function isCampaignEnded() public view returns (bool) {
        return tickets.length >= MAX_TICKETS || block.timestamp >= deadline;
    }

    // Siradaki (satin alinacak) biletin fiyati
    function getNextTicketPrice() public view returns (uint256) {
        return _priceOfTicketNumber(tickets.length + 1);
    }

    // Su anki bilet sayisina gore gecerli kademe fiyati (kampanya simdi bitse nihai fiyat)
    function getCurrentTierPrice() public view returns (uint256) {
        return _tierPriceForCount(tickets.length);
    }

    // Ilk alicinin (bilet #1) alacagi iade + odul (3 bilet dolmadiysa 0)
    function getFirstBuyerProjectedReturn() public view returns (uint256) {
        if (tickets.length == 0) return 0;
        return _rebateOf(0);
    }

    // Saticinin net kazanci = toplanan - toplam iade/odul (3 bilet dolmadiysa 0)
    function getSellerNetRevenue() public view returns (uint256) {
        if (tickets.length < MIN_TICKETS) return 0;
        return totalCollected - _totalRebates();
    }

    // Tek bir biletin iade + odul tutari (3 bilet dolmadiysa 0)
    function getTicketPayout(uint256 index) public view returns (uint256) {
        require(index < tickets.length, unicode"Boyle bir bilet yok");
        return _rebateOf(index);
    }

    // Bir kullanicinin cekebilecegi tutar:
    // 3+ bilet varsa iade/odul, yoksa tam iade (cekilmemis biletler icin)
    function getUserPendingAmount(address user) public view returns (uint256) {
        uint256[] storage idx = userTicketIndices[user];
        bool success = tickets.length >= MIN_TICKETS;
        uint256 total = 0;
        for (uint256 i = 0; i < idx.length; i++) {
            Ticket storage t = tickets[idx[i]];
            if (t.claimed) continue;
            total += success ? _rebateOf(idx[i]) : t.paidAmount;
        }
        return total;
    }

    function getUserTicketCount(address user) public view returns (uint256) {
        return userTicketIndices[user].length;
    }

    function getAllTickets() public view returns (Ticket[] memory) {
        return tickets;
    }

    // Tum ana sayilar tek cagrida
    function getCampaignSummary() public view returns (CampaignSummary memory s) {
        s.totalTickets = tickets.length;
        s.maxTickets = MAX_TICKETS;
        s.deadline = deadline;
        s.timeLeft = block.timestamp >= deadline ? 0 : deadline - block.timestamp;
        s.nextTicketPrice = getNextTicketPrice();
        s.currentTierPrice = getCurrentTierPrice();
        s.firstBuyerReturn = getFirstBuyerProjectedReturn();
        s.sellerNetRevenue = getSellerNetRevenue();
        s.totalCollected = totalCollected;
        s.contractBalance = address(this).balance;
        s.ended = isCampaignEnded();
        s.success = tickets.length >= MIN_TICKETS;
        s.sellerWithdrawn = sellerWithdrawn;
        s.owner = owner;
    }

    // ---------------------------------------------------------------
    // ICERIDEKI YARDIMCI FONKSIYONLAR
    // ---------------------------------------------------------------

    // Belirli numarali biletin odeyecegi fiyat
    function _priceOfTicketNumber(uint256 number) internal pure returns (uint256) {
        if (number >= TIER_3_START) return PRICE_TIER_3;
        if (number >= TIER_2_START) return PRICE_TIER_2;
        return PRICE_TIER_1;
    }

    // Toplam bilet sayisina gore nihai kademe fiyati
    function _tierPriceForCount(uint256 count) internal pure returns (uint256) {
        if (count >= TIER_3_START) return PRICE_TIER_3;
        if (count >= TIER_2_START) return PRICE_TIER_2;
        return PRICE_TIER_1;
    }

    // Bir biletin iade + odul tutari
    function _rebateOf(uint256 index) internal view returns (uint256) {
        uint256 n = tickets.length;
        if (n < MIN_TICKETS) return 0;
        Ticket storage t = tickets[index];
        uint256 rebate = t.paidAmount - _tierPriceForCount(n); // fiyat farki
        if (n >= TIER_3_START && t.ticketNumber <= PIONEER_COUNT) {
            rebate += PIONEER_BONUS; // Oncu Odulu: sadece ilk 2 bilet
        }
        return rebate;
    }

    // Tum biletlerin toplam iade + odul tutari
    function _totalRebates() internal view returns (uint256 total) {
        uint256 n = tickets.length;
        for (uint256 i = 0; i < n; i++) {
            total += _rebateOf(i);
        }
    }
}
