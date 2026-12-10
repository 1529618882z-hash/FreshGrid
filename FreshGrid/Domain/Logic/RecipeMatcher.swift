import Foundation

enum InventoryMatchKind: Hashable, Sendable {
    case exact
    case subtype
    case substitute
}

struct InventoryMatchHit: Hashable, Sendable {
    var item: InventoryItemSnapshot
    var isFlexible: Bool
    var matchKind: InventoryMatchKind

    init(
        item: InventoryItemSnapshot,
        isFlexible: Bool,
        matchKind: InventoryMatchKind? = nil
    ) {
        self.item = item
        self.isFlexible = isFlexible
        self.matchKind = matchKind ?? (isFlexible ? .substitute : .exact)
    }
}

struct InventoryMatchGroup: Sendable {
    var items: [InventoryItemSnapshot]
    var matchKind: InventoryMatchKind
    var tier: Int

    var isFlexible: Bool { matchKind != .exact }

    static let empty = InventoryMatchGroup(items: [], matchKind: .exact, tier: Int.max)
}

enum RecipeMatcher {
    /// Two-word fixed bitset supporting up to 128 equivalence groups with zero heap allocation.
    struct GroupBitset: Hashable, Sendable {
        var lo: UInt64 = 0
        var hi: UInt64 = 0

        mutating func insert(_ index: Int) {
            if index >= 0 && index < 64 {
                lo |= (UInt64(1) << UInt64(index))
            } else if index >= 64 && index < 128 {
                hi |= (UInt64(1) << UInt64(index - 64))
            }
        }

        func intersects(_ other: GroupBitset) -> Bool {
            (lo & other.lo) != 0 || (hi & other.hi) != 0
        }
    }

    enum CulinaryForm: Hashable, Sendable {
        case wholeRaw
        case stewCut
        case boneIn
        case minced
        case processed
        case stapleOrBaked
        case cookingOil
        case sauceOrCondiment
        case drySpiceOrPowder
    }

    /// Prep, grade, commercial, freshness, and cooking-role modifiers stripped before core comparison.
    private static let strippablePrefixes: [String] = [
        "去皮去骨", "去骨去皮", "特级初榨", "黑安格斯", "肥瘦相间", "二八肥瘦", "三七肥瘦",
        "去虾线", "可生食", "零添加", "无公害", "安格斯", "炒制用", "腌制用", "烹饪用",
        "凉拌用", "煎制用", "炖煮用", "带皮", "带骨", "去皮", "去骨", "剔骨", "无骨",
        "无刺", "去籽", "去蒂", "去核", "去壳", "去根", "去筋", "洗净", "沥干", "新鲜",
        "冷鲜", "冰鲜", "冷冻", "速冻", "解冻", "原切", "鲜切", "现切", "手切", "厚切",
        "薄切", "谷饲", "草饲", "供港", "高原", "霜打", "生态", "无抗", "精品", "精选",
        "优选", "特选", "优质", "正宗", "澳洲", "进口", "国产", "安心", "严选", "纯瘦",
        "农家", "有机", "散养", "薄盐", "低钠", "低脂", "脱脂", "全脂", "无糖", "特级",
        "即食", "整颗", "整个", "手撕", "鲜嫩", "切块", "切片", "切丁", "切丝", "切碎",
        "广式", "川味", "日式", "韩式", "泰式", "五常", "东北",
        "熟", "生", "鲜", "嫩", "老", "纯", "大", "小"
    ]

    /// Cut suffixes trimmed when the remaining base name still has at least 2 characters.
    private static let cutSuffixes: [String] = [
        "绞肉", "肉馅", "肉末", "肉丁", "肉丝", "肉片", "肉块",
        "丁", "丝", "片", "块", "末", "蓉", "泥", "段", "圈", "条", "碎", "粒", "瓣", "头", "馅", "柳", "卷"
    ]

    /// Strict synonym canonicalization (treated as exact matches, e.g. 西红柿 == 番茄).
    private static let exactAliases: [String: String] = [
        "西红柿": "番茄",
        "马铃薯": "土豆",
        "洋芋": "土豆",
        "西蓝花": "西兰花",
        "绿菜花": "西兰花",
        "花椰菜": "菜花",
        "小葱": "葱",
        "香葱": "葱",
        "葱花": "葱",
        "葱段": "葱",
        "葱末": "葱",
        "大蒜": "蒜",
        "蒜瓣": "蒜",
        "蒜头": "蒜",
        "蒜末": "蒜",
        "蒜片": "蒜",
        "蒜蓉": "蒜",
        "蒜泥": "蒜",
        "独头蒜": "蒜",
        "生姜": "姜",
        "姜片": "姜",
        "姜丝": "姜",
        "姜末": "姜",
        "姜蓉": "姜",
        "老姜": "姜",
        "嫩姜": "姜",
        "食盐": "盐",
        "海盐": "盐",
        "精盐": "盐",
        "白砂糖": "白糖",
        "细砂糖": "白糖",
        "绵白糖": "白糖",
        "生粉": "淀粉",
        "玉米淀粉": "淀粉",
        "炒制用油": "食用油",
        "腌制用油": "食用油",
        "底油": "食用油",
        "炒菜油": "食用油",
        "色拉油": "食用油",
        "植物油": "食用油",
        "辣白菜": "泡菜",
        "韩式泡菜": "泡菜",
        "卷心菜": "包菜",
        "圆白菜": "包菜",
        "甘蓝": "包菜",
        "小米辣": "小米辣",
        "小米椒": "小米辣",
        "朝天椒": "小米辣",
        "指天椒": "小米辣",
        "泰椒": "小米辣",
        "小苏打": "小苏打",
        "老干妈": "老干妈",
        "大葱": "大葱",
        "大白菜": "大白菜",
        "小白菜": "小白菜",
        "小排": "小排",
        "小番茄": "小番茄",
        "小油菜": "小油菜",
        "老豆腐": "老豆腐",
        "老抽": "老抽",
        "生抽": "生抽",
        "生菜": "生菜",
        "嫩豆腐": "嫩豆腐",
        "熟米饭": "熟米饭"
    ]

    /// Fine-grained culinary equivalence groups (matched only within compatible CulinaryForm).
    static let flexibleGroups: [[String]] = [
        // 0: Beef tender / stir-fry / grill cuts
        [
            "牛肉", "牛里脊", "牛柳", "菲力", "牛上脑", "上脑", "眼肉", "牛眼肉", "肉眼",
            "西冷", "沙朗", "板腱", "牡蛎肉", "吊龙", "匙仁", "匙柄", "嫩牛肉", "雪花牛",
            "雪花牛肉", "牛霖", "牛梅花", "牛肩", "牛肩肉", "牛前腿", "牛后腿", "瘦牛肉",
            "牛排", "黄牛肉", "和牛", "安格斯牛", "肥牛", "肥牛卷", "牛肉卷", "牛五花",
            "牛米龙", "牛臀肉", "牛胸口"
        ],
        // 1: Beef stew cuts
        ["牛腩", "牛腩块", "牛腱", "牛腱子", "牛腱心", "牛肋条", "牛窝骨", "牛筋"],
        // 2: Beef minced
        ["牛肉馅", "牛肉末", "牛绞肉", "牛肉糜", "牛肉沫", "黄牛肉馅", "黄牛肉末"],
        // 3: Pork whole cuts
        [
            "猪肉", "猪里脊", "猪柳", "里脊肉", "猪瘦肉", "瘦肉", "猪梅花", "梅花肉",
            "五花肉", "猪五花", "前腿肉", "后腿肉", "前槽肉", "二刀肉", "夹心肉",
            "猪颈肉", "松板肉", "雪花猪肉", "黑猪肉", "猪腩", "猪排", "猪肩肉"
        ],
        // 4: Pork minced
        ["猪肉馅", "猪肉末", "肉馅", "肉末", "猪绞肉", "肉糜", "猪肉沫"],
        // 5: Pork bone-in
        ["排骨", "肋排", "小排", "仔排", "猪排骨", "筒骨", "脊骨", "龙骨", "猪蹄", "猪脚"],
        // 6: Chicken leg cuts
        ["鸡腿肉", "鸡腿", "琵琶腿", "鸡全腿", "鸡上腿", "鸡排", "手枪腿"],
        // 7: Chicken breast cuts
        ["鸡胸肉", "鸡胸", "鸡脯肉", "鸡小胸", "鸡柳", "即食鸡胸"],
        // 8: Chicken whole / generic
        ["鸡肉", "三黄鸡", "童子鸡", "乌鸡", "土鸡", "柴鸡", "清远鸡", "整鸡", "鸡块"],
        // 9: Chicken wings
        ["鸡翅中", "鸡翅", "鸡翅根", "鸡全翅", "翅中", "翅根"],
        // 10: Lamb whole
        ["羊肉", "羊肉卷", "肥羊", "肥羊卷", "羊腿肉", "羊后腿", "羊前腿", "羊里脊", "羊肩肉"],
        // 11: Lamb stew / bone-in
        ["羊腩", "羊排", "羊蝎子"],
        // 12: Duck whole
        ["鸭肉", "鸭胸", "鸭胸肉", "鸭腿", "老鸭", "麻鸭"],
        // 13: Cooking oils
        [
            "食用油", "花生油", "菜籽油", "玉米油", "大豆油", "葵花籽油", "橄榄油",
            "调和油", "牛油果油", "稻米油", "山茶油", "茶籽油", "核桃油", "亚麻籽油",
            "芥花油", "色拉油", "植物油", "油"
        ],
        // 14: Light soy sauce
        ["生抽", "酱油", "味极鲜", "一品鲜", "蒸鱼豉油", "豉油", "薄盐生抽", "头抽"],
        // 15: Dark soy sauce
        ["老抽", "红烧酱油", "草菇老抽"],
        // 16: Vinegar
        ["陈醋", "香醋", "米醋", "白醋", "食醋", "黑醋", "醋"],
        // 17: Cooking wine
        ["料酒", "花雕酒", "黄酒", "味淋", "米酒", "广东米酒"],
        // 18: Sugar
        ["白糖", "冰糖", "红糖", "代糖", "黄冰糖", "赤藓糖醇", "糖"],
        // 19: Starch
        ["淀粉", "土豆淀粉", "红薯淀粉", "太白粉", "豌豆淀粉", "木薯淀粉", "生粉", "玉米淀粉"],
        // 20: Basil & Thai herbs
        ["打抛叶", "金不换", "罗勒", "九层塔", "圣罗勒"],
        // 21: Mild / stir-fry peppers
        [
            "青椒", "红椒", "黄椒", "彩椒", "甜椒", "柿子椒", "灯笼椒", "圆椒",
            "螺丝椒", "薄皮椒", "杭椒", "牛角椒", "尖椒", "青尖椒", "线椒", "青线椒", "菜椒"
        ],
        // 22: Spicy chilies
        ["小米辣", "小米椒", "朝天椒", "泰椒", "指天椒", "美人椒", "红尖椒", "二荆条", "红线椒", "干辣椒", "野山椒", "泡椒"],
        // 23: Tomato
        ["番茄", "圣女果", "小番茄", "千禧果", "水果番茄", "沙瓤番茄"],
        // 24: Bok choy / green leafy
        ["青菜", "小白菜", "上海青", "油菜", "小油菜", "鸡毛菜", "菜心", "广东菜心", "奶白菜", "快菜"],
        // 25: Lettuce
        ["生菜", "油麦菜", "罗马生菜", "球生菜", "奶油生菜", "紫叶生菜", "意大利生菜"],
        // 26: Napa cabbage
        ["娃娃菜", "大白菜", "白菜", "黄心菜"],
        // 27: Onion
        ["洋葱", "紫洋葱", "黄洋葱", "白洋葱", "紫皮洋葱", "黄皮洋葱"],
        // 28: Rice
        ["米饭", "熟米饭", "隔夜饭", "即食米饭", "大米", "丝苗米", "珍珠米", "香米", "糙米", "五常大米", "东北大米"],
        // 29: Finfish
        ["鱼", "鱼片", "鱼柳", "巴沙鱼", "龙利鱼", "鳕鱼", "鲈鱼", "黑鱼", "三文鱼", "鲷鱼", "罗非鱼", "草鱼", "鲫鱼", "带鱼", "黄花鱼", "青花鱼", "鲭鱼"],
        // 30: Shrimp & prawns
        ["虾", "虾仁", "基围虾", "白虾", "南美白虾", "大虾", "青虾", "黑虎虾", "明虾", "罗氏虾", "北极甜虾"],
        // 31: Tofu (soft & firm)
        ["豆腐", "嫩豆腐", "内酯豆腐", "绢豆腐", "老豆腐", "北豆腐", "南豆腐", "卤水豆腐", "韧豆腐", "千叶豆腐"],
        // 32: Dry soy products
        ["豆干", "豆腐干", "香干", "豆皮", "千张", "百叶", "腐竹", "油豆皮"],
        // 33: Mushrooms
        ["蘑菇", "菌菇", "香菇", "鲜香菇", "口蘑", "白蘑菇", "杏鲍菇", "平菇", "蟹味菇", "白玉菇", "海鲜菇", "金针菇", "秀珍菇", "茶树菇", "鸡腿菇", "鹿茸菇"],
        // 34: Dairy milk
        [
            "牛奶", "纯牛奶", "鲜牛奶", "鲜奶", "巴氏奶", "巴氏杀菌乳", "有机奶", "有机牛奶",
            "脱脂牛奶", "脱脂奶", "低脂牛奶", "低脂奶", "全脂牛奶", "全脂奶", "水牛奶",
            "娟姗奶", "酪蛋白", "a2牛奶", "a2鲜奶"
        ],
        // 35: Yogurt
        ["酸奶", "希腊酸奶", "无糖酸奶", "老酸奶", "发酵乳", "风味发酵乳"],
        // 36: Eggs
        ["鸡蛋", "土鸡蛋", "草鸡蛋", "柴鸡蛋", "鲜鸡蛋", "乌鸡蛋", "无菌蛋", "鸭蛋"],
        // 37: Cheese
        ["芝士", "芝士片", "马苏里拉", "马苏里拉芝士", "奶酪", "切达", "切达芝士", "帕玛森"],
        // 38: Processed pork/ham
        ["火腿", "火腿肠", "午餐肉", "培根", "烤肠", "香肠", "脆皮肠", "热狗肠"],
        // 39: Bread & toast
        ["吐司", "全麦吐司", "白吐司", "牛奶吐司", "厚吐司", "面包", "贝果", "全麦面包", "法棍"],
        // 40: Noodles
        [
            "面条", "干拉条子面", "拉条子", "拉条子面", "新疆拌面", "挂面", "荞麦面", "全麦面",
            "拉面", "鲜面条", "乌冬面", "意面", "意大利面", "手擀面", "宽面", "细面",
            "刀削面", "烩面", "扯面", "碱水面", "竹升面", "阳春面", "鸡蛋面", "龙须面", "魔芋面"
        ],
        // 41: Rice noodles & vermicelli
        ["粉丝", "粉条", "宽粉", "红薯粉条", "土豆粉", "米粉", "米线", "河粉", "桂林米粉", "魔芋丝"],
        // 42: Oyster sauce
        ["蚝油", "鲍鱼汁"],
        // 43: Fish sauce
        ["鱼露", "虾油"],
        // 44: Sesame oil
        ["香油", "芝麻油", "小磨香油"],
        // 45: Peppercorn / ground pepper
        ["黑胡椒", "白胡椒", "胡椒粉", "黑胡椒粉", "白胡椒粉", "黑胡椒碎", "黑椒碎", "胡椒"],
        // 46: Scallion / leek
        ["葱", "大葱", "京葱", "蒜苗", "青蒜", "红葱头", "干葱"],
        // 47: Bean sprouts
        ["豆芽", "绿豆芽", "黄豆芽"],
        // 48: Cabbage
        ["包菜", "手撕包菜", "牛心菜", "紫甘蓝"],
        // 49: Broccoli & cauliflower
        ["西兰花", "菜花", "有机菜花", "松花菜"],
        // 50: Cooking spicy chili oil
        ["辣椒油", "红油", "油泼辣子", "辣油"]
    ]

    /// Direct same-form child cuts for generic parent recipe names.
    /// Matching a parent to one of these same-form children yields Tier 1 `.subtype` (sufficient stock).
    private static let genericParentFamilies: [String: [String]] = [
        "牛肉": [
            "牛里脊", "牛柳", "菲力", "牛上脑", "上脑", "眼肉", "牛眼肉", "肉眼",
            "西冷", "沙朗", "板腱", "牡蛎肉", "吊龙", "匙仁", "匙柄", "嫩牛肉",
            "雪花牛", "雪花牛肉", "牛霖", "牛梅花", "牛肩", "牛肩肉", "牛前腿",
            "牛后腿", "瘦牛肉", "牛排", "黄牛肉", "和牛", "安格斯牛", "肥牛",
            "肥牛卷", "牛肉卷", "牛五花", "牛米龙", "牛臀肉", "牛肉"
        ],
        "瘦牛肉": ["牛里脊", "牛柳", "菲力", "牛霖", "牛后腿", "板腱", "吊龙", "瘦牛肉"],
        "牛排": ["眼肉", "牛眼肉", "肉眼", "西冷", "沙朗", "菲力", "板腱", "牛上脑", "牛排"],
        "牛肉馅": ["牛肉馅", "牛肉末", "牛绞肉", "牛肉糜", "牛肉沫", "黄牛肉馅", "黄牛肉末"],
        "牛肉末": ["牛肉馅", "牛肉末", "牛绞肉", "牛肉糜", "牛肉沫", "黄牛肉馅", "黄牛肉末"],
        "猪肉": [
            "猪里脊", "猪柳", "里脊肉", "猪瘦肉", "瘦肉", "猪梅花", "梅花肉",
            "五花肉", "猪五花", "前腿肉", "后腿肉", "前槽肉", "二刀肉", "夹心肉",
            "猪颈肉", "松板肉", "雪花猪肉", "黑猪肉", "猪腩", "猪排", "猪肩肉", "猪肉"
        ],
        "瘦肉": ["猪里脊", "猪柳", "里脊肉", "猪瘦肉", "前腿肉", "后腿肉", "猪梅花", "梅花肉"],
        "猪肉馅": ["猪肉馅", "猪肉末", "肉馅", "肉末", "猪绞肉", "肉糜", "猪肉沫"],
        "猪肉末": ["猪肉馅", "猪肉末", "肉馅", "肉末", "猪绞肉", "肉糜", "猪肉沫"],
        "鸡肉": [
            "鸡腿肉", "鸡腿", "琵琶腿", "鸡全腿", "鸡上腿", "鸡排", "手枪腿",
            "鸡胸肉", "鸡胸", "鸡脯肉", "鸡小胸", "鸡柳", "即食鸡胸",
            "三黄鸡", "童子鸡", "乌鸡", "土鸡", "柴鸡", "清远鸡", "整鸡", "鸡块", "鸡肉"
        ],
        "羊肉": ["羊肉", "羊肉卷", "肥羊", "肥羊卷", "羊腿肉", "羊后腿", "羊前腿", "羊里脊", "羊肩肉"],
        "鸭肉": ["鸭肉", "鸭胸", "鸭胸肉", "鸭腿", "老鸭", "麻鸭"],
        "食用油": [
            "花生油", "菜籽油", "玉米油", "大豆油", "葵花籽油", "橄榄油",
            "调和油", "牛油果油", "稻米油", "山茶油", "茶籽油", "核桃油",
            "亚麻籽油", "芥花油", "色拉油", "植物油", "食用油"
        ],
        "油": [
            "花生油", "菜籽油", "玉米油", "大豆油", "葵花籽油", "橄榄油",
            "调和油", "牛油果油", "稻米油", "山茶油", "茶籽油", "核桃油",
            "亚麻籽油", "芥花油", "色拉油", "植物油", "食用油"
        ],
        "牛奶": [
            "牛奶", "纯牛奶", "鲜牛奶", "鲜奶", "巴氏奶", "巴氏杀菌乳", "有机奶", "有机牛奶",
            "脱脂牛奶", "脱脂奶", "低脂牛奶", "低脂奶", "全脂牛奶", "全脂奶",
            "水牛奶", "娟姗奶", "酪蛋白", "a2牛奶", "a2鲜奶"
        ],
        "面条": [
            "面条", "干拉条子面", "拉条子", "拉条子面", "新疆拌面", "挂面", "荞麦面", "全麦面",
            "拉面", "鲜面条", "乌冬面", "意面", "意大利面", "手擀面", "宽面", "细面",
            "刀削面", "烩面", "扯面", "碱水面", "竹升面", "阳春面", "鸡蛋面", "龙须面"
        ],
        "大米": ["大米", "丝苗米", "珍珠米", "香米", "糙米", "五常大米", "东北大米"],
        "青菜": ["青菜", "小白菜", "上海青", "油菜", "小油菜", "鸡毛菜", "菜心", "广东菜心", "奶白菜", "快菜"],
        "鸡蛋": ["鸡蛋", "土鸡蛋", "草鸡蛋", "柴鸡蛋", "鲜鸡蛋", "乌鸡蛋", "无菌蛋"],
        "洋葱": ["洋葱", "紫洋葱", "黄洋葱", "白洋葱", "紫皮洋葱", "黄皮洋葱"],
        "豆腐": ["豆腐", "嫩豆腐", "内酯豆腐", "绢豆腐", "老豆腐", "北豆腐", "南豆腐", "卤水豆腐", "韧豆腐"],
        "辣椒": [
            "青椒", "红椒", "螺丝椒", "杭椒", "尖椒", "青尖椒", "线椒",
            "小米辣", "小米椒", "朝天椒", "美人椒", "红尖椒", "二荆条", "干辣椒"
        ],
        "鱼": ["鱼", "鱼片", "鱼柳", "巴沙鱼", "龙利鱼", "鳕鱼", "鲈鱼", "黑鱼", "三文鱼", "鲷鱼", "罗非鱼", "草鱼", "鲫鱼", "带鱼", "黄花鱼", "青花鱼", "鲭鱼"],
        "虾": ["虾", "虾仁", "基围虾", "白虾", "南美白虾", "大虾", "青虾", "黑虎虾", "明虾", "罗氏虾"],
        "蘑菇": ["蘑菇", "菌菇", "香菇", "鲜香菇", "口蘑", "白蘑菇", "杏鲍菇", "平菇", "蟹味菇", "白玉菇", "海鲜菇", "金针菇", "秀珍菇", "茶树菇", "鸡腿菇", "鹿茸菇"],
        "菌菇": ["蘑菇", "菌菇", "香菇", "鲜香菇", "口蘑", "白蘑菇", "杏鲍菇", "平菇", "蟹味菇", "白玉菇", "海鲜菇", "金针菇", "秀珍菇", "茶树菇", "鸡腿菇", "鹿茸菇"],
        "酱油": ["生抽", "酱油", "味极鲜", "一品鲜", "蒸鱼豉油", "豉油", "薄盐生抽", "头抽"],
        "醋": ["陈醋", "香醋", "米醋", "白醋", "食醋", "黑醋"],
        "糖": ["白糖", "冰糖", "红糖", "代糖", "黄冰糖", "赤藓糖醇"]
    ]

    /// Ordered broad protein/food family table used for deterministic cross-form fallback
    /// (wholeRaw <-> stewCut / minced) and categoryTag fallback matching.
    private static let familyByGroupIndex: [(Int, String)] = [
        (0, "beef"), (1, "beef"), (2, "beef"),
        (3, "pork"), (4, "pork"), (5, "pork"),
        (6, "chicken"), (7, "chicken"), (8, "chicken"), (9, "chicken"),
        (10, "lamb"), (11, "lamb"),
        (12, "duck"),
        (13, "cookingOil"),
        (23, "tomato"),
        (29, "fish"),
        (30, "shrimp"),
        (31, "tofu"),
        (33, "mushroom"),
        (34, "milk"),
        (35, "yogurt"),
        (36, "egg"),
        (37, "cheese"),
        (40, "noodle")
    ]

    private static let nonBeefWords: [String] = [
        "牛油果", "牛奶", "牛蒡", "蜗牛", "牛角椒", "牛角包", "牛轧糖", "牛心菜", "牛油", "蜗"
    ]

    private static let nonFinfishWords: [String] = [
        "鱿鱼", "章鱼", "墨鱼", "鲍鱼", "八爪鱼", "鱼露", "鱼豆腐", "鱼丸", "木鱼花", "鱼腥草", "鳄鱼"
    ]

    private static let nonRawOilVeggies: [String] = [
        "油菜", "小油菜", "油麦菜", "油豆腐", "油豆皮", "油面筋", "奶油生菜", "黄油生菜", "奶油白菜", "奶油草莓", "牛油果"
    ]

    private static let cookingOilTokens: [String] = [
        "食用油", "花生油", "菜籽油", "玉米油", "大豆油", "葵花籽油", "橄榄油",
        "调和油", "牛油果油", "稻米油", "山茶油", "茶籽油", "核桃油", "亚麻籽油",
        "芥花油", "色拉油", "植物油", "炒制用油", "腌制用油", "底油", "炒菜油"
    ]

    private static let dryNoodleOrVermicelliTokens: [String] = [
        "肠粉", "粉丝", "粉条", "宽粉", "红薯粉条", "土豆粉", "米粉", "桂林米粉",
        "米线", "河粉", "凉粉", "酸辣粉", "螺蛳粉", "通心粉", "魔芋丝"
    ]

    private static let drySpiceFaceTokens: [String] = [
        "辣椒面", "孜然面", "胡椒面", "花椒面", "五香面", "干碟"
    ]

    private static let protectedTerms: Set<String> = Set(flexibleGroups.flatMap { $0 })

    /// Always-available household basics (tap/boiled/hot/cold/ice water, ice cubes)
    /// excluded from fridge inventory matching, gap reports, and stock deductions.
    private static let alwaysAvailableBasicTerms: Set<String> = [
        "水", "清水", "热水", "温水", "冷水", "凉水", "冰水", "开水", "沸水", "滚水",
        "白水", "白开水", "凉白开", "温开水", "热开水", "冷开水", "凉开水",
        "温热水", "温热开水", "滚开水", "滚烫开水", "滚烫热水", "烫水",
        "常温水", "室温水", "自来水", "饮用水", "纯净水", "纯水", "净水", "直饮水", "过滤水", "食用水",
        "热清水", "温清水", "冷清水", "凉清水", "冰凉水", "冰镇水",
        "煮面水", "煮面的水", "底水", "水量", "加水量",
        "冰", "冰块", "碎冰", "食用冰", "食用冰块", "冰水混合物",
        "water", "hotwater", "warmwater", "coldwater", "coolwater", "boilingwater", "boiledwater",
        "icewater", "icedwater", "tapwater", "drinkingwater", "filteredwater", "purifiedwater",
        "plainwater", "roomtemperaturewater", "lukewarmwater",
        "ice", "icecube", "icecubes", "crushedice"
    ]

    private static let alwaysAvailableLeadingModifiers: [String] = [
        "刚烧开的", "刚烧开", "烧开的", "烧开", "煮沸的", "煮沸", "沸腾的", "沸腾",
        "滚烫的", "滚烫", "微温的", "微温", "温热的", "温热", "常温的", "常温",
        "室温的", "室温", "凉透的", "晾凉的", "放凉的", "干净的", "干净",
        "适量", "足量", "少量", "少许", "大量", "多量", "一点点", "一点", "加"
    ]

    private static let alwaysAvailableTrailingModifiers: [String] = [
        "适量", "少许", "若干", "足量"
    ]

    private static let plainWaterSuffixTargets: [String] = [
        "白开水", "凉白开", "温开水", "热开水", "冷开水", "凉开水",
        "纯净水", "饮用水", "自来水", "清水", "热水", "温水", "冷水",
        "凉水", "冰水", "开水", "沸水", "滚水", "水"
    ]

    static func isAlwaysAvailableBasic(_ rawName: String) -> Bool {
        let alts = expandAlternatives(rawName)
            .map { normalizeStripped($0) }
            .filter { !$0.isEmpty }
        guard !alts.isEmpty else { return false }
        return alts.allSatisfy { isSingleAlwaysAvailableBasic($0) }
    }

    static func hasAlwaysAvailableFallback(_ rawName: String) -> Bool {
        let alts = expandAlternatives(rawName)
            .map { normalizeStripped($0) }
            .filter { !$0.isEmpty }
        guard !alts.isEmpty else { return false }
        return alts.contains { isSingleAlwaysAvailableBasic($0) }
    }

    private static func isSingleAlwaysAvailableBasic(_ stripped: String) -> Bool {
        var s = stripped
        guard !s.isEmpty else { return false }
        if alwaysAvailableBasicTerms.contains(s) { return true }

        var trimmedTail = true
        while trimmedTail {
            trimmedTail = false
            for suffix in alwaysAvailableTrailingModifiers where s.hasSuffix(suffix) && s.count > suffix.count {
                s = String(s.dropLast(suffix.count))
                trimmedTail = true
                break
            }
        }
        if alwaysAvailableBasicTerms.contains(s) { return true }

        s = s.replacingOccurrences(
            of: #"^(?:约|大约|大概)?[0-9]+(?:\.[0-9]+)?(?:[-—–~～至到][0-9]+(?:\.[0-9]+)?)?(?:℃|°c|度)(?:左右)?(?:的)?"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        if alwaysAvailableBasicTerms.contains(s) { return true }

        var trimmedHead = true
        while trimmedHead {
            trimmedHead = false
            for prefix in alwaysAvailableLeadingModifiers where s.hasPrefix(prefix) && s.count > prefix.count {
                s = String(s.dropFirst(prefix.count))
                trimmedHead = true
                break
            }
        }
        if alwaysAvailableBasicTerms.contains(s) { return true }

        if s.hasPrefix("的"), s.count > 1 {
            let afterDe = String(s.dropFirst())
            if alwaysAvailableBasicTerms.contains(afterDe) { return true }
        }

        if s.hasSuffix("用水") && s.count >= 3 {
            return true
        }

        if s.hasPrefix("没过") {
            if plainWaterSuffixTargets.contains(where: { s.hasSuffix("的" + $0) || s.hasSuffix($0) }) {
                return true
            }
        }

        return false
    }

    /// Precomputed normalized inventory entry to avoid repeated string normalization across recipe lists.
    struct PreparedInventoryItem: Sendable {
        let item: InventoryItemSnapshot
        let rawNormalized: String
        let strippedNormalized: String
        let core: String
        let form: CulinaryForm
        let groupMask: GroupBitset
        let family: String?
        let tagFamily: String?
    }

    struct PreparedInventory: Sendable {
        let entries: [PreparedInventoryItem]

        static let empty = PreparedInventory(entries: [])
    }

    private struct PreparedQueryAlt {
        let raw: String
        let stripped: String
        let core: String
        let form: CulinaryForm
        let mask: GroupBitset
        let family: String?
        let directChildren: [String]?
    }

    static func prepareInventory(_ availableItems: [InventoryItemSnapshot]) -> PreparedInventory {
        let entries: [PreparedInventoryItem] = availableItems.compactMap { item in
            let raw = normalizeLiteral(item.name)
            let stripped = normalizeStripped(item.name)
            let core = canonicalCore(item.name)
            guard !core.isEmpty else { return nil }
            let form = detectCulinaryForm(stripped)
            let mask = flexibleGroupMask(for: core, stripped: stripped, form: form)
            let family = inferFamily(from: mask)
            let tagFamily = categoryTagFamily(for: item.categoryTag)
            return PreparedInventoryItem(
                item: item,
                rawNormalized: raw,
                strippedNormalized: stripped,
                core: core,
                form: form,
                groupMask: mask,
                family: family,
                tagFamily: tagFamily
            )
        }
        return PreparedInventory(entries: entries)
    }

    static func normalizeLiteralPublic(_ raw: String) -> String {
        normalizeLiteral(raw)
    }

    static func normalizeStrippedPublic(_ raw: String) -> String {
        normalizeStripped(raw)
    }

    private static func stripParentheticals(_ input: String) -> String {
        guard input.contains("(") || input.contains("（") || input.contains("【") || input.contains("[") else {
            return input
        }
        var out = String()
        out.reserveCapacity(input.count)
        var parenDepth = 0
        var bracketDepth = 0
        for ch in input {
            if ch == "(" || ch == "（" {
                parenDepth += 1
            } else if (ch == ")" || ch == "）") && parenDepth > 0 {
                parenDepth -= 1
            } else if ch == "【" || ch == "[" {
                bracketDepth += 1
            } else if (ch == "】" || ch == "]") && bracketDepth > 0 {
                bracketDepth -= 1
            } else if parenDepth == 0 && bracketDepth == 0 {
                out.append(ch)
            }
        }
        return out
    }

    private static func normalizeLiteral(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
    }

    private static func normalizeStripped(_ raw: String) -> String {
        normalizeLiteral(stripParentheticals(raw))
    }

    static func detectCulinaryForm(_ stripped: String) -> CulinaryForm {
        guard !stripped.isEmpty else { return .wholeRaw }

        // 1. Cooking oils (check before generic sauce/oil suffixes)
        if stripped == "油" || cookingOilTokens.contains(where: { stripped == $0 || stripped.hasSuffix($0) }) {
            return .cookingOil
        }

        // 2. Dry spice blends ending with "面" (must precede staple noodle "面" check)
        if drySpiceFaceTokens.contains(where: { stripped.contains($0) }) {
            return .drySpiceOrPowder
        }

        // 3. Rice noodles / vermicelli / starch noodles (must precede powder "粉" and sausage "肠" checks)
        if dryNoodleOrVermicelliTokens.contains(where: { stripped.contains($0) }) {
            return .stapleOrBaked
        }

        // 4. Wet sauces, liquid condiments, finishing oils, stocks, and pastes
        let sauceSuffixes = [
            "酱", "汁", "膏", "露", "醋", "沙司", "底料", "汤底", "卤料", "蘸料", "腌料", "调料", "料汁",
            "高汤", "浓汤宝", "糖浆", "酱油", "生抽", "老抽", "豉油", "蚝油", "香油", "芝麻油",
            "辣椒油", "红油", "辣油", "花椒油", "藤椒油", "葱油", "虾油", "牛油", "黄油", "猪油", "奶油",
            "料酒", "花雕酒", "黄酒", "味淋", "米酒"
        ]
        if stripped == "醋" || stripped == "老干妈" || stripped == "剁椒" || stripped == "腐乳"
            || stripped == "味极鲜" || stripped == "一品鲜" || stripped == "油泼辣子"
            || stripped == "蜂蜜" || stripped == "豆瓣" || stripped == "郫县豆瓣"
            || stripped.contains("咖喱") || stripped.contains("老干妈") || stripped.contains("浓汤宝")
            || sauceSuffixes.contains(where: { stripped.hasSuffix($0) }) {
            if !nonRawOilVeggies.contains(where: { stripped == $0 || stripped.hasSuffix($0) }) {
                return .sauceOrCondiment
            }
        }

        // 5. Dry spices, salts, sugars, starches, and powdered seasonings
        let dryPowderSuffixes = [
            "淀粉", "生粉", "太白粉", "鸡精", "鸡粉", "味精", "奶粉", "藕粉", "泡打粉",
            "酵母粉", "面粉", "糯米粉", "粘米粉", "玉米面", "松茸鲜", "小苏打", "食用碱",
            "胡椒", "胡椒粉", "胡椒碎", "胡椒粒", "黑椒碎", "孜然", "孜然粉", "孜然粒",
            "花椒", "花椒粉", "辣椒粉", "蒜粉", "姜粉", "洋葱粉", "五香粉", "十三香", "糖醇"
        ]
        if stripped == "盐" || stripped == "糖"
            || stripped.hasSuffix("盐") || stripped.hasSuffix("糖")
            || stripped.hasSuffix("粉") && !stripped.hasSuffix("凉粉") && !stripped.hasSuffix("宽粉")
            || dryPowderSuffixes.contains(where: { stripped == $0 || stripped.hasSuffix($0) }) {
            return .drySpiceOrPowder
        }

        // 6. Staples, noodles, breads, dumplings, pastries (prevents 鸡蛋面->鸡蛋, 牛奶吐司->牛奶)
        let stapleTokens = [
            "吐司", "面包", "贝果", "可颂", "法棍", "馒头", "包子", "花卷", "烧麦",
            "饺子", "水饺", "煎饺", "蒸饺", "馄饨", "云吞", "抄手", "汤圆", "元宵",
            "蛋挞", "蛋卷", "蛋糕", "饼干", "华夫", "松饼", "手抓饼", "馅饼", "葱油饼", "煎饼", "烙饼", "披萨",
            "拉条子", "拌面", "挂面", "拉面", "荞麦面", "全麦面", "乌冬面", "意面", "意大利面",
            "方便面", "泡面", "面条", "宽面", "细面", "刀削面", "烩面", "扯面", "碱水面",
            "手擀面", "竹升面", "阳春面", "鸡蛋面", "龙须面", "魔芋面", "冷面", "年糕"
        ]
        if stapleTokens.contains(where: { stripped.contains($0) }) || stripped.hasSuffix("饼") {
            return .stapleOrBaked
        }

        // 7. Processed deli meats, meatballs, jerky, sausages, fishcakes, cured eggs
        let processedTokens = [
            "火腿", "培根", "午餐肉", "肉松", "肉干", "肉脯", "肉枣", "罐头",
            "鱼豆腐", "鱼饼", "蟹棒", "蟹柳", "虾滑", "虾皮", "虾米", "虾条", "蟹排",
            "烤肠", "香肠", "腊肠", "脆皮肠", "热狗肠", "牛肉肠", "鸡肉肠", "淀粉肠",
            "牛肉丸", "牛丸", "肉丸", "鱼丸", "虾丸", "贡丸", "鸡肉丸", "猪肉丸",
            "卤牛肉", "酱牛肉", "风干牛", "卤蛋", "皮蛋", "松花蛋", "咸鸭蛋", "咸蛋", "茶叶蛋",
            "腊肉", "咸肉", "鸡米花", "木鱼花", "牛轧糖"
        ]
        if processedTokens.contains(where: { stripped.contains($0) })
            || stripped.hasSuffix("丸") || stripped.hasSuffix("肉干") || stripped.hasSuffix("肉脯")
            || stripped.hasSuffix("肉松") || stripped.hasSuffix("肠") {
            if !stripped.contains("肥肠") && !stripped.contains("大肠") && !stripped.contains("鹅肠") && !stripped.contains("鸭肠") {
                return .processed
            }
        }

        // 8. Minced / ground meat (must check BEFORE cutSuffixes strips 肉馅/肉末)
        let mincedTokens = ["绞肉", "肉馅", "肉末", "肉糜", "肉泥", "肉臊", "肉沫", "牛馅", "猪馅", "鸡馅", "羊馅", "虾泥"]
        if mincedTokens.contains(where: { stripped.contains($0) }) || stripped.hasSuffix("馅") {
            return .minced
        }

        // 9. Bone-in cuts (distinct from boneless stir-fry meat)
        let boneInTokens = [
            "排骨", "肋排", "小排", "仔排", "筒骨", "脊骨", "龙骨", "棒骨", "扇骨", "大骨",
            "猪蹄", "猪脚", "牛尾", "牛骨", "牛蝎子", "羊蝎子", "羊排",
            "鸡爪", "凤爪", "鸡架", "鸡脖", "鸡翅", "翅中", "翅根",
            "鸭脖", "鸭翅", "鸭掌", "鸭架", "鸭爪"
        ]
        if boneInTokens.contains(where: { stripped.contains($0) }) {
            return .boneIn
        }

        // 10. Slow-braise / stew cuts (lower priority than tender stir-fry cuts for generic 牛肉/羊肉)
        let stewTokens = ["牛腩", "牛腱", "牛肋条", "牛窝骨", "牛筋", "羊腩"]
        if stewTokens.contains(where: { stripped.contains($0) }) {
            return .stewCut
        }

        return .wholeRaw
    }

    private static func isIncompatibleLexicalOrForm(
        queryStripped: String,
        queryForm: CulinaryForm,
        itemStripped: String,
        itemForm: CulinaryForm
    ) -> Bool {
        // Explicit lexical collision guards
        if queryStripped.contains("豆芽") != itemStripped.contains("豆芽") {
            return true
        }
        let qNonBeef = nonBeefWords.contains(where: { queryStripped.contains($0) })
        let iNonBeef = nonBeefWords.contains(where: { itemStripped.contains($0) })
        if (qNonBeef && itemStripped.contains("牛") && !iNonBeef)
            || (iNonBeef && queryStripped.contains("牛") && !qNonBeef) {
            return true
        }
        if !(queryForm == .cookingOil && itemForm == .cookingOil) {
            if (queryStripped.contains("牛油果") && !itemStripped.contains("牛油果"))
                || (itemStripped.contains("牛油果") && !queryStripped.contains("牛油果")) {
                return true
            }
        }
        let qNonFish = nonFinfishWords.contains(where: { queryStripped.contains($0) })
        let iNonFish = nonFinfishWords.contains(where: { itemStripped.contains($0) })
        if (qNonFish && itemStripped.contains("鱼") && !iNonFish)
            || (iNonFish && queryStripped.contains("鱼") && !qNonFish) {
            return true
        }
        let qIsEgg = isEggTerm(queryStripped)
        let iIsEgg = isEggTerm(itemStripped)
        if (queryForm == .wholeRaw || itemForm == .wholeRaw) && qIsEgg != iIsEgg {
            return true
        }
        let qIsMushroom = queryStripped.contains("菇") || queryStripped.contains("菌") || queryStripped.contains("蘑")
        let iIsMushroom = itemStripped.contains("菇") || itemStripped.contains("菌") || itemStripped.contains("蘑")
        if queryForm == .wholeRaw && itemForm == .wholeRaw && qIsMushroom != iIsMushroom {
            return true
        }
        let isRawOrMeatForm: (CulinaryForm) -> Bool = { form in
            switch form {
            case .wholeRaw, .stewCut, .boneIn, .minced, .processed: return true
            default: return false
            }
        }
        if isRawOrMeatForm(queryForm) && isRawOrMeatForm(itemForm),
           let qSpecies = explicitMeatSpecies(queryStripped, isNonBeef: qNonBeef, isNonFish: qNonFish, isEgg: qIsEgg, isMushroom: qIsMushroom),
           let iSpecies = explicitMeatSpecies(itemStripped, isNonBeef: iNonBeef, isNonFish: iNonFish, isEgg: iIsEgg, isMushroom: iIsMushroom),
           qSpecies != iSpecies {
            return true
        }

        // Strict form isolation: processed, baked/staple, oils, sauces, dry spices never match raw produce/meat
        if queryForm == itemForm {
            return false
        }
        switch (queryForm, itemForm) {
        case (.wholeRaw, .stewCut), (.stewCut, .wholeRaw),
             (.wholeRaw, .minced), (.minced, .wholeRaw):
            return false
        default:
            return true
        }
    }

    private static func isEggTerm(_ stripped: String) -> Bool {
        stripped.hasSuffix("蛋")
            || stripped.contains("鸡蛋")
            || stripped.contains("鸭蛋")
            || stripped.contains("鹅蛋")
            || stripped.contains("鹌鹑蛋")
    }

    private static func explicitMeatSpecies(
        _ stripped: String,
        isNonBeef: Bool,
        isNonFish: Bool,
        isEgg: Bool,
        isMushroom: Bool
    ) -> String? {
        if isEgg || isMushroom || stripped.contains("鸡毛菜") || stripped.contains("菜心") {
            return nil
        }
        if stripped.contains("牛") && !isNonBeef { return "beef" }
        if stripped.contains("猪") { return "pork" }
        if stripped.contains("鸡") { return "chicken" }
        if stripped.contains("羊") { return "lamb" }
        if stripped.contains("鸭") { return "duck" }
        if stripped.contains("鹅") { return "goose" }
        if stripped.contains("鱼") && !isNonFish { return "fish" }
        if stripped.contains("虾") { return "shrimp" }
        return nil
    }

    private static func flexibleGroupMask(for core: String, stripped: String, form: CulinaryForm) -> GroupBitset {
        var mask = GroupBitset()
        let isNonBeef = nonBeefWords.contains(where: { stripped.contains($0) })
        let isNonFish = nonFinfishWords.contains(where: { stripped.contains($0) })
        let isExplicitOtherMeat = (stripped.contains("牛") && !isNonBeef)
            || stripped.contains("鸡")
            || stripped.contains("羊")
            || stripped.contains("鸭")
            || stripped.contains("鹅")
            || (stripped.contains("鱼") && !isNonFish)
            || stripped.contains("虾")
        let isPlantNotChicken = stripped.contains("菇") || stripped.contains("菌") || stripped.contains("菜")

        for idx in 0..<min(flexibleGroups.count, 128) {
            if (idx == 0 || idx == 1 || idx == 2) && isNonBeef { continue }
            if (idx == 3 || idx == 4 || idx == 5) && isExplicitOtherMeat { continue }
            if (idx == 6 || idx == 7 || idx == 8 || idx == 9) && (isPlantNotChicken || isEggTerm(stripped)) { continue }
            if idx == 21 && (stripped.contains("红尖椒") || stripped.contains("红线椒")) { continue }
            if idx == 26 && (stripped.contains("小白菜") || stripped.contains("奶白菜")) { continue }
            if idx == 31 && (stripped.contains("豆腐干") || stripped.contains("豆干")) { continue }
            if idx == 40 && (stripped.contains("面包") || stripped.contains("吐司")) { continue }
            if idx == 29 && isNonFish { continue }
            if idx == 13 && form != .cookingOil { continue }
            if idx == 14 && (stripped.contains("老抽") || stripped.contains("红烧酱油")) { continue }
            if (idx == 14 || idx == 15 || idx == 16 || idx == 17 || idx == 42 || idx == 43 || idx == 44 || idx == 50)
                && form != .sauceOrCondiment { continue }
            if (idx == 18 || idx == 19 || idx == 45) && form != .drySpiceOrPowder { continue }
            if idx == 38 && form != .processed { continue }
            if (idx == 39 || idx == 40 || idx == 41) && form != .stapleOrBaked { continue }
            if (idx == 2 || idx == 4) && form != .minced { continue }
            if (idx == 0 || idx == 3 || idx == 6 || idx == 7 || idx == 8 || idx == 10 || idx == 12)
                && form != .wholeRaw { continue }
            if idx == 1 && form != .stewCut { continue }
            if (idx == 5 || idx == 9) && form != .boneIn { continue }
            if (idx == 23 || idx == 29 || idx == 30 || idx == 34 || idx == 36) && form != .wholeRaw { continue }

            let group = flexibleGroups[idx]
            if group.contains(where: { token in
                token == core || token == stripped
                    || (token.count >= 2 && (core.contains(token) || stripped.contains(token)))
            }) {
                mask.insert(idx)
            }
        }
        return mask
    }

    private static func inferFamily(from mask: GroupBitset) -> String? {
        for (idx, family) in familyByGroupIndex {
            var bit = GroupBitset()
            bit.insert(idx)
            if mask.intersects(bit) {
                return family
            }
        }
        return nil
    }

    private static func categoryTagFamily(for rawTag: String) -> String? {
        let tag = rawTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !tag.isEmpty, tag != "other" else { return nil }
        switch tag {
        case "beef", "beefgeneric", "beeftenderloin", "beefsteak", "beeffatroll", "beefbrisket", "beefshank", "beefmince":
            return "beef"
        case "pork", "porkgeneric", "porktenderloin", "porkbelly", "porkcollar", "porkribs", "porkmince":
            return "pork"
        case "chicken", "chickenbreast", "chickenthigh", "chickenwhole", "rtcchicken":
            return "chicken"
        case "lamb", "mutton":
            return "lamb"
        case "duck":
            return "duck"
        case "milk", "freshmilk", "wholemilk", "skimmilk":
            return "milk"
        case "yogurt", "greekyogurt":
            return "yogurt"
        case "cheeseslice", "cheese":
            return "cheese"
        case "egg":
            return "egg"
        case "salmon", "basafish", "codfish", "fishgeneric", "fish":
            return "fish"
        case "shrimp", "prawn":
            return "shrimp"
        case "cookingoil", "oliveoil":
            return "cookingOil"
        case "tomato", "cherrytomato":
            return "tomato"
        case "softtofu", "firmtofu", "qianyietofu", "tofu":
            return "tofu"
        case "buttonmushroom", "mushroom", "driedmushroom":
            return "mushroom"
        case "drynoodle", "sobanoodle", "pasta", "latiaozi", "konjacnoodle", "noodle":
            return "noodle"
        default:
            return nil
        }
    }

    static func expandAlternatives(_ raw: String) -> [String] {
        let cleaned = stripParentheticals(raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned
            .replacingOccurrences(of: "或者", with: "或")
            .components(separatedBy: CharacterSet(charactersIn: "或/|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? [cleaned] : parts
    }

    static func canonicalCore(_ raw: String) -> String {
        var value = normalizeStripped(raw)

        if let direct = exactAliases[value] {
            return direct
        }

        // Iteratively strip prep/freshness/commercial prefixes while preserving known culinary terms
        var changed = true
        while changed && !protectedTerms.contains(value) {
            changed = false
            for prefix in strippablePrefixes {
                if value.hasPrefix(prefix), value.count - prefix.count >= 2 {
                    value = String(value.dropFirst(prefix.count))
                    changed = true
                    break
                }
            }
        }

        if let aliased = exactAliases[value] {
            return aliased
        }

        // Trim single cooking-cut suffix if not already a known culinary term
        if !protectedTerms.contains(value) {
            for suffix in cutSuffixes {
                if value.hasSuffix(suffix) {
                    let stem = String(value.dropLast(suffix.count))
                    if suffix.hasPrefix("肉") && stem.count >= 1 {
                        value = stem + "肉"
                        break
                    }
                    if stem.count >= 2 {
                        value = stem
                        break
                    }
                }
            }
        }

        if let aliased = exactAliases[value] {
            return aliased
        }
        return value
    }

    private static func prepareQueryAlts(for ingredientName: String) -> (alts: [PreparedQueryAlt], hasMultiple: Bool) {
        let alternatives = expandAlternatives(ingredientName)
        let preparedAlts: [PreparedQueryAlt] = alternatives.compactMap { alt in
            let raw = normalizeLiteral(alt)
            let stripped = normalizeStripped(alt)
            guard !stripped.isEmpty, !isSingleAlwaysAvailableBasic(stripped) else { return nil }
            let core = canonicalCore(alt)
            guard !core.isEmpty else { return nil }
            let form = detectCulinaryForm(stripped)
            let mask = flexibleGroupMask(for: core, stripped: stripped, form: form)
            let family = inferFamily(from: mask)
            let children = genericParentFamilies[core] ?? genericParentFamilies[stripped]
            return PreparedQueryAlt(
                raw: raw,
                stripped: stripped,
                core: core,
                form: form,
                mask: mask,
                family: family,
                directChildren: children
            )
        }
        return (preparedAlts, alternatives.count > 1)
    }

    private static func scoreEntry(
        _ entry: PreparedInventoryItem,
        against alts: [PreparedQueryAlt],
        hasMultipleAlts: Bool,
        aliasRules: [CompiledIngredientAliasRule]
    ) -> (tier: Int, matchKind: InventoryMatchKind, isFlexible: Bool)? {
        var best: (tier: Int, matchKind: InventoryMatchKind, isFlexible: Bool)? = nil

        func consider(tier: Int, kind: InventoryMatchKind, flexible: Bool) {
            if let current = best {
                if tier < current.tier {
                    best = (tier, kind, flexible)
                }
            } else {
                best = (tier, kind, flexible)
            }
        }

        for alt in alts {
            // Tier 0 (override): explicit user custom alias rule
            if !aliasRules.isEmpty, aliasRules.contains(where: { rule in
                rule.matches(
                    queryRaw: alt.raw,
                    queryStripped: alt.stripped,
                    queryCore: alt.core,
                    itemRaw: entry.rawNormalized,
                    itemStripped: entry.strippedNormalized,
                    itemCore: entry.core
                )
            }) {
                return (0, .exact, false)
            }

            // Tier 0: exact literal or strict alias match with same culinary form
            if entry.rawNormalized == alt.raw || entry.strippedNormalized == alt.stripped {
                return (0, .exact, false)
            }
            if entry.core == alt.core && entry.form == alt.form {
                let needsLabel = (entry.rawNormalized != alt.raw)
                    && (exactAliases[alt.raw] != entry.core)
                    && (exactAliases[entry.rawNormalized] != alt.core)
                    && (exactAliases[alt.stripped] != entry.core)
                    && (exactAliases[entry.strippedNormalized] != alt.core)
                    && hasMultipleAlts
                return (0, needsLabel ? .substitute : .exact, needsLabel)
            }

            if isIncompatibleLexicalOrForm(
                queryStripped: alt.stripped,
                queryForm: alt.form,
                itemStripped: entry.strippedNormalized,
                itemForm: entry.form
            ) {
                continue
            }

            // Tier 1: generic parent -> direct same-form child cut (e.g. 牛肉 -> 牛里脊 / 牛上脑, 食用油 -> 花生油)
            if entry.form == alt.form, let children = alt.directChildren {
                let matchesChild = children.contains { token in
                    entry.core == token || entry.strippedNormalized == token
                        || (token.count >= 2 && (entry.core.contains(token) || entry.strippedNormalized.contains(token)))
                }
                if matchesChild {
                    consider(tier: 1, kind: .subtype, flexible: true)
                    continue
                }
            }

            // Tier 2: safe core containment within the SAME culinary form (e.g. 去皮去骨鸡腿肉 -> 鸡腿)
            if entry.form == alt.form {
                let minLen = min(entry.core.count, alt.core.count)
                if minLen >= 2 && (entry.core.contains(alt.core) || alt.core.contains(entry.core)) {
                    consider(tier: 2, kind: .substitute, flexible: true)
                    continue
                }
            }

            // Tier 3: same fine-grained culinary group within the SAME culinary form (e.g. 牛上脑 -> 牛里脊, 打抛叶 -> 罗勒)
            if entry.form == alt.form && alt.mask.intersects(entry.groupMask) {
                consider(tier: 3, kind: .substitute, flexible: true)
                continue
            }

            // Tier 3.5 (represented as tier 4): wholeRaw <-> stewCut in same protein family (e.g. 牛肉 -> 牛腩 / 牛腱)
            if let qFam = alt.family, let iFam = entry.family, qFam == iFam {
                if (alt.form == .wholeRaw && entry.form == .stewCut)
                    || (alt.form == .stewCut && entry.form == .wholeRaw) {
                    consider(tier: 4, kind: .substitute, flexible: true)
                    continue
                }
                // Tier 5: wholeRaw <-> minced fallback (e.g. 牛肉 -> 谷饲黄牛肉馅 when no whole beef exists; 猪肉馅 -> 猪里脊)
                if (alt.form == .wholeRaw && entry.form == .minced)
                    || (alt.form == .minced && entry.form == .wholeRaw) {
                    consider(tier: 5, kind: .substitute, flexible: true)
                    continue
                }
            }

            // Tier 6: categoryTag family fallback (e.g. A2β-酪蛋白 with categoryTag = "milk" -> 牛奶)
            if entry.form == alt.form,
               let qFam = alt.family,
               let iTagFam = entry.tagFamily,
               qFam == iTagFam {
                consider(tier: 6, kind: .substitute, flexible: true)
            }
        }

        return best
    }

    static func matchesSearchQuery(
        _ query: String,
        itemName: String,
        categoryTag: String = "other"
    ) -> Bool {
        let qNorm = normalizeLiteral(query)
        guard !qNorm.isEmpty else { return true }
        let iRaw = normalizeLiteral(itemName)
        if iRaw.contains(qNorm) { return true }

        let (alts, hasMulti) = prepareQueryAlts(for: query)
        guard !alts.isEmpty else { return false }

        let iStripped = normalizeStripped(itemName)
        let iCore = canonicalCore(itemName)
        guard !iCore.isEmpty else { return false }
        let iForm = detectCulinaryForm(iStripped)
        let iMask = flexibleGroupMask(for: iCore, stripped: iStripped, form: iForm)
        let dummy = InventoryItemSnapshot(
            id: UUID(),
            name: itemName,
            brand: nil,
            itemKind: .fresh,
            categoryTag: categoryTag,
            zoneName: "",
            zoneType: .chilled,
            measureMode: .exact,
            quantity: 1,
            unit: .gram,
            fuzzyLevel: .full,
            remainingPercent: 100,
            isOpened: false,
            expiryAt: nil,
            daysRemaining: nil,
            urgency: .fresh,
            nutrition: .zero,
            nutritionBasis: .per100g
        )
        let entry = PreparedInventoryItem(
            item: dummy,
            rawNormalized: iRaw,
            strippedNormalized: iStripped,
            core: iCore,
            form: iForm,
            groupMask: iMask,
            family: inferFamily(from: iMask),
            tagFamily: categoryTagFamily(for: categoryTag)
        )
        let aliasRules = ActiveIngredientAliasRegistry.compiledSnapshot()
        return scoreEntry(entry, against: alts, hasMultipleAlts: hasMulti, aliasRules: aliasRules) != nil
    }

    static func match(
        recipes: [RecipeSnapshot],
        inventory: [InventoryItemSnapshot],
        ownedCookwareCodes: Set<String>,
        filter: RecommendationFilter,
        randomSeed: UInt64? = nil
    ) -> [RecipeMatchResult] {
        let availableItems = inventory.filter(\.isAvailableForCooking)
        let prepared = prepareInventory(availableItems)

        var candidates: [RecipeMatchResult] = []
        candidates.reserveCapacity(recipes.count)
        for recipe in recipes {
            let missingCookware = recipe.requiredCookwareCodes.filter { !ownedCookwareCodes.contains($0) }
            if filter.restrictToOwnedCookware && !ownedCookwareCodes.isEmpty && !missingCookware.isEmpty {
                continue
            }
            if let pinned = filter.pinnedCookwareCode, !pinned.isEmpty {
                if !recipe.requiredCookwareCodes.contains(pinned) {
                    continue
                }
            }
            if filter.maxPrepMinutes != .unlimited && recipe.prepMinutes > filter.maxPrepMinutes.rawValue {
                continue
            }
            if filter.flavor != .any && !recipe.flavorTags.contains(filter.flavor.rawValue) {
                continue
            }
            if let goal = filter.goal, !recipe.goalTags.contains(goal.title) {
                continue
            }
            switch filter.mealStyle {
            case .any:
                break
            case .cooking:
                if recipe.includesInstantFood { continue }
            case .instantCombo:
                if !recipe.includesInstantFood { continue }
            case .riceCooker:
                if !recipe.requiredCookwareCodes.contains("rice_cooker") { continue }
            case .noCook:
                if !recipe.requiredCookwareCodes.contains("no_cook") && !recipe.requiredCookwareCodes.contains("microwave") {
                    continue
                }
            }
            if let maxKcal = filter.maxKcalPerServing, recipe.perServingNutrition.kcal > maxKcal + 80 {
                continue
            }

            candidates.append(evaluate(recipe: recipe, prepared: prepared, missingCookware: missingCookware))
        }

        if filter.strategy == .randomNoInventory {
            if let seed = randomSeed {
                var generator = SplitMix64(state: seed)
                return candidates.shuffled(using: &generator)
            }
            return candidates.shuffled()
        }

        return candidates.sorted { lhs, rhs in
            if filter.strategy == .expiringFirst {
                if lhs.expiringMatchedNames.count != rhs.expiringMatchedNames.count {
                    return lhs.expiringMatchedNames.count > rhs.expiringMatchedNames.count
                }
            }
            if abs(lhs.score - rhs.score) > 0.001 {
                return lhs.score > rhs.score
            }
            return lhs.recipe.prepMinutes < rhs.recipe.prepMinutes
        }
    }

    static func evaluate(
        recipe: RecipeSnapshot,
        availableItems: [InventoryItemSnapshot],
        missingCookware: [String] = []
    ) -> RecipeMatchResult {
        evaluate(recipe: recipe, prepared: prepareInventory(availableItems), missingCookware: missingCookware)
    }

    static func evaluate(
        recipe: RecipeSnapshot,
        prepared: PreparedInventory,
        missingCookware: [String] = []
    ) -> RecipeMatchResult {
        let candidateMains = recipe.ingredients.filter {
            !$0.isPantrySeasoning && !$0.isOptional && !isAlwaysAvailableBasic($0.name)
        }
        var countedMainsCount = 0
        var matched: [String] = []
        var expiringMatched: [String] = []
        var missing: [String] = []
        var weightedMatched = 0.0
        var urgencyBoost = 0.0

        for ingredient in candidateMains {
            if let hit = bestMatch(for: ingredient.name, in: prepared) {
                countedMainsCount += 1
                matched.append(ingredient.name)
                switch hit.matchKind {
                case .exact: weightedMatched += 1.0
                case .subtype: weightedMatched += 0.98
                case .substitute: weightedMatched += 0.85
                }
                if hit.item.urgency == .urgent {
                    expiringMatched.append(hit.item.name)
                    urgencyBoost += 0.6
                } else if hit.item.urgency == .soon {
                    expiringMatched.append(hit.item.name)
                    urgencyBoost += 0.35
                }
            } else if hasAlwaysAvailableFallback(ingredient.name) {
                continue
            } else {
                countedMainsCount += 1
                missing.append(ingredient.name)
            }
        }

        let ratio: Double = countedMainsCount == 0 ? 1.0 : Double(matched.count) / Double(countedMainsCount)
        let weightedRatio: Double = countedMainsCount == 0 ? 1.0 : weightedMatched / Double(countedMainsCount)
        let score = 0.7 * weightedRatio + 0.3 * min(1.0, urgencyBoost)

        let reason: String
        if let custom = recipe.matchReason, !custom.isEmpty {
            reason = custom
        } else if !expiringMatched.isEmpty {
            let unique = Array(Set(expiringMatched)).prefix(2).joined(separator: "、")
            reason = "优先消耗临期 \(unique)，主料匹配 \(Int((ratio * 100).rounded()))%"
        } else if !matched.isEmpty {
            reason = "主料命中 \(matched.count)/\(countedMainsCount) 项，耗时 \(recipe.prepMinutes) 分钟"
        } else {
            reason = "耗时 \(recipe.prepMinutes) 分钟"
        }

        return RecipeMatchResult(
            recipe: recipe,
            score: score,
            mainMatchRatio: ratio,
            matchedNames: matched,
            expiringMatchedNames: Array(Set(expiringMatched)),
            missingNames: missing,
            missingCookwareCodes: missingCookware,
            reasonText: reason
        )
    }

    static func ingredientMatchState(
        ingredient: RecipeIngredient,
        inventory: [InventoryItemSnapshot]
    ) -> IngredientStockMatchState {
        if isAlwaysAvailableBasic(ingredient.name) {
            return .alwaysAvailable
        }
        let available = inventory.filter(\.isAvailableForCooking)
        guard let hit = bestMatch(for: ingredient.name, in: available) else {
            return hasAlwaysAvailableFallback(ingredient.name) ? .alwaysAvailable : .missing
        }
        let item = hit.item
        if hit.matchKind == .substitute {
            return .substitute(itemName: item.name, daysLeft: item.daysRemaining)
        }
        if item.measureMode == .fuzzyLevel && item.fuzzyLevel == .low {
            return .lowStock(itemName: item.name)
        }
        if item.measureMode == .percentage && item.remainingPercent <= 20 {
            return .lowStock(itemName: item.name)
        }
        if hit.matchKind == .subtype {
            return .subtypeMatch(itemName: item.name, daysLeft: item.daysRemaining)
        }
        if let days = item.daysRemaining, days <= 3 {
            return .expiringSoon(itemName: item.name, daysLeft: days)
        }
        return .abundant(itemName: item.name)
    }

    static func buildDeductionCandidates(
        recipe: RecipeSnapshot,
        servings: Int,
        inventory: [InventoryItemSnapshot]
    ) -> [DeductionCandidate] {
        buildDeductionCandidates(
            recipe: recipe,
            servings: Double(max(1, servings)),
            inventory: inventory
        )
    }

    static func buildDeductionCandidates(
        recipe: RecipeSnapshot,
        servings: Double,
        inventory: [InventoryItemSnapshot],
        skipSubstitutes: Bool = false
    ) -> [DeductionCandidate] {
        let available = inventory.filter(\.isAvailableForCooking)
        let prepared = prepareInventory(available)
        let scale = max(0.25, servings) / Double(max(1, recipe.baseServings))

        var remainingByItemId: [UUID: Double] = [:]
        for item in available where item.measureMode == .exact {
            remainingByItemId[item.id] = max(0, item.quantity)
        }

        var indexByItemId: [UUID: Int] = [:]
        var results: [DeductionCandidate] = []

        for ingredient in recipe.ingredients {
            if isAlwaysAvailableBasic(ingredient.name) { continue }
            let group = allMatchingItems(for: [ingredient.name], in: prepared)
            guard !group.items.isEmpty else { continue }

            let isFlexible = group.isFlexible
            let isSubstitute = group.matchKind == .substitute
            if skipSubstitutes && isSubstitute { continue }
            let scaledAmount = max(0, ingredient.amount * scale)
            let amountText = ingredient.formattedAmount(scale: scale)

            let compatibleExactItems = group.items.filter { item in
                item.measureMode == .exact
                    && convertFlexibleAmount(amount: scaledAmount, rawUnit: ingredient.unit, to: item.unit) != nil
            }

            if !compatibleExactItems.isEmpty && scaledAmount > 0.001 {
                var remainingRecipeAmount = scaledAmount
                for item in compatibleExactItems {
                    guard remainingRecipeAmount > 0.001 else { break }
                    let availQty = remainingByItemId[item.id] ?? 0
                    guard availQty > 0.001 else { continue }
                    guard let neededInItemUnit = convertFlexibleAmount(
                        amount: remainingRecipeAmount,
                        rawUnit: ingredient.unit,
                        to: item.unit
                    ), neededInItemUnit > 0 else { continue }

                    let roundedNeed = (neededInItemUnit * 10).rounded() / 10
                    let take = min(availQty, max(0, roundedNeed))
                    guard take > 0.001 else { continue }

                    remainingByItemId[item.id] = max(0, ((availQty - take) * 10).rounded() / 10)
                    let fraction = min(1.0, take / neededInItemUnit)
                    remainingRecipeAmount = max(0, remainingRecipeAmount * (1.0 - fraction))

                    if let existingIdx = indexByItemId[item.id] {
                        let merged = min(
                            results[existingIdx].currentQuantity,
                            ((results[existingIdx].suggestedDeduction + take) * 10).rounded() / 10
                        )
                        results[existingIdx].suggestedDeduction = merged
                        if !results[existingIdx].ingredientName.contains(ingredient.name) {
                            results[existingIdx].ingredientName += "、\(ingredient.name)"
                        }
                        if !amountText.isEmpty && !results[existingIdx].recipeAmountText.isEmpty {
                            results[existingIdx].recipeAmountText += " + \(amountText)"
                        }
                        results[existingIdx].isSelected = results[existingIdx].isSelected || (!isSubstitute && merged > 0)
                    } else {
                        indexByItemId[item.id] = results.count
                        results.append(
                            DeductionCandidate(
                                itemId: item.id,
                                itemName: item.name,
                                ingredientName: ingredient.name,
                                isFlexibleMatch: isFlexible,
                                isSubstituteMatch: isSubstitute,
                                isUnitMismatch: false,
                                recipeAmountText: amountText,
                                measureMode: .exact,
                                currentQuantity: item.quantity,
                                unit: item.unit,
                                suggestedDeduction: take,
                                currentFuzzyLevel: item.fuzzyLevel,
                                targetFuzzyLevel: item.fuzzyLevel,
                                currentPercent: item.remainingPercent,
                                targetPercent: item.remainingPercent,
                                isSelected: !isSubstitute || !ingredient.isPantrySeasoning
                            )
                        )
                    }
                }
                continue
            }

            let anchor = group.items[0]
            guard indexByItemId[anchor.id] == nil else { continue }
            indexByItemId[anchor.id] = results.count

            if anchor.measureMode == .exact {
                results.append(
                    DeductionCandidate(
                        itemId: anchor.id,
                        itemName: anchor.name,
                        ingredientName: ingredient.name,
                        isFlexibleMatch: isFlexible,
                        isSubstituteMatch: isSubstitute,
                        isUnitMismatch: true,
                        recipeAmountText: amountText,
                        measureMode: .exact,
                        currentQuantity: anchor.quantity,
                        unit: anchor.unit,
                        suggestedDeduction: 0,
                        currentFuzzyLevel: anchor.fuzzyLevel,
                        targetFuzzyLevel: anchor.fuzzyLevel,
                        currentPercent: anchor.remainingPercent,
                        targetPercent: anchor.remainingPercent,
                        isSelected: false
                    )
                )
            } else {
                let targetFuzzy: FuzzyRemainingLevel = ingredient.isPantrySeasoning
                    ? anchor.fuzzyLevel
                    : anchor.fuzzyLevel.steppedDown
                let targetPercent = ingredient.isPantrySeasoning
                    ? max(0, anchor.remainingPercent - 5)
                    : max(0, anchor.remainingPercent - 20)

                results.append(
                    DeductionCandidate(
                        itemId: anchor.id,
                        itemName: anchor.name,
                        ingredientName: ingredient.name,
                        isFlexibleMatch: isFlexible,
                        isSubstituteMatch: isSubstitute,
                        isUnitMismatch: false,
                        recipeAmountText: amountText,
                        measureMode: anchor.measureMode,
                        currentQuantity: anchor.quantity,
                        unit: anchor.unit,
                        suggestedDeduction: 0,
                        currentFuzzyLevel: anchor.fuzzyLevel,
                        targetFuzzyLevel: targetFuzzy,
                        currentPercent: anchor.remainingPercent,
                        targetPercent: targetPercent,
                        isSelected: !ingredient.isPantrySeasoning
                    )
                )
            }
        }
        return results
    }

    /// Silent plan auto-deduction only touches exact, unit-convertible exact/subtype matches.
    /// Substitutes, unit mismatches, and fuzzy/percentage condiments remain manual via the adjust sheet.
    static func buildSilentDeductionPlan(
        recipe: RecipeSnapshot,
        servings: Double,
        inventory: [InventoryItemSnapshot]
    ) -> SilentDeductionPlan {
        let all = buildDeductionCandidates(
            recipe: recipe,
            servings: servings,
            inventory: inventory,
            skipSubstitutes: false
        )
        let exactAndSubtype = buildDeductionCandidates(
            recipe: recipe,
            servings: servings,
            inventory: inventory,
            skipSubstitutes: true
        )
        var auto: [DeductionCandidate] = []
        var autoById: [UUID: Double] = [:]
        for var candidate in exactAndSubtype {
            if candidate.measureMode == .exact
                && !candidate.isUnitMismatch
                && !candidate.isSubstituteMatch
                && candidate.suggestedDeduction > 0.001 {
                candidate.isSelected = true
                auto.append(candidate)
                autoById[candidate.itemId] = candidate.suggestedDeduction
            }
        }
        var skipped = 0
        for candidate in all {
            if let autoAmt = autoById[candidate.itemId] {
                if candidate.suggestedDeduction > autoAmt + 0.001 {
                    skipped += 1
                }
            } else {
                skipped += 1
            }
        }
        return SilentDeductionPlan(
            allCandidates: all,
            autoCandidates: auto,
            skippedManualCount: skipped
        )
    }

    static func bestMatchingInventoryItem(
        for ingredientName: String,
        in items: [InventoryItemSnapshot]
    ) -> InventoryItemSnapshot? {
        bestMatch(for: ingredientName, in: items)?.item
    }

    static func bestMatch(
        for ingredientName: String,
        in items: [InventoryItemSnapshot]
    ) -> InventoryMatchHit? {
        guard !items.isEmpty else { return nil }
        return bestMatch(for: ingredientName, in: prepareInventory(items))
    }

    static func bestMatch(
        for ingredientName: String,
        in prepared: PreparedInventory
    ) -> InventoryMatchHit? {
        guard !prepared.entries.isEmpty else { return nil }
        let (preparedAlts, hasMultipleAlts) = prepareQueryAlts(for: ingredientName)
        guard !preparedAlts.isEmpty else { return nil }
        let aliasRules = ActiveIngredientAliasRegistry.compiledSnapshot()

        var best: (item: InventoryItemSnapshot, tier: Int, matchKind: InventoryMatchKind, isFlexible: Bool)? = nil

        for entry in prepared.entries {
            guard let scored = scoreEntry(
                entry,
                against: preparedAlts,
                hasMultipleAlts: hasMultipleAlts,
                aliasRules: aliasRules
            ) else { continue }

            if let current = best {
                let isBetter: Bool
                if scored.tier != current.tier {
                    isBetter = scored.tier < current.tier
                } else if entry.item.urgency != current.item.urgency {
                    isBetter = entry.item.urgency < current.item.urgency
                } else {
                    isBetter = (entry.item.expiryAt ?? .distantFuture) < (current.item.expiryAt ?? .distantFuture)
                }
                if isBetter {
                    best = (entry.item, scored.tier, scored.matchKind, scored.isFlexible)
                }
            } else {
                best = (entry.item, scored.tier, scored.matchKind, scored.isFlexible)
            }
        }

        return best.map {
            InventoryMatchHit(item: $0.item, isFlexible: $0.isFlexible, matchKind: $0.matchKind)
        }
    }

    /// Collects all compatible inventory batches for a query set at its best tier.
    /// Generic parent requests (e.g. 牛肉) aggregate both exact (牛肉) and same-form subtype cuts (牛里脊 + 牛上脑)
    /// while excluding lower-tier cross-form fallbacks (e.g. 牛肉馅) whenever whole cuts exist.
    static func allMatchingItems(
        for queryNames: [String],
        in prepared: PreparedInventory
    ) -> InventoryMatchGroup {
        guard !prepared.entries.isEmpty, !queryNames.isEmpty else { return .empty }
        let aliasRules = ActiveIngredientAliasRegistry.compiledSnapshot()

        var querySets: [(alts: [PreparedQueryAlt], hasMultiple: Bool)] = []
        var isGenericParentQuery = false
        for query in queryNames {
            let q = prepareQueryAlts(for: query)
            if !q.alts.isEmpty {
                if q.alts.contains(where: { $0.directChildren != nil }) {
                    isGenericParentQuery = true
                }
                querySets.append(q)
            }
        }
        guard !querySets.isEmpty else { return .empty }

        var scoredEntries: [(entry: PreparedInventoryItem, tier: Int, kind: InventoryMatchKind)] = []
        var minTier = Int.max

        for entry in prepared.entries {
            var bestForEntry: (tier: Int, kind: InventoryMatchKind)? = nil
            for q in querySets {
                if let res = scoreEntry(entry, against: q.alts, hasMultipleAlts: q.hasMultiple, aliasRules: aliasRules) {
                    if let cur = bestForEntry {
                        if res.tier < cur.tier {
                            bestForEntry = (res.tier, res.matchKind)
                        }
                    } else {
                        bestForEntry = (res.tier, res.matchKind)
                    }
                }
            }
            if let chosen = bestForEntry {
                if chosen.tier < minTier {
                    minTier = chosen.tier
                }
                scoredEntries.append((entry, chosen.tier, chosen.kind))
            }
        }

        guard !scoredEntries.isEmpty else { return .empty }

        let sorted = scoredEntries.sorted { lhs, rhs in
            if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
            if lhs.entry.item.urgency != rhs.entry.item.urgency {
                return lhs.entry.item.urgency < rhs.entry.item.urgency
            }
            return (lhs.entry.item.expiryAt ?? .distantFuture) < (rhs.entry.item.expiryAt ?? .distantFuture)
        }

        if minTier <= 1 {
            let maxIncludedTier = isGenericParentQuery ? 1 : minTier
            let kept = sorted.filter { $0.tier <= maxIncludedTier }
            let hasSubtype = kept.contains { $0.kind == .subtype }
            let hasExact = kept.contains { $0.kind == .exact }
            let resolvedKind: InventoryMatchKind = hasSubtype ? .subtype : (hasExact ? .exact : kept[0].kind)
            return InventoryMatchGroup(
                items: kept.map(\.entry.item),
                matchKind: resolvedKind,
                tier: minTier
            )
        }

        // For substitute tiers (>= 2), gather all batches matching the anchor substitute's canonical core
        let anchor = sorted[0]
        let anchorCore = anchor.entry.core
        var collected: [InventoryItemSnapshot] = []
        var seen = Set<UUID>()
        for row in sorted where row.entry.core == anchorCore {
            if seen.insert(row.entry.item.id).inserted {
                collected.append(row.entry.item)
            }
        }
        if collected.isEmpty {
            collected = [anchor.entry.item]
        }
        return InventoryMatchGroup(
            items: collected,
            matchKind: .substitute,
            tier: anchor.tier
        )
    }

    static func convertAmountIfCompatible(
        amount: Double,
        from source: MeasurementUnit,
        to target: MeasurementUnit
    ) -> Double? {
        if source == target { return amount }
        switch (source, target) {
        case (.gram, .kilogram): return amount / 1000.0
        case (.kilogram, .gram): return amount * 1000.0
        case (.milliliter, .liter): return amount / 1000.0
        case (.liter, .milliliter): return amount * 1000.0
        default: return nil
        }
    }

    static func convertFlexibleAmount(
        amount: Double,
        rawUnit: String,
        to target: MeasurementUnit
    ) -> Double? {
        let u = rawUnit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard amount > 0, !u.isEmpty, u != "适量" else { return nil }
        switch u {
        case "g", "克", "gram", "grams":
            return convertAmountIfCompatible(amount: amount, from: .gram, to: target)
        case "kg", "千克", "公斤", "kilogram":
            return convertAmountIfCompatible(amount: amount, from: .kilogram, to: target)
        case "斤":
            return convertAmountIfCompatible(amount: amount * 500.0, from: .gram, to: target)
        case "两":
            return convertAmountIfCompatible(amount: amount * 50.0, from: .gram, to: target)
        case "ml", "毫升", "milliliter":
            return convertAmountIfCompatible(amount: amount, from: .milliliter, to: target)
        case "l", "升", "liter":
            return convertAmountIfCompatible(amount: amount, from: .liter, to: target)
        case "个", "枚", "只", "颗", "piece":
            return target == .piece ? amount : nil
        case "袋", "包", "pack":
            return target == .pack ? amount : nil
        case "瓶", "bottle":
            return target == .bottle ? amount : nil
        case "份", "serving":
            return target == .serving ? amount : nil
        default:
            return nil
        }
    }

    static func convertAmount(
        amount: Double,
        from source: MeasurementUnit,
        to target: MeasurementUnit
    ) -> Double {
        convertAmountIfCompatible(amount: amount, from: source, to: target) ?? amount
    }
}

private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}
