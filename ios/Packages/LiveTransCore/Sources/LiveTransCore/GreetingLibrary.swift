import Foundation

/// 一天里的时段，按手机上的当地时间。
public enum GreetingTime: Int, CaseIterable, Sendable {
    case morning, noon, afternoon, evening, night

    public init(date: Date, calendar: Calendar = .current) {
        self.init(hour: calendar.component(.hour, from: date))
    }

    public init(hour: Int) {
        switch hour {
        case 5..<12: self = .morning
        case 12..<14: self = .noon
        case 14..<18: self = .afternoon
        case 18..<22: self = .evening
        default: self = .night
        }
    }
}

/// 问候语语言库：每种语言按时段各有几句，另有几句什么时候都能用。每次随机挑，不和上一次重复。
/// 有正经问好的，也有应景的闲话（吃了吗、来杯咖啡、夜猫子你好），说给第一次见面的人听也不冒犯。
/// 只放见面时说的话，不放「晚安」这类道别的话（很多语言里它是告辞才说的）。
/// 除中文、英文外还没有母语者看过。画板的 `idle_gen.py` 也读这张表，改这里就行。
public enum GreetingLibrary {
    /// 语言|早 5–12|中午 12–14|下午 14–18|晚上 18–22|深夜 22–5|随时；同一格里用 / 隔开。
    static let table = """
    ar|صباح الخير/صباح جميل/القهوة أولًا؟|نهاركم سعيد/حان وقت الغداء|مساء الخير/ما رأيكم بالشاي؟|مساء الخير/مساء جميل/يوم طويل؟|مساء الخير/ليلة مليئة بالنجوم|مرحبًا/أهلًا وسهلًا/سعدنا بلقائكم/هيا نتحدث
    pl|Dzień dobry/Najpierw kawa?/Piękny poranek|Dzień dobry/Pora na obiad/Już po obiedzie?|Dzień dobry/Może herbatka?/Piękne popołudnie|Dobry wieczór/Piękny wieczór/Długi dzień?|Dobry wieczór/Jeszcze nie śpimy?/Gwiaździsta noc|Miło poznać/Porozmawiajmy
    de|Guten Morgen/Gut geschlafen?/Erst mal Kaffee?/Der frühe Vogel …|Guten Tag/Mahlzeit!/Schon gegessen?|Guten Tag/Zeit für Kaffee?/Schöner Nachmittag|Guten Abend/Was für ein Abend/Langer Tag?|Guten Abend/Noch wach?/Hallo, Nachteule|Hallo/Freut mich/Schön, Sie zu sehen/Lust zu plaudern?
    ru|Доброе утро/Как спалось?/Сначала кофе?|Добрый день/Уже обедали?/Время обеда|Добрый день/Может, чаю?/Как проходит день?|Добрый вечер/Какой чудесный вечер/Долгий день?|Добрый вечер/Ещё не спите?/Звёздная ночь|Здравствуйте/Рады встрече/Поговорим?
    fr|Bonjour/Bien dormi ?/Un petit café ?/Quelle belle matinée|Bonjour/C’est l’heure du déjeuner/On déjeune ?|Bonjour/Une pause café ?/Quel bel après-midi|Bonsoir/Quelle belle soirée/Longue journée ?|Bonsoir/Encore debout ?/Nuit étoilée|Bienvenue/Quel plaisir !/On discute ?
    fil|Magandang umaga/Kape muna?/Bagong umaga|Magandang tanghali/Kumain na po ba kayo?/Kainan na!|Magandang hapon/Merienda tayo?|Magandang gabi/Kumusta ang araw ninyo?|Magandang gabi/Gising pa po kayo?|Kumusta po kayo/Kuwentuhan tayo
    km|អរុណសួស្តី|ទិវាសួស្តី/ញ៉ាំបាយហើយឬនៅ?|ទិវាសួស្តី|សាយ័ណ្ហសួស្តី|សាយ័ណ្ហសួស្តី|សួស្តី
    ko|좋은 아침입니다/상쾌한 아침이에요/잘 주무셨어요?|점심 드셨어요?/맛있는 점심 드세요/안녕하세요|좋은 오후입니다/커피 한잔할까요?/나른한 오후네요|좋은 저녁입니다/오늘도 수고하셨어요/저녁 드셨어요?|늦은 시간이네요/아직 안 주무세요?/별이 빛나는 밤이에요|안녕하세요/반갑습니다/이야기 나눠요
    nl|Goedemorgen/Lekker geslapen?/Eerst koffie?|Goedemiddag/Al geluncht?/Lunchtijd|Goedemiddag/Kopje thee?/Tijd voor koffie?|Goedenavond/Mooie avond, hè?/Lange dag gehad?|Goedenavond/Nog wakker?/Hallo, nachtuil|Hallo/Aangenaam/Even kletsen?
    cs|Dobré ráno/Nejdřív kávu?/Krásné ráno|Dobrý den/Čas na oběd/Už po obědě?|Dobré odpoledne/Dáme si čaj?/Krásné odpoledne|Dobrý večer/Krásný večer/Dlouhý den?|Dobrý večer/Ještě nespíte?/Hvězdná noc|Těší mě/Popovídáme si?
    lo|ສະບາຍດີຕອນເຊົ້າ|ສະບາຍດີຕອນທ່ຽງ/ກິນເຂົ້າແລ້ວບໍ?|ສະບາຍດີຕອນບ່າຍ|ສະບາຍດີຕອນແລງ|ສະບາຍດີ|ສະບາຍດີ
    ms|Selamat pagi/Minum kopi dulu?/Pagi yang indah|Selamat tengah hari/Sudah makan?/Jom makan|Selamat petang/Jom minum petang/Petang yang indah|Selamat petang/Malam yang indah/Hari yang panjang?|Selamat sejahtera/Belum tidur?/Malam berbintang|Apa khabar?/Selamat berkenalan/Mari berbual
    my|မင်္ဂလာနံနက်ခင်းပါ|မင်္ဂလာနေ့လယ်ခင်းပါ/ထမင်းစားပြီးပြီလား|မင်္ဂလာနေ့လယ်ခင်းပါ|မင်္ဂလာညနေခင်းပါ|မင်္ဂလာပါ|မင်္ဂလာပါ
    pt|Bom dia/Dormiu bem?/Um cafezinho?/Que manhã linda|Boa tarde/Já almoçou?/Hora do almoço|Boa tarde/Pausa para o café?/Que tarde linda|Boa noite/Que noite linda/Dia longo?|Boa noite/Ainda sem sono?/Noite de estrelas|Olá/Muito prazer/Vamos conversar?
    ja|おはようございます/いい朝ですね/よく眠れましたか|こんにちは/お昼どきですね/お昼はもう​食べましたか|こんにちは/お茶でもどうですか/いい午後ですね|こんばんは/今日も​お疲れさまです/いい夜ですね|こんばんは/夜更かしですか/遅くまで​お疲れさまです/星がきれいですね|はじめまして/よろしく​お願いします/何を話しましょうか
    sv|God morgon/Sovit gott?/Kaffe först?|God middag/Dags för lunch/Ätit lunch än?|God eftermiddag/Dags för fika?/Fin eftermiddag|God kväll/Vilken fin kväll/Lång dag?|God kväll/Fortfarande vaken?/Hej, nattuggla|Hej/Trevligt att träffas/Ska vi prata?
    th|สวัสดีตอนเช้า/อรุณสวัสดิ์/เช้านี้สดใสจัง|สวัสดีตอนเที่ยง/กินข้าวหรือยัง|สวัสดีตอนบ่าย/พักดื่มชากันไหม|สวัสดีตอนเย็น/วันนี้เหนื่อยไหม|สวัสดี/ยังไม่นอนเหรอ|สวัสดี/ยินดีที่ได้รู้จัก/มาคุยกันเถอะ
    tr|Günaydın/Önce kahve?/Güzel bir sabah|İyi günler/Yemek yediniz mi?/Öğle yemeği vakti|İyi günler/Çay vakti/Bir çay içer misiniz?|İyi akşamlar/Ne güzel bir akşam/Uzun bir gün müydü?|İyi akşamlar/Hâlâ uyanık mısınız?/Yıldızlı bir gece|Merhaba/Hoş geldiniz/Sohbet edelim mi?
    uk|Доброго ранку/Як спалося?/Спочатку кава?|Доброго дня/Вже обідали?/Час обідати|Доброго дня/Може, чаю?/Як минає день?|Добрий вечір/Який гарний вечір/Довгий день?|Добрий вечір/Ще не спите?/Зоряна ніч|Вітаю/Раді зустрічі/Поговорімо?
    es|Buenos días/¿Durmió bien?/¿Un cafecito?/Qué linda mañana|Buenas tardes/¿Ya comió?/Hora de comer|Buenas tardes/¿Una pausa?/Qué linda tarde|Buenas noches/Qué linda noche/¿Un día largo?|Buenas noches/¿Sin sueño?/Noche de estrellas|Hola/Mucho gusto/¿Charlamos?/Qué gusto verle
    el|Καλημέρα/Πρώτα καφέ;/Όμορφο πρωινό|Χαίρετε/Ώρα για φαγητό/Φάγατε;|Καλησπέρα/Ώρα για καφέ;/Όμορφο απόγευμα|Καλησπέρα/Τι όμορφη βραδιά|Καλησπέρα/Έναστρη νύχτα|Γεια σας/Χαίρω πολύ
    it|Buongiorno/Dormito bene?/Un caffè?/Che bella mattina|Buongiorno/Ora di pranzo/Già pranzato?|Buon pomeriggio/Pausa caffè?/Che bel pomeriggio|Buonasera/Che bella serata/Giornata lunga?|Buonasera/Ancora in piedi?/Notte di stelle|Salve/Piacere/Due chiacchiere?
    hi|सुप्रभात/चाय हो जाए?|नमस्कार/खाना हो गया?|नमस्कार/चाय पीते हैं?|शुभ संध्या/कैसा रहा दिन?|नमस्कार/अभी तक जागे हैं?|नमस्ते/मिलकर खुशी हुई/चलिए, बात करें
    id|Selamat pagi/Ngopi dulu?/Pagi yang cerah|Selamat siang/Sudah makan siang?/Waktunya makan|Selamat sore/Ngeteh dulu?/Sore yang indah|Selamat malam/Malam yang indah/Hari yang panjang?|Selamat malam/Belum tidur?/Masih begadang?|Halo/Apa kabar?/Senang bertemu Anda/Ngobrol, yuk
    en|Good morning/Rise and shine/Bright and early/Coffee first?/Hello, sunshine|Good afternoon/Lunch o’clock/Had lunch yet?|Good afternoon/Time for tea?/Coffee break?|Good evening/What a lovely evening/Long day?|Night owl mode/Still up?/Hello, night owl/Under the stars|Hello/Nice to meet you/Shall we talk?/Small world, isn’t it?
    vi|Chào buổi sáng/Bạn ngủ ngon chứ?/Cà phê sáng nhé?|Chào buổi trưa/Bạn ăn trưa chưa?/Đến giờ ăn rồi|Chào buổi chiều/Uống trà nhé?/Chiều nay đẹp quá|Chào buổi tối/Hôm nay vất vả rồi/Tối nay đẹp quá|Chào buổi tối/Chào cú đêm/Khuya rồi, chưa ngủ à?|Xin chào/Rất vui được gặp/Mình trò chuyện nhé
    zh|早上好/早安/早呀，新的一天/早起的鸟儿，你好/今天也要顺利|中午好/吃过饭了吗/该吃午饭啦/午饭吃点什么|下午好/来杯下午茶吧/困了就喝杯咖啡/午后时光正好|晚上好/今天辛苦啦/晚风正好，聊聊吧/忙完一天啦|夜深了/还没休息呀/夜猫子，你好/星星都出来了/月亮陪着我们|你好/很高兴见到你/有朋自远方来/见面就是缘分/聊点什么好呢
    """

    private struct Entry {
        let timed: [[String]]
        let anytime: [String]
    }

    private static let entries: [String: Entry] = {
        var entries: [String: Entry] = [:]
        for line in table.split(separator: "\n") {
            let cells = line.split(separator: "|").map { $0.split(separator: "/").map(String.init) }
            guard cells.count == 7, let language = cells[0].first else { continue }
            entries[language] = Entry(timed: Array(cells[1...5]), anytime: cells[6])
        }
        return entries
    }()

    public static var languages: Set<String> { Set(entries.keys) }

    /// 这个时段能说的话，应时的在前。没有这种语言时用英文。
    public static func phrases(for language: String, at time: GreetingTime) -> [String] {
        guard let entry = entries[language] ?? entries["en"] else { return [] }
        let timed = entry.timed[time.rawValue]
        return timed + entry.anytime.filter { !timed.contains($0) }
    }

    /// 这种语言的问候语写的是哪种语言：还没有的先用英文。
    public static func language(for language: String) -> String { entries[language] == nil ? "en" : language }

    /// 随机挑一句。三次里大约两次是应时的；和上一次不同，除非只有一句可说。
    public static func pick(for language: String, at time: GreetingTime, avoiding last: String? = nil,
                            using generator: inout some RandomNumberGenerator) -> String {
        let all = phrases(for: language, at: time)
        let timedCount = (entries[language] ?? entries["en"])?.timed[time.rawValue].count ?? 0
        let timed = all.prefix(timedCount).filter { $0 != last }
        let anytime = all.dropFirst(timedCount).filter { $0 != last }
        let prefersTimed = Int.random(in: 0..<3, using: &generator) < 2
        let pool = prefersTimed ? (timed.isEmpty ? anytime : timed) : (anytime.isEmpty ? timed : anytime)
        return pool.randomElement(using: &generator) ?? all.first ?? ""
    }
}
