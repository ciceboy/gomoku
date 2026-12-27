import Foundation

/// 你画我猜：归一化坐标点（0~1，与画布尺寸无关）
struct DrawPoint: Codable, Equatable {
    var x: Double
    var y: Double
}

/// 一笔笔画（可分段传输：同 id 的分段在接收端合并）
struct DrawStroke: Codable, Equatable, Identifiable {
    var id: UUID
    var points: [DrawPoint]
    /// 颜色下标，见 DrawGuessPalette
    var colorIndex: Int
    /// 线宽（归一化，相对画布边长）
    var width: Double
}

struct DrawGuessEntry: Codable, Equatable, Identifiable {
    var id: UUID
    var text: String
    var correct: Bool
    var byHost: Bool
}

enum DrawGuessPhase: String, Codable {
    case waiting    // 等待对手就绪
    case drawing    // 本轮进行中
    case roundEnd   // 本轮结束，展示答案
    case finished   // 全部轮次结束
}

/// 你画我猜权威状态（主机持有并广播；笔画增量单独走 dgStroke）
struct DrawGuessState: Codable, Equatable {
    var phase: DrawGuessPhase = .waiting
    var round: Int = 1
    var totalRounds: Int = 6
    /// 本轮谁画：true 主机画，false 客机画（逐轮轮换）
    var drawerIsHost: Bool = true
    /// 本轮题目（界面上只有画的人能看到）
    var word: String = ""
    var strokes: [DrawStroke] = []
    var guesses: [DrawGuessEntry] = []
    var hostScore: Int = 0
    var guestScore: Int = 0
    var secondsLeft: Int = DrawGuessRules.roundSeconds
    /// 本轮结果说明，如「猜对了！+17 分」
    var lastResult: String?

    var isLastRound: Bool { round >= totalRounds }
}

enum DrawGuessRules {
    static let roundSeconds = 90
    /// 猜对：猜的人基础分 + 剩余时间奖励，画的人固定分
    static let guessBaseScore = 10
    static let drawerScore = 5

    static func guessScore(secondsLeft: Int) -> Int {
        guessBaseScore + max(0, secondsLeft) / 10
    }

    /// 猜测归一化：去空格与常见标点，转小写
    static func normalize(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.filter { !$0.isWhitespace && !"，。！？、,.!?·-—_".contains($0) }
        return stripped.lowercased()
    }

    static func isCorrect(guess: String, word: String) -> Bool {
        let g = normalize(guess)
        return !g.isEmpty && g == normalize(word)
    }
}

/// 画笔颜色（下标与 DrawStroke.colorIndex 对应）
enum DrawGuessPalette {
    static let colorNames = ["黑", "红", "蓝", "绿", "橙", "紫"]
    static let widths: [Double] = [0.006, 0.012, 0.022]
}

/// 词库：都是好画好猜的日常词
enum DrawGuessWordBank {
    static let words: [String] = [
        // 动物
        "猫", "狗", "大象", "长颈鹿", "企鹅", "熊猫", "兔子", "乌龟", "金鱼", "蝴蝶",
        "蜜蜂", "蜘蛛", "蛇", "老虎", "狮子", "猴子", "猪", "牛", "马", "鸡",
        "鸭子", "青蛙", "章鱼", "鲨鱼", "鲸鱼", "蜗牛", "蚂蚁", "熊", "狼", "狐狸",
        // 食物
        "苹果", "香蕉", "西瓜", "葡萄", "草莓", "菠萝", "汉堡", "披萨", "冰淇淋", "蛋糕",
        "面包", "鸡蛋", "牛奶", "咖啡", "茶杯", "筷子", "勺子", "胡萝卜", "玉米", "辣椒",
        "蘑菇", "南瓜", "柠檬", "樱桃", "桃子", "梨", "饺子", "面条", "寿司", "棒棒糖",
        // 物品
        "雨伞", "眼镜", "帽子", "鞋子", "手表", "手机", "电脑", "电视", "冰箱", "洗衣机",
        "自行车", "汽车", "飞机", "轮船", "火车", "火箭", "气球", "风筝", "吉他", "钢琴",
        "相机", "钥匙", "剪刀", "牙刷", "毛巾", "枕头", "沙发", "桌子", "椅子", "台灯",
        "书包", "铅笔", "橡皮", "尺子", "地图", "指南针", "望远镜", "放大镜", "蜡烛", "镜子",
        // 自然与建筑
        "太阳", "月亮", "星星", "云朵", "彩虹", "雪人", "圣诞树", "房子", "城堡", "桥梁",
        "灯塔", "风车", "火山", "瀑布", "沙滩", "森林", "花朵", "向日葵", "仙人掌", "竹子",
        // 动作与人物
        "游泳", "跑步", "跳舞", "唱歌", "睡觉", "刷牙", "钓鱼", "踢足球", "打篮球", "放风筝",
        "医生", "警察", "消防员", "厨师", "老师", "宇航员", "海盗", "小丑", "机器人", "超人",
    ]

    /// 抽一个本局没用过的词；词库抽完则重新开始
    static func draw(excluding used: Set<String>,
                     using rng: inout SystemRandomNumberGenerator) -> String {
        let pool = words.filter { !used.contains($0) }
        let source = pool.isEmpty ? words : pool
        return source[Int.random(in: 0..<source.count, using: &rng)]
    }
}
