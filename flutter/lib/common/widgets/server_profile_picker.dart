// flutter/lib/common/widgets/server_profile_picker.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../common.dart';
import '../../models/platform_model.dart';

class ServerProfile {
  final String name;
  final String idServer;
  final String relayServer;
  final String apiServer;
  final String key;

  ServerProfile({
    required this.name,
    required this.idServer,
    this.relayServer = '',
    this.apiServer = '',
    this.key = '',
  });

  factory ServerProfile.fromJson(Map<String, dynamic> j) => ServerProfile(
        name: (j['name'] ?? j['id_server'] ?? '').toString(),
        idServer: (j['id_server'] ?? '').toString(),
        relayServer: (j['relay_server'] ?? '').toString(),
        apiServer: (j['api_server'] ?? '').toString(),
        key: (j['key'] ?? '').toString(),
      );
}

/// فایل servers.json کنار rustdesk.exe خوانده می‌شود
Future<List<ServerProfile>> loadServerProfiles() async {
  try {
    final dir = File(Platform.resolvedExecutable).parent.path;
    final file = File('$dir${Platform.pathSeparator}servers.json');
    if (!await file.exists()) return [];
    var text = await file.readAsString();
    if (text.startsWith('\uFEFF')) text = text.substring(1); // حذف BOM
    final data = jsonDecode(text);
    final list = (data is Map ? data['servers'] : data) as List? ?? [];
    return list
        .whereType<Map>()
        .map((e) => ServerProfile.fromJson(Map<String, dynamic>.from(e)))
        .where((p) => p.idServer.isNotEmpty)
        .toList();
  } catch (e) {
    debugPrint('loadServerProfiles failed: $e');
    return [];
  }
}

/// کامبوباکس انتخاب پروفایل؛ با انتخاب، چهار کنترلر پر می‌شوند
/// (برای دیالوگ تنظیمات Network)
class ServerProfilePicker extends StatefulWidget {
  final TextEditingController idCtrl;
  final TextEditingController relayCtrl;
  final TextEditingController apiCtrl;
  final TextEditingController keyCtrl;
  final double labelMinWidth;

  const ServerProfilePicker({
    Key? key,
    required this.idCtrl,
    required this.relayCtrl,
    required this.apiCtrl,
    required this.keyCtrl,
    this.labelMinWidth = 128,
  }) : super(key: key);

  @override
  State<ServerProfilePicker> createState() => _ServerProfilePickerState();
}

class _ServerProfilePickerState extends State<ServerProfilePicker> {
  List<ServerProfile> _profiles = [];
  ServerProfile? _selected;

  @override
  void initState() {
    super.initState();
    loadServerProfiles().then((v) {
      if (!mounted) return;
      setState(() {
        _profiles = v;
        for (final p in v) {
          if (p.idServer == widget.idCtrl.text.trim()) {
            _selected = p;
            break;
          }
        }
      });
    });
  }

  void _select(ServerProfile p) {
    setState(() => _selected = p);
    widget.idCtrl.text = p.idServer;
    widget.relayCtrl.text = p.relayServer;
    widget.apiCtrl.text = p.apiServer;
    widget.keyCtrl.text = p.key;
  }

  @override
  Widget build(BuildContext context) {
    // اگر فایل نبود یا خالی بود، چیزی نمایش داده نمی‌شود
    if (_profiles.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: widget.labelMinWidth,
            child: const Text('Server profile'),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                return MenuAnchor(
                  style: MenuStyle(
                    minimumSize: WidgetStatePropertyAll(Size(w, 0)),
                    maximumSize: WidgetStatePropertyAll(Size(w, 300)),
                  ),
                  menuChildren: _profiles
                      .map((p) => MenuItemButton(
                            onPressed: () => _select(p),
                            child: Text(p.name,
                                overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  builder: (context, controller, child) {
                    return InkWell(
                      onTap: () {
                        if (controller.isOpen) {
                          controller.close();
                        } else {
                          controller.open();
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _selected?.name ?? '-',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// کامبوباکس جمع‌وجور برای صفحهٔ اصلی برنامه؛
/// با انتخاب یک پروفایل، سرور مستقیم و بدون باز کردن دیالوگ عوض می‌شود.
class ServerProfileQuickSwitch extends StatefulWidget {
  const ServerProfileQuickSwitch({Key? key}) : super(key: key);

  @override
  State<ServerProfileQuickSwitch> createState() =>
      _ServerProfileQuickSwitchState();
}

class _ServerProfileQuickSwitchState extends State<ServerProfileQuickSwitch> {
  List<ServerProfile> _profiles = [];
  ServerProfile? _current;
  String _currentIdServer = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  bool _isCurrent(ServerProfile p) =>
      _current != null &&
      _current!.idServer == p.idServer &&
      _current!.key == p.key;

  /// لیست پروفایل‌ها و سرور فعلی برنامه را دوباره می‌خواند
  Future<void> _reload() async {
    final profiles = await loadServerProfiles();
    Map<String, dynamic> options = {};
    try {
      options = jsonDecode(await bind.mainGetOptions());
    } catch (e) {
      debugPrint('ServerProfileQuickSwitch: read options failed: $e');
    }
    final cfg = ServerConfig.fromOptions(options);

    ServerProfile? match;
    for (final p in profiles) {
      if (p.idServer == cfg.idServer && p.key == cfg.key) {
        match = p;
        break;
      }
    }
    // اگر کلید فرق داشت، حداقل بر اساس ID server تطبیق بده
    match ??= profiles.firstWhereOrNull((p) => p.idServer == cfg.idServer);

    if (!mounted) return;
    setState(() {
      _profiles = profiles;
      _current = match;
      _currentIdServer = cfg.idServer;
    });
  }

  /// همان کاری که دکمهٔ OK در دیالوگ Network انجام می‌دهد
  Future<void> _apply(ServerProfile p) async {
    if (_busy) return;
    setState(() => _busy = true);
    bool ok = false;
    try {
      ok = await setServerConfig(
        null,
        [RxString(''), RxString(''), RxString('')],
        ServerConfig(
          idServer: p.idServer,
          relayServer: p.relayServer,
          apiServer: p.apiServer,
          key: p.key,
        ),
      );
    } catch (e) {
      debugPrint('ServerProfileQuickSwitch: apply failed: $e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(translate(ok ? 'Successful' : 'Failed'));
    if (ok) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    // اگر servers.json نبود یا خالی بود، چیزی نمایش داده نمی‌شود
    if (_profiles.isEmpty) return const SizedBox.shrink();
    final label =
        _current?.name ?? (_currentIdServer.isEmpty ? '-' : _currentIdServer);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 16, 0),
      child: LayoutBuilder(builder: (context, constraints) {
        final w = constraints.maxWidth;
        return MenuAnchor(
          style: MenuStyle(
            minimumSize: WidgetStatePropertyAll(Size(w, 0)),
            maximumSize: WidgetStatePropertyAll(Size(w, 300)),
          ),
          // هر بار که باز شد، لیست و سرور فعلی تازه می‌شود
          onOpen: _reload,
          menuChildren: _profiles
              .map((p) => MenuItemButton(
                    leadingIcon: Icon(
                      _isCurrent(p) ? Icons.check : null,
                      size: 16,
                    ),
                    onPressed: () => _apply(p),
                    child: Text(p.name, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          builder: (context, controller, child) {
            return InkWell(
              onTap: _busy
                  ? null
                  : () => controller.isOpen
                      ? controller.close()
                      : controller.open(),
              child: InputDecorator(
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.dns_outlined, size: 18),
                  prefixIconConstraints:
                      BoxConstraints(minWidth: 32, minHeight: 32),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    _busy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            );
          },
        );
      }),
    );
  }
}
