# LifeLog

LifeLog 是一个本地优先的 Flutter 生活记录应用，用于管理工时、订阅/一次性支出、项目照片、凭证与统计面板。应用默认可以离线运行；配置 Supabase 后启用账号登录与云同步。

## 功能概览

- 工时记录：工作、出差、请假、休息，支持农历、节气和周/月日历视图。
- 支出管理：订阅和一次性支出，支持多币种原始金额、每日汇率人民币估算、扣费提醒、筛选、排序和拖拽排序。
- 项目资料：项目照片归档、凭证记录、报销状态和项目级汇总。
- 数据面板：工时、订阅、出差垫付、项目凭证等核心指标。
- 本地优先：无云配置时自动进入本地模式，不影响本地记录。
- 云同步：通过 Supabase publishable key 注入启用登录、同步和远端合并。
- 开发者诊断：应用内日志、启动状态、云配置状态和诊断信息导出。

## 技术栈

- Flutter stable / Dart（最低兼容要求见 `pubspec.yaml`，不固定 Flutter 精确版本）
- GoRouter：应用路由
- GetIt：依赖注入
- flutter_bloc/Cubit + ChangeNotifier：功能状态和轻量应用状态
- Isar：本地数据库
- Supabase：认证、远端数据同步和 Storage
- GitHub Actions：测试包和发布 APK 构建

## 本地运行

使用满足项目 Flutter/Dart 最低兼容要求的 Flutter 稳定版。CI 跟随 stable 通道；升级 SDK 后需通过静态分析、测试和 Android 构建验证。

无云配置，本地模式：

```bash
flutter pub get
flutter run -d 10ADBE34P2001PF
```

启用 Supabase 云同步：

```bash
flutter run -d 10ADBE34P2001PF \
  --dart-define=SUPABASE_URL=https://ikaoktfmytsnximtijjg.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_SUPABASE_PUBLISHABLE_KEY
```

客户端 key 不写入源码。CI 构建需要在 GitHub Secrets 配置：

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`

Release 构建还需要签名配置；缺少任一项时 release build 会直接失败，不会退回 debug signing：

- `KEYSTORE_BASE64`
- `STORE_PASSWORD`
- `KEY_PASSWORD`
- `KEY_ALIAS`

## 常用命令

```bash
dart format --set-exit-if-changed .
flutter analyze --fatal-infos --fatal-warnings
flutter test
flutter build apk --debug
flutter build apk --release --split-per-abi
```

带云配置构建：

```bash
flutter build apk --debug \
  --dart-define=SUPABASE_URL=https://ikaoktfmytsnximtijjg.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_SUPABASE_PUBLISHABLE_KEY
```

## 数据与同步

应用启动时会先初始化本地存储、日志服务、Isar 数据库和主题服务。只有在 `SUPABASE_URL` 与 `SUPABASE_ANON_KEY` 都存在时才初始化 Supabase，并注册认证与同步服务。

同步协议使用本地 `syncId`、远端版本、软删除和拉取游标处理多设备合并。照片保持本地-only，`PhotoItem`、照片文件和照片元数据不进入 Supabase 同步。相关数据库变更在 `supabase/migrations/` 下维护，后续同步引擎路线见 `docs/adr/0001-architecture-modernization-roadmap.md`。

## 发布

- `build.yml`：推送 `v*` tag 后构建 release APK 并上传 GitHub Release。
- `test-apk.yml`：手动触发测试 APK 构建。
- `ci-main-apk.yml`：推送 `main` 或手动触发后构建 debug APK，保存为 Actions artifact。
- 三个 workflow 默认要求 Supabase secrets 存在，避免产出无法登录同步的云版本 APK。
- release APK 必须使用正式 keystore 签名；缺少签名 secrets 或本地 `android/key.properties` 时构建失败。

## 维护说明

- 不提交本地诊断输出、diff 临时文件、构建产物、Gradle 报告、IDE 缓存和签名文件。
- `build/`、`.dart_tool/`、平台 `ephemeral/`、`.idea/`、`.claude/`、`*.iml`、`android/.gradle/`、`android/build/` 均为本地可再生内容。
- `android/local.properties`、`android/key.properties`、`android/app/upload-keystore.jks` 只属于本机配置，不进入 Git。
- Isar `.g.dart` 文件由 `build_runner` 生成，只有模型变更时才应更新。
- 视觉系统集中在 `lib/common/theme/` 和 `lib/common/widgets/`，页面应优先复用公共组件。
