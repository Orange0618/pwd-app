# 密码库

一个 Flutter 实现的本地密码管理 Android 应用。界面采用木纹胶片风格，支持系统锁屏验证、账号密码本地安全存储、搜索、详情查看、复制、编辑和删除。

## 功能

- 使用 Android 系统锁屏验证进入应用
- 通过 `flutter_secure_storage` 在本机安全保存数据
- 首页按最近更新时间展示账号记录
- 支持按平台或账号搜索
- 详情页默认隐藏密码，可手动显示或复制
- 支持新增、编辑、删除账号记录
- 支持 Android 子页面侧滑返回，首页返回退出应用

## 技术栈

- Flutter
- Dart
- Android
- `flutter_secure_storage`
- `local_auth`
- `uuid`

## 本地运行

```bash
flutter pub get
flutter run
```

构建 debug APK：

```bash
flutter build apk --debug
```

构建产物位于：

```text
build/app/outputs/flutter-apk/app-debug.apk
```

## 安全说明

本项目是本地密码管理应用示例，尚未经过第三方安全审计。请不要在未充分审计和加固前将其直接用于高风险生产场景。

## License

MIT
