import Foundation

/// 24 点计算规则：整数模式只允许整数运算，分数模式允许分数中间结果
enum TwentyFourCalcMode: String, Codable, Hashable {
    case integer
    case fraction

    var displayName: String {
        switch self {
        case .integer: return "整数"
        case .fraction: return "分数"
        }
    }

    /// 对局内显示的规则说明
    var ruleHint: String {
        switch self {
        case .integer: return "四个数字各用一次 · 只能用整数，÷ 必须整除"
        case .fraction: return "四个数字各用一次 · 支持分数与括号"
        }
    }

    /// 是否允许非整数的中间结果
    var allowsFractions: Bool { self == .fraction }
}

/// 24 点题目：4 个 1~10 的数字，保证有解
struct TwentyFourPuzzle: Codable, Equatable {
    let numbers: [Int]
}

/// 算式记号（UI 拼算式与内部求值共用）
enum TwentyFourToken: Equatable {
    case number(Int)
    case op(Character)   // + - * /
    case open
    case close

    var display: String {
        switch self {
        case .number(let n): return "\(n)"
        case .op(let c):
            switch c {
            case "*": return "×"
            case "/": return "÷"
            default: return String(c)
            }
        case .open: return "("
        case .close: return ")"
        }
    }
}

/// 精确分数（支持 8 ÷ (3 − 8 ÷ 3) = 24 这类分数解，避免浮点误差）
struct TwentyFourRational: Equatable {
    let num: Int
    let den: Int

    init(_ n: Int, _ d: Int = 1) {
        precondition(d != 0, "分母不能为 0")
        let sign = d < 0 ? -1 : 1
        let nn = n * sign
        let dd = d * sign
        let g = Self.gcd(abs(nn), dd)
        num = nn / g
        den = dd / g
    }

    private init(rawNum: Int, rawDen: Int) {
        precondition(rawDen != 0)
        let sign = rawDen < 0 ? -1 : 1
        let nn = rawNum * sign
        let dd = rawDen * sign
        let g = Self.gcd(abs(nn), dd)
        num = nn / g
        den = dd / g
    }

    static func gcd(_ a: Int, _ b: Int) -> Int {
        var x = a, y = b
        while y != 0 {
            let t = x % y
            x = y
            y = t
        }
        return max(x, 1)
    }

    static func + (l: TwentyFourRational, r: TwentyFourRational) -> TwentyFourRational {
        TwentyFourRational(rawNum: l.num * r.den + r.num * l.den, rawDen: l.den * r.den)
    }

    static func - (l: TwentyFourRational, r: TwentyFourRational) -> TwentyFourRational {
        TwentyFourRational(rawNum: l.num * r.den - r.num * l.den, rawDen: l.den * r.den)
    }

    static func * (l: TwentyFourRational, r: TwentyFourRational) -> TwentyFourRational {
        TwentyFourRational(rawNum: l.num * r.num, rawDen: l.den * r.den)
    }

    static func / (l: TwentyFourRational, r: TwentyFourRational) -> TwentyFourRational? {
        guard r.num != 0 else { return nil }
        return TwentyFourRational(rawNum: l.num * r.den, rawDen: l.den * r.num)
    }

    var isTwentyFour: Bool { num == 24 && den == 1 }

    /// 界面展示：整数直接显示，分数显示为「分子/分母」
    var displayText: String {
        den == 1 ? "\(num)" : "\(num)/\(den)"
    }
}

/// 求值错误：区分算式不完整、除以 0 与整数模式下的非整数结果
enum TwentyFourEvalError: Error, Equatable {
    case syntax
    case divisionByZero
    case notInteger
}

/// 算式求值：递归下降解析，支持 + - × ÷ 与括号、标准优先级
enum TwentyFourExpression {
    static func evaluate(_ tokens: [TwentyFourToken], allowFractions: Bool) throws -> TwentyFourRational {
        var parser = Parser(tokens: tokens, allowFractions: allowFractions)
        let value = try parser.parseExpression()
        guard parser.isAtEnd else { throw TwentyFourEvalError.syntax }
        return value
    }

    private struct Parser {
        let tokens: [TwentyFourToken]
        let allowFractions: Bool
        var pos = 0

        var isAtEnd: Bool { pos >= tokens.count }

        private func peek() -> TwentyFourToken? {
            isAtEnd ? nil : tokens[pos]
        }

        mutating func parseExpression() throws -> TwentyFourRational {
            var value = try parseTerm()
            while let tok = peek(), case .op(let c) = tok, c == "+" || c == "-" {
                pos += 1
                let rhs = try parseTerm()
                value = c == "+" ? (value + rhs) : (value - rhs)
            }
            return value
        }

        private mutating func parseTerm() throws -> TwentyFourRational {
            var value = try parseFactor()
            while let tok = peek(), case .op(let c) = tok, c == "*" || c == "/" {
                pos += 1
                let rhs = try parseFactor()
                if c == "*" {
                    value = value * rhs
                } else {
                    guard rhs.num != 0 else { throw TwentyFourEvalError.divisionByZero }
                    guard let q = value / rhs else { throw TwentyFourEvalError.divisionByZero }
                    if !allowFractions && q.den != 1 {
                        throw TwentyFourEvalError.notInteger
                    }
                    value = q
                }
            }
            return value
        }

        private mutating func parseFactor() throws -> TwentyFourRational {
            guard let tok = peek() else { throw TwentyFourEvalError.syntax }
            switch tok {
            case .number(let n):
                pos += 1
                return TwentyFourRational(n)
            case .open:
                pos += 1
                let v = try parseExpression()
                guard let next = peek(), next == .close else { throw TwentyFourEvalError.syntax }
                pos += 1
                return v
            default:
                throw TwentyFourEvalError.syntax
            }
        }
    }
}

enum TwentyFourCheck: Equatable {
    case correct
    case notUsingNumbers
    case invalidExpression
    case notInteger
    case notTwentyFour
}

enum TwentyFourValidator {
    static func check(tokens: [TwentyFourToken], puzzle: TwentyFourPuzzle,
                      calcMode: TwentyFourCalcMode) -> TwentyFourCheck {
        let used = tokens.compactMap { tok -> Int? in
            if case .number(let n) = tok { return n }
            return nil
        }.sorted()
        guard used == puzzle.numbers.sorted() else { return .notUsingNumbers }
        do {
            let value = try TwentyFourExpression.evaluate(tokens, allowFractions: calcMode.allowsFractions)
            return value.isTwentyFour ? .correct : .notTwentyFour
        } catch let error as TwentyFourEvalError {
            switch error {
            case .notInteger: return .notInteger
            default: return .invalidExpression
            }
        } catch {
            return .invalidExpression
        }
    }
}

/// 分部计算的一张卡片：初始为单个数字，合并后变成中间结果
struct TwentyFourTerm: Equatable, Identifiable {
    let id: UUID
    let value: TwentyFourRational
    /// 卡片上显示的子算式（初始即数字本身）
    let expression: String
    /// 由几个原始数字合并而来（初始为 1）
    let leafCount: Int

    var isComposite: Bool { leafCount > 1 }
    var displayValue: String { value.displayText }

    init(id: UUID = UUID(), value: TwentyFourRational, expression: String, leafCount: Int) {
        self.id = id
        self.value = value
        self.expression = expression
        self.leafCount = leafCount
    }
}

/// 分部计算的错误类型
enum TwentyFourStepError: Error, Equatable {
    case divisionByZero
    case notInteger
    case invalidOperator
}

/// 分部计算引擎：选择两张卡片和一个运算符，合并成一张结果卡片
enum TwentyFourStepEngine {
    static func initialTerms(for numbers: [Int]) -> [TwentyFourTerm] {
        numbers.map { TwentyFourTerm(value: TwentyFourRational($0), expression: "\($0)", leafCount: 1) }
    }

    static func symbol(for op: Character) -> String {
        switch op {
        case "*": return "×"
        case "/": return "÷"
        default: return String(op)
        }
    }

    static func merge(_ a: TwentyFourTerm, _ b: TwentyFourTerm, op: Character,
                      calcMode: TwentyFourCalcMode) throws -> TwentyFourTerm {
        let value: TwentyFourRational
        switch op {
        case "+":
            value = a.value + b.value
        case "-":
            value = a.value - b.value
        case "*":
            value = a.value * b.value
        case "/":
            guard b.value.num != 0, let q = a.value / b.value else {
                throw TwentyFourStepError.divisionByZero
            }
            if !calcMode.allowsFractions && q.den != 1 {
                throw TwentyFourStepError.notInteger
            }
            value = q
        default:
            throw TwentyFourStepError.invalidOperator
        }

        let left = a.isComposite ? "(\(a.expression))" : a.expression
        let right = b.isComposite ? "(\(b.expression))" : b.expression
        return TwentyFourTerm(value: value,
                              expression: "\(left) \(symbol(for: op)) \(right)",
                              leafCount: a.leafCount + b.leafCount)
    }

    /// 判断最终卡片是否用齐四个数字并等于 24
    static func checkFinal(terms: [TwentyFourTerm], puzzle: TwentyFourPuzzle) -> TwentyFourCheck {
        guard terms.count == 1 else { return .invalidExpression }
        guard terms[0].leafCount == puzzle.numbers.count else { return .notUsingNumbers }
        return terms[0].value.isTwentyFour ? .correct : .notTwentyFour
    }
}

/// 求解器：按规则找出一个等于 24 的算式（用于出题校验与公布答案）
enum TwentyFourSolver {
    private struct Item {
        let value: TwentyFourRational
        let text: String
    }

    static func solution(for numbers: [Int], calcMode: TwentyFourCalcMode) -> String? {
        let items = numbers.map { Item(value: TwentyFourRational($0), text: "\($0)") }
        return combine(items, allowFractions: calcMode.allowsFractions)?.text
    }

    private static func combine(_ items: [Item], allowFractions: Bool) -> Item? {
        if items.count == 1 {
            return items[0].value.isTwentyFour ? items[0] : nil
        }
        for i in 0..<items.count {
            for j in (i + 1)..<items.count {
                let a = items[i]
                let b = items[j]
                var rest: [Item] = []
                for k in 0..<items.count where k != i && k != j {
                    rest.append(items[k])
                }
                var candidates: [Item] = []
                candidates.append(Item(value: a.value + b.value, text: "(\(a.text) + \(b.text))"))
                candidates.append(Item(value: a.value * b.value, text: "(\(a.text) × \(b.text))"))
                candidates.append(Item(value: a.value - b.value, text: "(\(a.text) - \(b.text))"))
                candidates.append(Item(value: b.value - a.value, text: "(\(b.text) - \(a.text))"))
                if let d = a.value / b.value, allowFractions || d.den == 1 {
                    candidates.append(Item(value: d, text: "(\(a.text) ÷ \(b.text))"))
                }
                if let d = b.value / a.value, allowFractions || d.den == 1 {
                    candidates.append(Item(value: d, text: "(\(b.text) ÷ \(a.text))"))
                }
                for cand in candidates {
                    if let solved = combine(rest + [cand], allowFractions: allowFractions) { return solved }
                }
            }
        }
        return nil
    }
}

/// 可复现的随机数生成器：同一 seed 在两台设备上生成同一组题目
struct TwentyFourSeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: Int) {
        var s = UInt64(bitPattern: Int64(seed)) &+ 0x9E3779B97F4A7C15
        if s == 0 { s = 0x1234_5678_9ABC_DEF1 }
        state = s
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

enum TwentyFourPuzzleFactory {
    static let countPerRound = 10
    static let numberRange = 1...10

    /// 生成 10 道互不重复且按指定规则保证有解的题目（1~10）
    static func makePuzzles(seed: Int, count: Int = countPerRound,
                            calcMode: TwentyFourCalcMode) -> [TwentyFourPuzzle] {
        var rng = TwentyFourSeededRandom(seed: seed)
        var used = Set<Int>()
        var result: [TwentyFourPuzzle] = []
        var attempts = 0

        func key(_ nums: [Int]) -> Int {
            nums.sorted().reduce(0) { $0 * 11 + $1 }
        }

        while result.count < count && attempts < 6000 {
            attempts += 1
            var nums: [Int] = []
            for _ in 0..<4 {
                nums.append(Int.random(in: numberRange, using: &rng))
            }
            nums.sort()
            let k = key(nums)
            if used.contains(k) { continue }
            guard TwentyFourSolver.solution(for: nums, calcMode: calcMode) != nil else { continue }
            used.insert(k)
            result.append(TwentyFourPuzzle(numbers: nums))
        }

        // 极端情况下按固定顺序枚举补齐，保证一定有 10 题
        if result.count < count {
            outer: for a in numberRange.lowerBound...numberRange.upperBound {
                for b in a...numberRange.upperBound {
                    for c in b...numberRange.upperBound {
                        for d in c...numberRange.upperBound {
                            let nums = [a, b, c, d]
                            let k = key(nums)
                            if used.contains(k) { continue }
                            guard TwentyFourSolver.solution(for: nums, calcMode: calcMode) != nil else { continue }
                            used.insert(k)
                            result.append(TwentyFourPuzzle(numbers: nums))
                            if result.count == count { break outer }
                        }
                    }
                }
            }
        }
        return result
    }
}

// MARK: - 蓝牙 24 点协议数据

enum TwentyFourNetMode: String, Codable, Hashable {
    case race
    case buzz
}

enum TwentyFourPlayer: String, Codable, Hashable {
    case host
    case guest

    var opposite: TwentyFourPlayer {
        self == .host ? .guest : .host
    }
}

enum TwentyFourBuzzPhase: String, Codable, Equatable {
    case waiting
    case open
    case answering
    case secondChance
    case reveal
    case finished
}

/// 主机权威的对局状态，每次变更整包广播给客机
struct TwentyFourNetState: Codable, Equatable {
    var mode: TwentyFourNetMode
    var calcMode: TwentyFourCalcMode
    var seed: Int
    var questionIndex: Int
    var phase: TwentyFourBuzzPhase
    var actingPlayer: TwentyFourPlayer?
    var hostScore: Int
    var guestScore: Int
    var hostCompleted: Int
    var guestCompleted: Int
    var winner: TwentyFourPlayer?
}
