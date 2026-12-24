# 五子棋（Gomoku）

iOS 原生五子棋，支持**蓝牙点对点对战**（无需外网、无需配对）与**三档单机 AI**。

## 功能

- **蓝牙对战**：基于 MultipeerConnectivity，两台 iPhone/iPad 靠近直连，不经过互联网和路由器；主机执黑先手，客户端执白后手
- **单机 AI**：简单 / 中等 / 困难三档，可选执黑（先手）或执白（后手）
  - 简单：能赢就赢、必堵就堵，其余随机
  - 中等：攻防评分 + 中心权重
  - 困难：启发式评分 + 一层对手反击预判 + 双威胁识别
- **对局操作**：落子、悔棋（蓝牙需对方同意）、认输、再来一局、断线提示
- **棋盘**：15×15 休闲规则（无禁手、连五即胜），程序化木纹 + 黑白棋子，最后一手标记、胜利连线高亮

## 构建

需要 Xcode 与 XcodeGen：

```bash
xcodegen generate
xcode open Gomoku.xcodeproj
```

CI（GitHub Actions）会自动跑单元测试并产出未签名 IPA。

## 权限

- `NSLocalNetworkUsageDescription`：附近设备发现与直连
- `NSBluetoothAlwaysUsageDescription` / `NSBluetoothPeripheralUsageDescription`：蓝牙直连
