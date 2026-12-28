import Foundation
import LiveTransCore

/// 截图时用的丰富示例：`-LTRich YES` 才有，界面测试照旧用原来那几条，正式包里没有。
enum DemoLibrary {
    #if DEBUG || PREVIEW_BYPASS
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "LTRich") }

    /// 「港口到货时间确认」里的完整对话：开始后第几分钟说的。
    static let port: [(minute: Int, from: String, to: String, source: String, translation: String)] = [
        (1, "zh", "en", "早上好，想跟您确认一下船期。", "Good morning, I would like to confirm the sailing schedule."),
        (3, "en", "zh", "Good morning. The vessel left Haiphong last night.", "早上好，船昨晚已经从海防开出了。"),
        (6, "zh", "en", "中途会停靠别的港口吗？", "Will it stop at any other port on the way?"),
        (9, "en", "zh", "It will stop in Singapore for one day.", "会在新加坡停靠一天。"),
        (14, "zh", "en", "那预计什么时候到港？", "Then when is it expected to arrive?"),
        (18, "en", "zh", "The vessel arrives on Thursday morning.", "船周四上午到港。"),
        (23, "zh", "en", "需要提前准备哪些文件？", "What documents should be prepared in advance?"),
        (28, "en", "zh", "The bill of lading, the packing list and the invoice.", "提单、装箱单和发票。"),
        (33, "zh", "en", "清关大概要多久？", "How long will customs clearance take?"),
        (38, "en", "zh", "Usually two working days, if the documents are complete.", "文件齐全的话，一般两个工作日。"),
        (45, "zh", "en", "那我们周四下午去提柜。", "Then we will pick up the container on Thursday afternoon."),
    ]

    struct Project {
        let name: String, color: Int, target: String
    }

    static let projects = [
        Project(name: "河内展会", color: 0x30D158, target: "vi"),
        Project(name: "巴黎供应商", color: 0x0091FF, target: "fr"),
        Project(name: "东京出差", color: 0xFF375F, target: "ja"),
    ]

    struct Talk {
        let isFace: Bool
        let month: Int, day: Int, hour: Int, minute: Int, length: Int
        let target: String, source: String, translation: String
        /// 没起名的，列表里写语言。
        var title: String?
        /// `projects` 里的第几个。
        var project: Int?
    }

    static let talks: [Talk] = [
        // 今天
        Talk(isFace: true, month: 12, day: 5, hour: 15, minute: 10, length: 38, target: "vi", source: "展台的灯可以再亮一点吗？",
             translation: "Đèn ở gian hàng có thể sáng hơn một chút không?", title: "展台布置", project: 0),
        Talk(isFace: true, month: 12, day: 5, hour: 16, minute: 30, length: 35, target: "fr", source: "这批面料下周能寄出吗？",
             translation: "Pouvez-vous expédier ces tissus la semaine prochaine ?", title: "面料寄样", project: 1),
        Talk(isFace: true, month: 12, day: 5, hour: 19, minute: 20, length: 42, target: "ja", source: "我们订了七点的位子，四个人。",
             translation: "七時に四名で予約しています。"),
        // 前几天
        Talk(isFace: false, month: 12, day: 4, hour: 9, minute: 30, length: 52, target: "en", source: "先看一下这个季度的数字。",
             translation: "Let us look at the numbers for this quarter first.", title: "季度复盘会"),
        Talk(isFace: true, month: 12, day: 4, hour: 14, minute: 15, length: 24, target: "vi", source: "资料请放在入口左边。",
             translation: "Vui lòng đặt tài liệu ở bên trái lối vào.", title: "参展商报到", project: 0),
        Talk(isFace: true, month: 12, day: 4, hour: 18, minute: 5, length: 12, target: "ko", source: "请送我去明洞。", translation: "명동으로 가 주세요."),
        Talk(isFace: false, month: 12, day: 3, hour: 10, minute: 0, length: 65, target: "fr", source: "新一季的颜色以暖色为主。",
             translation: "Les couleurs de la nouvelle saison sont plutôt chaudes.", title: "新品发布说明", project: 1),
        Talk(isFace: true, month: 12, day: 3, hour: 16, minute: 40, length: 18, target: "es", source: "这个可以便宜一点吗？", translation: "¿Puede hacerme un descuento?"),
        Talk(isFace: false, month: 12, day: 2, hour: 11, minute: 20, length: 47, target: "ja", source: "合同的第三条想再确认一下。",
             translation: "契約書の第三条をもう一度確認したいです。", title: "合同条款确认", project: 2),
        Talk(isFace: true, month: 12, day: 1, hour: 12, minute: 30, length: 26, target: "th", source: "请不要放香菜，谢谢。", translation: "ไม่ใส่ผักชีนะครับ ขอบคุณครับ"),
        Talk(isFace: false, month: 11, day: 28, hour: 9, minute: 0, length: 58, target: "de", source: "生产线下个月可以扩大一倍。",
             translation: "Die Produktionslinie kann nächsten Monat verdoppelt werden.", title: "工厂参观讲解"),
        Talk(isFace: true, month: 11, day: 26, hour: 15, minute: 45, length: 21, target: "ja", source: "请问末班车是几点？", translation: "終電は何時ですか。", title: "东京站问路", project: 2),
        Talk(isFace: true, month: 11, day: 24, hour: 13, minute: 10, length: 33, target: "vi", source: "我们想订靠近入口的展位。",
             translation: "Chúng tôi muốn đặt gian hàng gần lối vào.", title: "展位预订", project: 0),
        Talk(isFace: false, month: 11, day: 20, hour: 10, minute: 30, length: 71, target: "en", source: "谢谢各位今天来参加。", translation: "Thank you all for coming today.", title: "客户培训"),
        Talk(isFace: true, month: 11, day: 17, hour: 17, minute: 0, length: 15, target: "it", source: "请给我一杯美式咖啡。", translation: "Un caffè americano, per favore."),
        Talk(isFace: true, month: 11, day: 13, hour: 11, minute: 5, length: 29, target: "fr", source: "起订量是多少？", translation: "Quelle est la quantité minimale de commande ?", title: "起订量商谈", project: 1),
        Talk(isFace: false, month: 11, day: 9, hour: 14, minute: 0, length: 44, target: "ko", source: "包装上的说明要改成韩文。", translation: "포장 설명을 한국어로 바꿔야 합니다.", title: "包装说明修改"),
        Talk(isFace: true, month: 11, day: 5, hour: 9, minute: 40, length: 17, target: "pt", source: "请问药店在哪里？", translation: "Onde fica a farmácia, por favor?"),
        // 更早：年历上有点数就好
        Talk(isFace: false, month: 10, day: 29, hour: 10, minute: 0, length: 50, target: "en", source: "我们先从背景说起。", translation: "Let us start with the background.", title: "项目启动会"),
        Talk(isFace: true, month: 10, day: 22, hour: 15, minute: 0, length: 22, target: "ja", source: "可以试穿一下吗？", translation: "試着してもいいですか。", project: 2),
        Talk(isFace: true, month: 10, day: 14, hour: 13, minute: 0, length: 19, target: "es", source: "两张去市中心的票。", translation: "Dos billetes al centro, por favor."),
        Talk(isFace: false, month: 10, day: 8, hour: 9, minute: 30, length: 63, target: "de", source: "质量标准写在第五页。", translation: "Die Qualitätsstandards stehen auf Seite fünf.", title: "质量标准说明"),
        Talk(isFace: true, month: 9, day: 25, hour: 16, minute: 0, length: 27, target: "fr", source: "样品可以带走吗？", translation: "Puis-je emporter l'échantillon ?", project: 1),
        Talk(isFace: false, month: 9, day: 16, hour: 10, minute: 0, length: 55, target: "en", source: "欢迎来到我们公司。", translation: "Welcome to our company.", title: "公司介绍"),
        Talk(isFace: true, month: 9, day: 3, hour: 14, minute: 30, length: 14, target: "ru", source: "请问这里可以刷卡吗？", translation: "Здесь можно оплатить картой?"),
        Talk(isFace: false, month: 8, day: 21, hour: 11, minute: 0, length: 48, target: "en", source: "下一个议题是预算。", translation: "The next topic is the budget.", title: "预算讨论"),
        Talk(isFace: true, month: 8, day: 12, hour: 12, minute: 0, length: 23, target: "th", source: "这里离机场远吗？", translation: "ที่นี่ไกลจากสนามบินไหม"),
        Talk(isFace: false, month: 7, day: 30, hour: 9, minute: 0, length: 60, target: "vi", source: "下半年的重点是越南市场。", translation: "Trọng tâm nửa cuối năm là thị trường Việt Nam.", title: "越南市场计划"),
    ]
    #else
    static let isOn = false
    #endif
}
