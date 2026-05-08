import 'dart:convert';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:uuid/uuid.dart';

void main() {
  runApp(const PasswordVaultApp());
}

const _uuid = Uuid();

class PasswordEntry {
  const PasswordEntry({
    required this.id,
    required this.platform,
    required this.account,
    required this.password,
    required this.note,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String platform;
  final String account;
  final String password;
  final String note;
  final int createdAt;
  final int updatedAt;

  PasswordEntry copyWith({
    String? platform,
    String? account,
    String? password,
    String? note,
  }) {
    return PasswordEntry(
      id: id,
      platform: platform ?? this.platform,
      account: account ?? this.account,
      password: password ?? this.password,
      note: note ?? this.note,
      createdAt: createdAt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  factory PasswordEntry.fromJson(Map<String, dynamic> json) {
    return PasswordEntry(
      id: json['id'] as String,
      platform: json['platform'] as String,
      account: json['account'] as String,
      password: json['password'] as String,
      note: json['note'] as String? ?? '',
      createdAt: json['createdAt'] as int? ?? 0,
      updatedAt: json['updatedAt'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'platform': platform,
      'account': account,
      'password': password,
      'note': note,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
    };
  }
}

class VaultStore extends ChangeNotifier {
  static const _storageKey = 'pwd_app_vault_entries';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final List<PasswordEntry> _entries = [];

  List<PasswordEntry> get entries => List.unmodifiable(_entries);

  Future<void> load() async {
    final raw = await _storage.read(key: _storageKey);
    _entries
      ..clear()
      ..addAll(
        raw == null || raw.isEmpty
            ? <PasswordEntry>[]
            : (jsonDecode(raw) as List<dynamic>).map(
                (item) => PasswordEntry.fromJson(item as Map<String, dynamic>),
              ),
      )
      ..sort(_sortByRecent);
    notifyListeners();
  }

  Future<void> add({
    required String platform,
    required String account,
    required String password,
    required String note,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    _entries.add(
      PasswordEntry(
        id: _uuid.v4(),
        platform: platform.trim(),
        account: account.trim(),
        password: password,
        note: note.trim(),
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _save();
  }

  Future<void> update(
    String id, {
    required String platform,
    required String account,
    required String password,
    required String note,
  }) async {
    final index = _entries.indexWhere((entry) => entry.id == id);
    if (index == -1) return;
    _entries[index] = _entries[index].copyWith(
      platform: platform.trim(),
      account: account.trim(),
      password: password,
      note: note.trim(),
    );
    await _save();
  }

  Future<void> delete(String id) async {
    _entries.removeWhere((entry) => entry.id == id);
    await _save();
  }

  Future<void> _save() async {
    _entries.sort(_sortByRecent);
    await _storage.write(
      key: _storageKey,
      value: jsonEncode(_entries.map((entry) => entry.toJson()).toList()),
    );
    notifyListeners();
  }

  static int _sortByRecent(PasswordEntry a, PasswordEntry b) {
    final aTime = a.updatedAt == 0 ? a.createdAt : a.updatedAt;
    final bTime = b.updatedAt == 0 ? b.createdAt : b.updatedAt;
    return bTime.compareTo(aTime);
  }
}

class PasswordVaultApp extends StatefulWidget {
  const PasswordVaultApp({super.key});

  @override
  State<PasswordVaultApp> createState() => _PasswordVaultAppState();
}

class _PasswordVaultAppState extends State<PasswordVaultApp> {
  final _auth = LocalAuthentication();
  final _store = VaultStore();
  var _unlocked = false;
  var _authenticating = false;
  var _authError = '';

  Future<void> _unlock() async {
    if (_authenticating) return;
    setState(() {
      _authenticating = true;
      _authError = '';
    });
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) {
        if (!mounted) return;
        setState(() {
          _authenticating = false;
          _authError = '请先在系统设置里启用锁屏密码。';
        });
        return;
      }
      final didAuthenticate = await _auth.authenticate(
        localizedReason: '使用系统锁屏密码解锁密码库',
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      if (!mounted) return;
      if (!didAuthenticate) {
        setState(() => _authenticating = false);
        return;
      }
      await _store.load();
      if (!mounted) return;
      setState(() {
        _unlocked = true;
        _authenticating = false;
        _authError = '';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _unlocked = false;
        _authenticating = false;
        _authError = error.message ?? '系统验证不可用，请检查锁屏设置。';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _unlocked = false;
        _authenticating = false;
        _authError = '解锁失败，请重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '密码库',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        fontFamily: '.SF UI Text',
        colorScheme: ColorScheme.fromSeed(
          seedColor: _woodInk,
          brightness: Brightness.light,
        ),
      ),
      home: _unlocked
          ? VaultHomeScreen(store: _store)
          : UnlockScreen(
              errorMessage: _authError,
              isAuthenticating: _authenticating,
              onUnlock: _unlock,
            ),
    );
  }
}

class UnlockScreen extends StatelessWidget {
  const UnlockScreen({
    required this.errorMessage,
    required this.isAuthenticating,
    required this.onUnlock,
    super.key,
  });

  final String errorMessage;
  final bool isAuthenticating;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    return WoodBackground(
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: GlassPanel(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const LiquidIcon(
                    icon: CupertinoIcons.lock_shield_fill,
                    size: 70,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    '密码库',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isAuthenticating ? '正在等待系统验证' : '尚未解锁，使用系统锁屏密码进入',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: _ink.withValues(alpha: 0.68),
                    ),
                  ),
                  if (errorMessage.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      errorMessage,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFB42318)),
                    ),
                  ],
                  const SizedBox(height: 24),
                  PrimaryGlassButton(
                    label: isAuthenticating ? '验证中' : '解锁',
                    icon: isAuthenticating
                        ? CupertinoIcons.hourglass
                        : CupertinoIcons.lock_open_fill,
                    onTap: isAuthenticating ? null : onUnlock,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class VaultHomeScreen extends StatefulWidget {
  const VaultHomeScreen({required this.store, super.key});

  final VaultStore store;

  @override
  State<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends State<VaultHomeScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final entries = widget.store.entries;
        final filtered = _query.trim().isEmpty
            ? entries
            : entries.where((entry) {
                final normalizedQuery = _query.trim().toLowerCase();
                return entry.platform.toLowerCase().contains(normalizedQuery) ||
                    entry.account.toLowerCase().contains(normalizedQuery);
              }).toList();

        return WoodBackground(
          child: SafeArea(
            child: Scaffold(
              extendBody: true,
              backgroundColor: Colors.transparent,
              body: Stack(
                children: [
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 106),
                    children: [
                      const _WoodTopBar(),
                      const SizedBox(height: 8),
                      _SearchGlassField(
                        value: _query,
                        onChanged: (value) => setState(() => _query = value),
                      ),
                      const SizedBox(height: 16),
                      _SectionTitle(
                        title: _query.isEmpty ? '全部平台' : '搜索结果',
                        count: filtered.length,
                      ),
                      const SizedBox(height: 10),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: filtered.isEmpty
                            ? const _EmptyPanel(key: ValueKey('empty'))
                            : Column(
                                key: ValueKey(
                                  'list-${filtered.length}-${_query.isEmpty}',
                                ),
                                children: [
                                  for (final entry in filtered)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 14,
                                      ),
                                      child: EntryTile(
                                        entry: entry,
                                        onTap: () =>
                                            _openDetail(context, entry),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 10,
                    child: _WoodBottomBar(onAdd: () => _openEditor(context)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openEditor(BuildContext context, {PasswordEntry? entry}) async {
    await Navigator.of(context).push(
      LiquidRoute(
        builder: (_) => EntryEditorScreen(store: widget.store, entry: entry),
      ),
    );
  }

  Future<void> _openDetail(BuildContext context, PasswordEntry entry) async {
    await Navigator.of(context).push(
      LiquidRoute(
        builder: (_) =>
            EntryDetailScreen(store: widget.store, entryId: entry.id),
      ),
    );
  }
}

class EntryDetailScreen extends StatelessWidget {
  const EntryDetailScreen({
    required this.store,
    required this.entryId,
    super.key,
  });

  final VaultStore store;
  final String entryId;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final entry = store.entries
            .where((item) => item.id == entryId)
            .firstOrNull;
        if (entry == null) {
          return WoodBackground(
            child: SafeArea(
              child: _ScreenShell(
                title: '记录不存在',
                onBack: () => Navigator.of(context).pop(),
                child: const _EmptyPanel(),
              ),
            ),
          );
        }

        return WoodBackground(
          child: SafeArea(
            child: _ScreenShell(
              title: entry.platform,
              onBack: () => Navigator.of(context).pop(),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlassIconButton(
                    icon: CupertinoIcons.pencil,
                    label: '编辑',
                    onTap: () {
                      Navigator.of(context).push(
                        LiquidRoute(
                          builder: (_) =>
                              EntryEditorScreen(store: store, entry: entry),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  GlassIconButton(
                    icon: CupertinoIcons.delete,
                    label: '删除',
                    onTap: () => _confirmDelete(context, entry),
                  ),
                ],
              ),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 30),
                children: [
                  _EntryHero(entry: entry),
                  const SizedBox(height: 14),
                  SecretRow(label: '账号', value: entry.account),
                  const SizedBox(height: 10),
                  SecretRow(label: '密码', value: entry.password, secret: true),
                  if (entry.note.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SecretRow(label: '备注', value: entry.note, copyable: false),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(BuildContext context, PasswordEntry entry) async {
    final shouldDelete = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除记录'),
        content: Text('确认删除 ${entry.platform}？删除后无法从本机恢复。'),
        actions: [
          CupertinoDialogAction(
            child: const Text('取消'),
            onPressed: () => Navigator.of(context).pop(false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text('删除'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (shouldDelete != true || !context.mounted) return;
    await store.delete(entry.id);
    if (!context.mounted) return;
    Navigator.of(context).pop();
  }
}

class EntryEditorScreen extends StatefulWidget {
  const EntryEditorScreen({required this.store, this.entry, super.key});

  final VaultStore store;
  final PasswordEntry? entry;

  @override
  State<EntryEditorScreen> createState() => _EntryEditorScreenState();
}

class _EntryEditorScreenState extends State<EntryEditorScreen> {
  late final TextEditingController _platform;
  late final TextEditingController _account;
  late final TextEditingController _password;
  late final TextEditingController _note;
  var _showPassword = false;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _platform = TextEditingController(text: entry?.platform ?? '');
    _account = TextEditingController(text: entry?.account ?? '');
    _password = TextEditingController(text: entry?.password ?? '');
    _note = TextEditingController(text: entry?.note ?? '');
    _platform.addListener(_refresh);
    _account.addListener(_refresh);
    _password.addListener(_refresh);
  }

  @override
  void dispose() {
    _platform.removeListener(_refresh);
    _account.removeListener(_refresh);
    _password.removeListener(_refresh);
    _platform.dispose();
    _account.dispose();
    _password.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _canSave =>
      _platform.text.trim().isNotEmpty &&
      _account.text.trim().isNotEmpty &&
      _password.text.isNotEmpty;

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return WoodBackground(
      child: SafeArea(
        child: _ScreenShell(
          title: widget.entry == null ? '添加账号' : '编辑账号',
          onBack: () => Navigator.of(context).pop(),
          trailing: GlassTextButton(
            label: '保存',
            onTap: _canSave ? _save : null,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 30),
            children: [
              const _FormHint(),
              const SizedBox(height: 14),
              LiquidTextField(
                controller: _platform,
                label: '平台',
                icon: CupertinoIcons.square_grid_2x2,
              ),
              const SizedBox(height: 12),
              LiquidTextField(
                controller: _account,
                label: '账号',
                icon: CupertinoIcons.person_crop_circle,
              ),
              const SizedBox(height: 12),
              LiquidTextField(
                controller: _password,
                label: '密码',
                icon: CupertinoIcons.lock_fill,
                obscureText: !_showPassword,
                trailing: IconButton(
                  tooltip: _showPassword ? '隐藏密码' : '显示密码',
                  icon: Icon(
                    _showPassword
                        ? CupertinoIcons.eye_slash
                        : CupertinoIcons.eye,
                  ),
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                ),
              ),
              const SizedBox(height: 12),
              LiquidTextField(
                controller: _note,
                label: '备注',
                icon: CupertinoIcons.text_alignleft,
                minLines: 4,
                maxLines: 5,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    HapticFeedback.mediumImpact();
    final entry = widget.entry;
    if (entry == null) {
      await widget.store.add(
        platform: _platform.text,
        account: _account.text,
        password: _password.text,
        note: _note.text,
      );
    } else {
      await widget.store.update(
        entry.id,
        platform: _platform.text,
        account: _account.text,
        password: _password.text,
        note: _note.text,
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }
}

class LiquidBackground extends StatelessWidget {
  const LiquidBackground({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFF7FBFF),
            Color(0xFFEFF6FF),
            Color(0xFFF9F3FF),
            Color(0xFFFFF7FA),
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _LiquidBackgroundPainter()),
          ),
          child,
        ],
      ),
    );
  }
}

class WoodBackground extends StatelessWidget {
  const WoodBackground({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_woodLight, _woodBase, _woodLight],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _WoodGrainPainter())),
          child,
        ],
      ),
    );
  }
}

class _WoodGrainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = _woodInk.withValues(alpha: 0.055)
      ..strokeWidth = 1;
    for (var i = 0; i < 42; i++) {
      final y = size.height * i / 41;
      final path = Path()..moveTo(0, y);
      path.cubicTo(
        size.width * 0.28,
        y + (i.isEven ? 7 : -5),
        size.width * 0.68,
        y + (i.isEven ? -4 : 8),
        size.width,
        y + (i.isEven ? 3 : -3),
      );
      canvas.drawPath(path, linePaint);
    }

    final knotPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = _woodInk.withValues(alpha: 0.035);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width * 0.78, size.height * 0.18),
        width: 170,
        height: 54,
      ),
      knotPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width * 0.23, size.height * 0.66),
        width: 140,
        height: 42,
      ),
      knotPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LiquidBackgroundPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0x667AA7FF), Color(0x33FFFFFF), Color(0x66B88CFF)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    final path = Path()
      ..moveTo(-size.width * 0.1, size.height * 0.18)
      ..cubicTo(
        size.width * 0.2,
        size.height * 0.02,
        size.width * 0.55,
        size.height * 0.22,
        size.width * 1.08,
        size.height * 0.07,
      )
      ..lineTo(size.width * 1.08, size.height * 0.3)
      ..cubicTo(
        size.width * 0.7,
        size.height * 0.43,
        size.width * 0.24,
        size.height * 0.28,
        -size.width * 0.1,
        size.height * 0.45,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class LiquidRoute<T> extends MaterialPageRoute<T> {
  LiquidRoute({required super.builder});
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.enableBlur = true,
    this.elevated = true,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool enableBlur;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: _paper.withValues(alpha: enableBlur ? 0.64 : 0.82),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _paperEdge.withValues(alpha: 0.58)),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: _woodInk.withValues(alpha: 0.12),
                  blurRadius: 18,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: Padding(padding: padding, child: child),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: enableBlur
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: content,
            )
          : content,
    );
  }
}

class PressableScale extends StatefulWidget {
  const PressableScale({required this.child, required this.onTap, super.key});

  final Widget child;
  final VoidCallback onTap;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _ScreenShell extends StatelessWidget {
  const _ScreenShell({
    required this.title,
    required this.onBack,
    required this.child,
    this.trailing,
  });

  final String title;
  final VoidCallback onBack;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                GlassIconButton(
                  icon: CupertinoIcons.chevron_back,
                  label: '返回',
                  onTap: onBack,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: _ink,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _WoodTopBar extends StatelessWidget {
  const _WoodTopBar();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 104,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '我的密码库',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: _woodInk,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                CupertinoIcons.lock_shield,
                color: _woodInk.withValues(alpha: 0.62),
                size: 16,
              ),
              const SizedBox(width: 6),
              Text(
                '本机加密存储',
                style: TextStyle(
                  color: _woodInk.withValues(alpha: 0.62),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SearchGlassField extends StatefulWidget {
  const _SearchGlassField({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_SearchGlassField> createState() => _SearchGlassFieldState();
}

class _SearchGlassFieldState extends State<_SearchGlassField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant _SearchGlassField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) {
      _controller.text = widget.value;
      _controller.selection = TextSelection.collapsed(
        offset: widget.value.length,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: _paper.withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _woodInk.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
            color: _woodInk.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: TextField(
        controller: _controller,
        onChanged: widget.onChanged,
        textInputAction: TextInputAction.search,
        style: const TextStyle(color: _ink, fontWeight: FontWeight.w600),
        decoration: const InputDecoration(
          prefixIcon: Icon(CupertinoIcons.search, color: _mutedInk),
          hintText: '搜索平台或账号...',
          hintStyle: TextStyle(color: _mutedInk),
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: _ink,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Text(
          '$count 项',
          style: const TextStyle(color: _mutedInk, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class EntryTile extends StatelessWidget {
  const EntryTile({required this.entry, required this.onTap, super.key});

  final PasswordEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: SizedBox(
        height: 132,
        child: CustomPaint(
          painter: _FilmCardPainter(),
          foregroundPainter: _FilmCardForegroundPainter(code: _filmCode(entry)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(48, 12, 42, 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final thumbnailWidth = (constraints.maxWidth * 0.42).clamp(
                  118.0,
                  174.0,
                );
                return Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            entry.platform,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _FilmMetaLine(
                            icon: CupertinoIcons.calendar,
                            text: _formatCardTime(entry.updatedAt),
                          ),
                          const SizedBox(height: 6),
                          _FilmMetaLine(
                            icon: CupertinoIcons.person_crop_circle,
                            text: _maskedAccount(entry.account),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    _PasswordThumbnail(
                      platform: entry.platform,
                      width: thumbnailWidth,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _FilmMetaLine extends StatelessWidget {
  const _FilmMetaLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: _mutedInk, size: 16),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _mutedInk,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _PasswordThumbnail extends StatelessWidget {
  const _PasswordThumbnail({required this.platform, required this.width});

  final String platform;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = _platformColors(platform);
    return Container(
      width: width,
      height: 92,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.28),
            blurRadius: 14,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            top: -20,
            child: Icon(
              CupertinoIcons.lock_shield_fill,
              size: 88,
              color: Colors.white.withValues(alpha: 0.16),
            ),
          ),
          Center(
            child: Text(
              platform.characters.firstOrNull ?? '?',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilmCardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shadow = Paint()
      ..color = _woodInk.withValues(alpha: 0.16)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    final card = RRect.fromRectAndRadius(
      rect.deflate(2).shift(const Offset(0, 3)),
      const Radius.circular(18),
    );
    canvas.drawRRect(card, shadow);

    final base = RRect.fromRectAndRadius(
      rect.deflate(2),
      const Radius.circular(18),
    );
    canvas.drawRRect(base, Paint()..color = _paper.withValues(alpha: 0.94));
    canvas.drawRRect(
      base,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = _paperEdge.withValues(alpha: 0.7),
    );

    final inner = RRect.fromRectAndRadius(
      Rect.fromLTRB(38, 10, size.width - 42, size.height - 10),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = _paperEdge.withValues(alpha: 0.45),
    );

    final holePaint = Paint()..color = _woodBase.withValues(alpha: 0.72);
    final holeStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _woodInk.withValues(alpha: 0.14);
    for (var y = 17.0; y < size.height - 10; y += 24) {
      for (final x in [16.0, size.width - 16.0]) {
        final hole = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: 11, height: 13),
          const Radius.circular(3),
        );
        canvas
          ..drawRRect(hole, holePaint)
          ..drawRRect(hole, holeStroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FilmCardForegroundPainter extends CustomPainter {
  const _FilmCardForegroundPainter({required this.code});

  final String code;

  @override
  void paint(Canvas canvas, Size size) {
    const star = CupertinoIcons.star;
    final textStyle = TextStyle(
      color: _woodInk.withValues(alpha: 0.68),
      fontSize: 13,
      fontWeight: FontWeight.w700,
    );
    final iconPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(star.codePoint),
        style: TextStyle(
          fontFamily: star.fontFamily,
          package: star.fontPackage,
          color: _woodInk.withValues(alpha: 0.62),
          fontSize: 25,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    iconPainter.paint(canvas, Offset(size.width - 48, 34));

    final codePainter = TextPainter(
      text: TextSpan(text: '$code\n▴', style: textStyle),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.translate(size.width - 31, size.height - 23);
    canvas.rotate(-1.5708);
    codePainter.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FilmCardForegroundPainter oldDelegate) {
    return oldDelegate.code != code;
  }
}

class _EntryHero extends StatelessWidget {
  const _EntryHero({required this.entry});

  final PasswordEntry entry;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      enableBlur: false,
      child: Row(
        children: [
          _PlatformBadge(platform: entry.platform, large: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.platform,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                const Text('本地安全存储', style: TextStyle(color: _mutedInk)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SecretRow extends StatefulWidget {
  const SecretRow({
    required this.label,
    required this.value,
    this.secret = false,
    this.copyable = true,
    super.key,
  });

  final String label;
  final String value;
  final bool secret;
  final bool copyable;

  @override
  State<SecretRow> createState() => _SecretRowState();
}

class _SecretRowState extends State<SecretRow> {
  var _revealed = false;

  @override
  Widget build(BuildContext context) {
    final displayValue = widget.secret && !_revealed
        ? '••••••••••••'
        : widget.value;
    return GlassPanel(
      enableBlur: false,
      elevated: false,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.label,
                  style: const TextStyle(
                    color: _mutedInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  displayValue,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (widget.secret)
            GlassIconButton(
              icon: _revealed ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
              label: _revealed ? '隐藏密码' : '显示密码',
              onTap: () => setState(() => _revealed = !_revealed),
            ),
          if (widget.copyable) ...[
            const SizedBox(width: 8),
            GlassIconButton(
              icon: CupertinoIcons.doc_on_doc,
              label: '复制${widget.label}',
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: widget.value));
                HapticFeedback.mediumImpact();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..clearSnackBars()
                  ..showSnackBar(SnackBar(content: Text('已复制${widget.label}')));
              },
            ),
          ],
        ],
      ),
    );
  }
}

class LiquidTextField extends StatelessWidget {
  const LiquidTextField({
    required this.controller,
    required this.label,
    required this.icon,
    this.obscureText = false,
    this.trailing,
    this.minLines = 1,
    this.maxLines = 1,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscureText;
  final Widget? trailing;
  final int minLines;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      enableBlur: false,
      elevated: false,
      padding: EdgeInsets.zero,
      child: TextField(
        controller: controller,
        obscureText: obscureText,
        minLines: minLines,
        maxLines: obscureText ? 1 : maxLines,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, color: _mutedInk),
          suffixIcon: trailing,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
        ),
      ),
    );
  }
}

class _FormHint extends StatelessWidget {
  const _FormHint();

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      enableBlur: false,
      elevated: false,
      padding: const EdgeInsets.all(14),
      child: const Text(
        '首页只展示平台名称。账号和密码会留在详情页，默认不在列表中暴露。',
        style: TextStyle(color: _mutedInk, height: 1.45),
      ),
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return const GlassPanel(
      enableBlur: false,
      elevated: false,
      child: Column(
        children: [
          LiquidIcon(icon: CupertinoIcons.tray, size: 54),
          SizedBox(height: 12),
          Text(
            '还没有账号记录',
            style: TextStyle(color: _ink, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 4),
          Text('点击右下角添加第一条', style: TextStyle(color: _mutedInk)),
        ],
      ),
    );
  }
}

class _PlatformBadge extends StatelessWidget {
  const _PlatformBadge({required this.platform, this.large = false});

  final String platform;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final size = large ? 64.0 : 44.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(large ? 22 : 16),
        gradient: LinearGradient(colors: _platformColors(platform)),
        boxShadow: [
          BoxShadow(
            color: _woodInk.withValues(alpha: 0.14),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Text(
        platform.characters.firstOrNull ?? '',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: large ? 25 : 18,
        ),
      ),
    );
  }
}

class _WoodBottomBar extends StatelessWidget {
  const _WoodBottomBar({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '添加账号',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.mediumImpact();
          onAdd();
        },
        child: Container(
          height: 72,
          decoration: BoxDecoration(
            color: _paper.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: _paperEdge.withValues(alpha: 0.75)),
            boxShadow: [
              BoxShadow(
                color: _woodInk.withValues(alpha: 0.18),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Center(
            child: Container(
              height: 54,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                color: _woodButton,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: _woodInk.withValues(alpha: 0.18),
                    blurRadius: 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.plus, color: Colors.white, size: 24),
                  SizedBox(width: 8),
                  Text(
                    '添加账号',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LiquidIcon extends StatelessWidget {
  const LiquidIcon({required this.icon, required this.size, super.key});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _paper.withValues(alpha: 0.56),
        border: Border.all(color: _paperEdge.withValues(alpha: 0.68)),
      ),
      child: Icon(icon, color: _ink, size: size * 0.46),
    );
  }
}

class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          width: 46,
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _paper.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _paperEdge.withValues(alpha: 0.7)),
          ),
          child: Icon(icon, color: _ink, size: 21),
        ),
      ),
    );
  }
}

class GlassTextButton extends StatelessWidget {
  const GlassTextButton({required this.label, required this.onTap, super.key});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: onTap == null ? 0.42 : 1,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: _ink,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class PrimaryGlassButton extends StatelessWidget {
  const PrimaryGlassButton({
    required this.label,
    required this.icon,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: _ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    );
  }
}

String _formatCardTime(int millis) {
  final date = DateTime.fromMillisecondsSinceEpoch(
    millis == 0 ? DateTime.now().millisecondsSinceEpoch : millis,
  );
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}/${two(date.month)}/${two(date.day)}  ${two(date.hour)}:${two(date.minute)}';
}

String _maskedAccount(String account) {
  final text = account.trim();
  if (text.isEmpty) return '账号未填写';
  if (text.length <= 4) return '${text.characters.first}***';
  final start = text.substring(0, 2);
  final end = text.substring(text.length - 2);
  return '$start***$end';
}

String _filmCode(PasswordEntry entry) {
  final number = (entry.platform.length * 7 + entry.account.length).clamp(
    10,
    99,
  );
  return '${number}A';
}

List<Color> _platformColors(String platform) {
  final palettes = <List<Color>>[
    [const Color(0xFF7D5230), const Color(0xFFD4A36F)],
    [const Color(0xFF385F71), const Color(0xFF8FC0A9)],
    [const Color(0xFF725752), const Color(0xFFE6B89C)],
    [const Color(0xFF3D405B), const Color(0xFF81B29A)],
    [const Color(0xFF8A5A44), const Color(0xFFE9C46A)],
  ];
  final seed = platform.codeUnits.fold<int>(0, (sum, code) => sum + code);
  return palettes[seed % palettes.length];
}

const _woodInk = Color(0xFF5B341C);
const _woodMuted = Color(0xFF8A6A52);
const _woodLight = Color(0xFFF5D9B9);
const _woodBase = Color(0xFFE4BE92);
const _paper = Color(0xFFFFF6E8);
const _paperEdge = Color(0xFFD7B58B);
const _woodButton = Color(0xFFB58D66);
const _ink = _woodInk;
const _mutedInk = _woodMuted;
