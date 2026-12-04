# Flutter 麻将客户端 v3.3.0

支持 **联机**（对接 [Simple-Mahjong-Server](https://github.com/fix221/Simple-Mahjong-Server) Go WebSocket，含服务端机器人）与 **离线单机人机**。
各版本变更记录见 [CHANGELOG.md](CHANGELOG.md)。

> 联机机器人、贵阳捉鸡 / 广东大和、补杠收分与川麻结算修复需要配套的服务端版本，请使用最新版 [Simple-Mahjong-Server](https://github.com/fix221/Simple-Mahjong-Server)。

## 玩法

| 玩法 | 牌张 | 说明 |
| --- | --- | --- |
| 推倒胡 | 136 | 自摸 / 抢杠；七对、十三不靠 ×2，清一色 ×6（牌尾封 6 张）|
| 川麻换三张 | 108 | 换三张、定缺、血战到底 |
| 贵阳捉鸡 | 108 | 3 番起胡、翻鸡计鸡分 |
| 广东大和 | 136 | 不可吃、纯大牌型（碰碰胡/混清一色/三元/四喜/字一色/七对/十三么），3 番起胡 |

- 联机：创建/加入房间、断线重连、登录注册。
- 联机房间支持四种玩法，房主可在创建时选择 **0–3 个机器人**（简单/普通/困难），也可在房间内随时添加或移除机器人；机器人由服务端驱动，自动完成换三张、定缺、出牌、碰、杠、胡、过。
- 离线：1 名玩家 + 3 名机器人，牌局逻辑在本地 Dart 引擎运行，无需联网。机器人支持简单/普通/困难（困难为向听数 + 牌效计算）。

## 运行

需要 Flutter 3.24 或更高版本（开发机使用 stable 频道），联机功能还需要 Go 1.22+ 运行服务端。

```bash
flutter pub get
flutter run -d windows    # Windows 桌面
flutter run -d macos      # macOS 桌面（需要 Xcode 与 CocoaPods）
flutter run -d chrome     # 网页
flutter run               # 手机/模拟器
```

同时连接了多个设备时，`flutter run` 会要求用 `-d <设备 ID>` 指定目标。

macOS 桌面端构建前请确认：

```bash
xcode-select -p                 # 应指向 Xcode.app/Contents/Developer
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch
brew install cocoapods          # 或 sudo gem install cocoapods
```

若 Xcode 不在 `/Applications`，把上面路径换成实际位置即可。

### 联机

1. 启动 [服务端](https://github.com/fix221/Simple-Mahjong-Server)（默认端口 `8081`）：
   ```bash
   git clone https://github.com/fix221/Simple-Mahjong-Server.git
   cd Simple-Mahjong-Server && go run .
   ```
2. 客户端连接页填写 WebSocket 地址，如 `ws://192.168.x.x:8081/ws`。
3. 大厅选择玩法（推倒胡 / 川麻 / 捉鸡 / 广东），设置机器人数量与难度后创建房间；
   房主也可以在房间内继续添加或移除机器人，至少 2 人即可开局。

### 单机

离线人机无需服务端，在连接页下方直接选择玩法与难度即可开始，机器人完全由本地 Dart 引擎驱动。

## 打包

```bash
flutter build apk        # Android
flutter build appbundle  # Android (Play)
flutter build ios        # 需要 macOS + Xcode
flutter build windows    # Windows 可执行文件
flutter build macos      # macOS 应用
```

Windows 安装包（EXE，Inno Setup）：

```powershell
# 依赖 Inno Setup 6：choco install innosetup -y
powershell -ExecutionPolicy Bypass -File windows\installer\build_exe.ps1
# 产物:
#   build\windows\installer\mahjong_client-<版本>-setup.exe           安装版
#   build\windows\installer\mahjong_client-<版本>-windows-x64.zip     便携版（解压即用）
```

macOS 打包：`flutter build macos --release` 后，把 `build/macos/Build/Products/Release/mahjong_client.app` 打成 `.dmg`（CI 已自动完成）。产物为 ad-hoc 签名、未公证；首次打开若被 Gatekeeper 拦截，右键 →「打开」，或执行 `xattr -dr com.apple.quarantine /Applications/mahjong_client.app`。

Android / Windows / macOS / iOS 均由仓库内的 GitHub Actions 工作流（`.github/workflows/build.yml`）自动构建：Windows 产出安装版 EXE 与便携版 ZIP，macOS 产出 DMG，iOS 默认产出未签名 `.ipa`（配置签名 secrets 后可上传 TestFlight）。

## 测试

```bash
flutter analyze
flutter test
```

包含引擎单元测试、房间消息解析测试与「机器人自动对局」端到端测试（四种玩法各多局，验证状态机可正常结束）。

## 相关项目

- [麻将服务端](https://github.com/fix221/Simple-Mahjong-Server)：Go + WebSocket，支持四种玩法与服务端机器人。
- [客户端版本日志](CHANGELOG.md)
