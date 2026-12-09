import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:phone_state/phone_state.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const String kAppVersion = '2.1.0';
const int kSchemaVersion = 2;
const String kGithubRepo = 'mosyuchang/quickCall';

void main() => runApp(const AutoDialerApp());

class AutoDialerApp extends StatelessWidget {
  const AutoDialerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '智能外呼助手',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF2563EB),
        scaffoldBackgroundColor: const Color(0xFFF3F4F6),
      ),
      home: const MainShellPage(),
    );
  }
}

// ==================== 数据模型（向下兼容 V1 / V2 所有字段） ====================

class RatingOption {
  final int score;
  final String label;
  final Color color;

  const RatingOption({
    required this.score,
    required this.label,
    required this.color,
  });
}

class LeadNote {
  final String time;
  final String content;

  LeadNote({required this.time, required this.content});

  Map<String, dynamic> toJson() => {'time': time, 'content': content};

  factory LeadNote.fromJson(Map<String, dynamic> json) => LeadNote(
        time: json['time']?.toString() ?? '历史记录',
        content: json['content']?.toString() ?? '',
      );
}

class Customer {
  final String id;
  final String name;
  final List<String> phones;
  final String address;
  int currentPhoneIndex;
  int? rating;
  List<LeadNote> notes;
  String? reminderAt;
  String? customFloorPlanId;

  Customer({
    required this.id,
    required this.name,
    required this.phones,
    required this.address,
    this.currentPhoneIndex = 0,
    this.rating,
    List<LeadNote>? notes,
    this.reminderAt,
    this.customFloorPlanId,
  }) : notes = notes ?? [];

  String get activePhone =>
      phones.isNotEmpty && currentPhoneIndex < phones.length
          ? phones[currentPhoneIndex]
          : '';

  DateTime? get reminderDateTime =>
      reminderAt != null && reminderAt!.isNotEmpty
          ? DateTime.tryParse(reminderAt!)
          : null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phones': phones,
        'address': address,
        'currentPhoneIndex': currentPhoneIndex,
        'rating': rating,
        'notes': notes.map((e) => e.toJson()).toList(),
        'reminderAt': reminderAt,
        'customFloorPlanId': customFloorPlanId,
      };

  factory Customer.fromJson(Map<String, dynamic> json) {
    // 兼容最早期单号码字段 'phone' 以及多号码列表 'phones'
    final parsedPhones = <String>[];
    if (json['phones'] is List) {
      for (final p in (json['phones'] as List)) {
        final s = p?.toString().trim() ?? '';
        if (s.isNotEmpty) parsedPhones.add(s);
      }
    } else if (json['phone'] != null) {
      final s = json['phone'].toString().trim();
      if (s.isNotEmpty) parsedPhones.add(s);
    }

    // 兼容历史备注格式
    final rawNotes = json['notes'];
    final parsedNotes = <LeadNote>[];
    if (rawNotes is List) {
      for (final item in rawNotes) {
        if (item is Map) {
          parsedNotes.add(LeadNote.fromJson(Map<String, dynamic>.from(item)));
        } else if (item is String && item.trim().isNotEmpty) {
          parsedNotes.add(LeadNote(time: '历史记录', content: item.trim()));
        }
      }
    }

    int phoneIdx = 0;
    if (json['currentPhoneIndex'] is int) {
      phoneIdx = json['currentPhoneIndex'] as int;
    }
    if (phoneIdx < 0 || phoneIdx >= parsedPhones.length) {
      phoneIdx = 0;
    }

    int? parsedRating;
    if (json['rating'] is int) {
      parsedRating = json['rating'] as int;
    } else if (json['rating'] != null) {
      parsedRating = int.tryParse(json['rating'].toString());
    }

    final cName = json['name']?.toString() ?? '';
    final cAddr = json['address']?.toString() ?? '';
    final fallbackId = 'cust_${cName}_${cAddr}_${parsedPhones.join("_")}';

    return Customer(
      id: (json['id']?.toString().isNotEmpty ?? false)
          ? json['id'].toString()
          : fallbackId,
      name: cName,
      phones: parsedPhones,
      address: cAddr,
      currentPhoneIndex: phoneIdx,
      rating: parsedRating,
      notes: parsedNotes,
      reminderAt: json['reminderAt']?.toString(),
      customFloorPlanId: json['customFloorPlanId']?.toString(),
    );
  }
}

class ContactListGroup {
  final String id;
  String name;
  List<Customer> customers;
  int currentIndex;
  int removedCount;

  ContactListGroup({
    required this.id,
    required this.name,
    required this.customers,
    this.currentIndex = 0,
    this.removedCount = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'customers': customers.map((e) => e.toJson()).toList(),
        'currentIndex': currentIndex,
        'removedCount': removedCount,
      };

  factory ContactListGroup.fromJson(Map<String, dynamic> json) {
    final rawList = json['customers'];
    final parsedCustomers = <Customer>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map) {
          final c = Customer.fromJson(Map<String, dynamic>.from(item));
          if (c.phones.isNotEmpty) parsedCustomers.add(c);
        }
      }
    }
    int idx = (json['currentIndex'] is int) ? json['currentIndex'] as int : 0;
    if (idx < 0) idx = 0;
    if (idx > parsedCustomers.length) idx = parsedCustomers.length;

    return ContactListGroup(
      id: (json['id']?.toString().isNotEmpty ?? false)
          ? json['id'].toString()
          : DateTime.now().millisecondsSinceEpoch.toString(),
      name: (json['name']?.toString().isNotEmpty ?? false)
          ? json['name'].toString()
          : '默认联系表',
      customers: parsedCustomers,
      currentIndex: idx,
      removedCount:
          (json['removedCount'] is int) ? json['removedCount'] as int : 0,
    );
  }
}

class FloorPlanItem {
  final String id;
  final String title;
  final String communityKeyword;
  final String roomKeyword;
  final String imagePath;

  FloorPlanItem({
    required this.id,
    required this.title,
    required this.communityKeyword,
    required this.roomKeyword,
    required this.imagePath,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'communityKeyword': communityKeyword,
        'roomKeyword': roomKeyword,
        'imagePath': imagePath,
      };

  factory FloorPlanItem.fromJson(Map<String, dynamic> json) => FloorPlanItem(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        communityKeyword: json['communityKeyword']?.toString() ?? '',
        roomKeyword: json['roomKeyword']?.toString() ?? '',
        imagePath: json['imagePath']?.toString() ?? '',
      );
}

class DealRecord {
  final String id;
  final String community;
  final String roomInfo;
  final String area;
  final String totalPrice;
  final String unitPrice;
  final String dealDate;
  final String note;

  DealRecord({
    required this.id,
    required this.community,
    required this.roomInfo,
    required this.area,
    required this.totalPrice,
    required this.unitPrice,
    required this.dealDate,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'community': community,
        'roomInfo': roomInfo,
        'area': area,
        'totalPrice': totalPrice,
        'unitPrice': unitPrice,
        'dealDate': dealDate,
        'note': note,
      };

  factory DealRecord.fromJson(Map<String, dynamic> json) => DealRecord(
        id: json['id']?.toString() ?? '',
        community: json['community']?.toString() ?? '',
        roomInfo: json['roomInfo']?.toString() ?? '',
        area: json['area']?.toString() ?? '',
        totalPrice: json['totalPrice']?.toString() ?? '',
        unitPrice: json['unitPrice']?.toString() ?? '',
        dealDate: json['dealDate']?.toString() ?? '',
        note: json['note']?.toString() ?? '',
      );
}

class HighIntentLeadRef {
  final ContactListGroup listGroup;
  final int customerIndex;
  final Customer customer;

  HighIntentLeadRef({
    required this.listGroup,
    required this.customerIndex,
    required this.customer,
  });
}

// ==================== 主容器 ====================

class MainShellPage extends StatefulWidget {
  const MainShellPage({super.key});

  @override
  State<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends State<MainShellPage>
    with WidgetsBindingObserver {
  int _tabIndex = 0;

  List<ContactListGroup> contactLists = [];
  String activeListId = '';
  List<FloorPlanItem> floorPlans = [];
  List<DealRecord> dealRecords = [];

  // 外呼与挂断双保险状态位
  bool isCalling = false;
  bool _hasLeftAppForCall = false;
  bool _pendingRatingSheet = false;
  bool _isAppResumed = true;
  bool _isRatingSheetOpen = false;

  bool isCountingDown = false;
  int countdownSeconds = 3;
  Timer? _countdownTimer;
  StreamSubscription<PhoneState>? _phoneStateSub;

  String searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  final List<RatingOption> ratingOptions = const [
    RatingOption(score: 1, label: '1 · 空号剔除', color: Colors.red),
    RatingOption(score: 2, label: '2 · 拒接/未通', color: Colors.blueGrey),
    RatingOption(score: 3, label: '3 · 无意向', color: Colors.grey),
    RatingOption(score: 4, label: '4 · 犹豫再联系', color: Colors.orange),
    RatingOption(score: 5, label: '5 · 一般意向', color: Colors.blue),
    RatingOption(score: 6, label: '6 · 较强意向', color: Colors.teal),
    RatingOption(score: 7, label: '7 · 极高诚意', color: Colors.green),
  ];

  ContactListGroup? get activeList {
    if (contactLists.isEmpty) return null;
    for (final g in contactLists) {
      if (g.id == activeListId) return g;
    }
    return contactLists.first;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAllData();
    _initPermissionsAndListener();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _phoneStateSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  // ==================== App 前后台切换监听（兜底对方挂断） ====================
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _isAppResumed = false;
      if (isCalling) {
        _hasLeftAppForCall = true;
      }
    } else if (state == AppLifecycleState.resumed) {
      _isAppResumed = true;
      if (_pendingRatingSheet) {
        _triggerRatingSheetSafely();
      } else if (isCalling && _hasLeftAppForCall) {
        Future.delayed(const Duration(milliseconds: 350), () {
          if (mounted && isCalling && _hasLeftAppForCall && _isAppResumed) {
            _triggerRatingSheetSafely();
          }
        });
      }
    }
  }

  void _triggerRatingSheetSafely() {
    if (_isRatingSheetOpen) return;
    setState(() {
      isCalling = false;
      _hasLeftAppForCall = false;
      _pendingRatingSheet = false;
    });
    _showRatingSheet();
  }

  String _nowFormatted() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final h = now.hour.toString().padLeft(2, '0');
    final min = now.minute.toString().padLeft(2, '0');
    return '$m-$d $h:$min';
  }

  String _formatDateTime(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$m月$d日 $h:$min';
  }

  // ==================== 本地持久化与历史版本自动兼容 ====================

  Future<void> _loadAllData() async {
    final prefs = await SharedPreferences.getInstance();

    final loadedLists = <ContactListGroup>[];
    final rawLists = prefs.getString('v2_contact_lists');
    if (rawLists != null && rawLists.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLists);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map) {
              loadedLists
                  .add(ContactListGroup.fromJson(Map<String, dynamic>.from(e)));
            }
          }
        }
      } catch (_) {}
    }

    // 检查并兼容迁移 V1 旧版本缓存数据（customers_json）
    final legacyMigrated = prefs.getBool('v1_legacy_migrated') ?? false;
    final legacyJson = prefs.getString('customers_json');
    if (!legacyMigrated && legacyJson != null && legacyJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(legacyJson);
        if (decoded is List) {
          final legacyCustomers = <Customer>[];
          for (final e in decoded) {
            if (e is Map) {
              final c = Customer.fromJson(Map<String, dynamic>.from(e));
              if (c.phones.isNotEmpty) legacyCustomers.add(c);
            }
          }
          if (legacyCustomers.isNotEmpty &&
              !loadedLists.any((g) => g.id == 'legacy_v1_group')) {
            loadedLists.add(ContactListGroup(
              id: 'legacy_v1_group',
              name: '旧版联系表(自动迁移)',
              customers: legacyCustomers,
              currentIndex: prefs.getInt('current_index') ?? 0,
              removedCount: prefs.getInt('removed_count') ?? 0,
            ));
          }
        }
        await prefs.setBool('v1_legacy_migrated', true);
      } catch (_) {}
    }

    contactLists = loadedLists;
    activeListId = prefs.getString('v2_active_list_id') ?? '';
    if (contactLists.isNotEmpty &&
        !contactLists.any((g) => g.id == activeListId)) {
      activeListId = contactLists.first.id;
    }

    final loadedPlans = <FloorPlanItem>[];
    final rawPlans = prefs.getString('v2_floor_plans');
    if (rawPlans != null && rawPlans.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPlans);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map) {
              loadedPlans
                  .add(FloorPlanItem.fromJson(Map<String, dynamic>.from(e)));
            }
          }
        }
      } catch (_) {}
    }
    floorPlans = loadedPlans;

    final loadedDeals = <DealRecord>[];
    final rawDeals = prefs.getString('v2_deal_records');
    if (rawDeals != null && rawDeals.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawDeals);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map) {
              loadedDeals
                  .add(DealRecord.fromJson(Map<String, dynamic>.from(e)));
            }
          }
        }
      } catch (_) {}
    }
    dealRecords = loadedDeals;

    await _saveAllData();
    if (mounted) setState(() {});
  }

  Future<void> _saveAllData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('v2_schema_version', kSchemaVersion);
    await prefs.setString(
      'v2_contact_lists',
      jsonEncode(contactLists.map((e) => e.toJson()).toList()),
    );
    await prefs.setString('v2_active_list_id', activeListId);
    await prefs.setString(
      'v2_floor_plans',
      jsonEncode(floorPlans.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      'v2_deal_records',
      jsonEncode(dealRecords.map((e) => e.toJson()).toList()),
    );
  }

  // ==================== 系统升级、全量备份与版本兼容工具 ====================

  Future<int> _scanAndMigrateLegacyCache() async {
    final prefs = await SharedPreferences.getInstance();
    int migratedCount = 0;

    final legacyJson = prefs.getString('customers_json');
    if (legacyJson != null && legacyJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(legacyJson);
        if (decoded is List) {
          final legacyCustomers = <Customer>[];
          for (final e in decoded) {
            if (e is Map) {
              final c = Customer.fromJson(Map<String, dynamic>.from(e));
              if (c.phones.isNotEmpty) legacyCustomers.add(c);
            }
          }
          if (legacyCustomers.isNotEmpty) {
            final existingIdx =
                contactLists.indexWhere((g) => g.id == 'legacy_v1_group');
            if (existingIdx == -1) {
              contactLists.add(ContactListGroup(
                id: 'legacy_v1_group',
                name: '旧版联系表(迁移恢复)',
                customers: legacyCustomers,
                currentIndex: prefs.getInt('current_index') ?? 0,
                removedCount: prefs.getInt('removed_count') ?? 0,
              ));
              migratedCount = legacyCustomers.length;
            } else {
              final targetGroup = contactLists[existingIdx];
              final existingKeys = targetGroup.customers
                  .map((c) => '${c.address}|${c.phones.join(",")}')
                  .toSet();
              for (final item in legacyCustomers) {
                final key = '${item.address}|${item.phones.join(",")}';
                if (!existingKeys.contains(key)) {
                  targetGroup.customers.add(item);
                  existingKeys.add(key);
                  migratedCount++;
                }
              }
            }
          }
        }
        await prefs.setBool('v1_legacy_migrated', true);
      } catch (_) {}
    }

    if (contactLists.isNotEmpty &&
        !contactLists.any((g) => g.id == activeListId)) {
      activeListId = contactLists.first.id;
    }
    await _saveAllData();
    if (mounted) setState(() {});
    return migratedCount;
  }

  Future<void> _exportFullBackupJson() async {
    final backupPayload = {
      'app': 'quickCall',
      'appVersion': kAppVersion,
      'schemaVersion': kSchemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'activeListId': activeListId,
      'contactLists': contactLists.map((e) => e.toJson()).toList(),
      'floorPlans': floorPlans.map((e) => e.toJson()).toList(),
      'dealRecords': dealRecords.map((e) => e.toJson()).toList(),
    };

    final dir = await getTemporaryDirectory();
    final filePath =
        '${dir.path}/外呼助手全量备份_v${kAppVersion}_${DateTime.now().millisecondsSinceEpoch}.json';
    await File(filePath).writeAsString(jsonEncode(backupPayload));
    await Share.shareXFiles(
      [XFile(filePath)],
      text: '智能外呼助手全量数据备份（升级重装后可一键恢复）',
    );
  }

  Future<void> _importFullBackupJson() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (result == null || result.files.single.path == null) return;

    try {
      final rawText = await File(result.files.single.path!).readAsString();
      final decoded = jsonDecode(rawText);

      int importedCustomers = 0;
      int importedDeals = 0;

      setState(() {
        if (decoded is Map) {
          // V2 全量备份文件
          if (decoded['contactLists'] is List) {
            for (final item in (decoded['contactLists'] as List)) {
              if (item is Map) {
                final incomingGroup =
                    ContactListGroup.fromJson(Map<String, dynamic>.from(item));
                final existIdx = contactLists
                    .indexWhere((g) => g.name == incomingGroup.name);
                if (existIdx == -1) {
                  contactLists.add(incomingGroup);
                  importedCustomers += incomingGroup.customers.length;
                } else {
                  final target = contactLists[existIdx];
                  final existingKeys = target.customers
                      .map((c) => '${c.address}|${c.phones.join(",")}')
                      .toSet();
                  for (final c in incomingGroup.customers) {
                    final key = '${c.address}|${c.phones.join(",")}';
                    if (!existingKeys.contains(key)) {
                      target.customers.add(c);
                      existingKeys.add(key);
                      importedCustomers++;
                    }
                  }
                }
              }
            }
          }

          if (decoded['dealRecords'] is List) {
            final existDealKeys = dealRecords
                .map((d) => '${d.community}|${d.roomInfo}|${d.totalPrice}')
                .toSet();
            for (final item in (decoded['dealRecords'] as List)) {
              if (item is Map) {
                final d = DealRecord.fromJson(Map<String, dynamic>.from(item));
                final key = '${d.community}|${d.roomInfo}|${d.totalPrice}';
                if (!existDealKeys.contains(key)) {
                  dealRecords.add(d);
                  existDealKeys.add(key);
                  importedDeals++;
                }
              }
            }
          }

          if (decoded['floorPlans'] is List) {
            for (final item in (decoded['floorPlans'] as List)) {
              if (item is Map) {
                final fp =
                    FloorPlanItem.fromJson(Map<String, dynamic>.from(item));
                if (fp.imagePath.isNotEmpty &&
                    File(fp.imagePath).existsSync() &&
                    !floorPlans.any((f) => f.id == fp.id)) {
                  floorPlans.add(fp);
                }
              }
            }
          }
        } else if (decoded is List) {
          // 兼容直接导出的 V1 纯客户数组 JSON
          final v1Customers = <Customer>[];
          for (final item in decoded) {
            if (item is Map) {
              final c = Customer.fromJson(Map<String, dynamic>.from(item));
              if (c.phones.isNotEmpty) v1Customers.add(c);
            }
          }
          if (v1Customers.isNotEmpty) {
            contactLists.add(ContactListGroup(
              id: 'backup_v1_${DateTime.now().millisecondsSinceEpoch}',
              name: '旧版备份恢复(${v1Customers.length}条)',
              customers: v1Customers,
            ));
            importedCustomers += v1Customers.length;
          }
        }

        if (contactLists.isNotEmpty &&
            !contactLists.any((g) => g.id == activeListId)) {
          activeListId = contactLists.first.id;
        }
      });

      await _saveAllData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '恢复成功：新增 $importedCustomers 条客户记录、$importedDeals 条成交记录'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('备份文件格式无法识别，请确认选择正确的 .json 文件')),
      );
    }
  }

  void _showSystemUpgradeSheet() {
    bool isChecking = false;
    bool isDownloading = false;
    double downloadProgress = 0.0;
    String statusText = '点击下方按钮检查 GitHub 仓库最新安装包';
    String? latestVersionTag;
    String? releaseBody;
    String? apkUrl;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> checkGithubRelease() async {
            setSheetState(() {
              isChecking = true;
              statusText = '正在连接 GitHub 检查最新版本...';
              apkUrl = null;
            });

            final client = HttpClient();
            client.connectionTimeout = const Duration(seconds: 10);
            try {
              final uri = Uri.parse(
                  'https://api.github.com/repos/$kGithubRepo/releases/latest');
              final req = await client.getUrl(uri);
              req.headers.set('User-Agent', 'quickCall-Android-App');
              req.headers.set('Accept', 'application/vnd.github+json');
              final resp = await req.close();

              if (resp.statusCode == 200) {
                final bodyStr = await resp.transform(utf8.decoder).join();
                final data = jsonDecode(bodyStr);
                if (data is Map) {
                  final tag = data['tag_name']?.toString() ?? '';
                  final notes = data['body']?.toString() ?? '';
                  String? foundApk;
                  if (data['assets'] is List) {
                    for (final asset in (data['assets'] as List)) {
                      if (asset is Map) {
                        final name = asset['name']?.toString() ?? '';
                        if (name.toLowerCase().endsWith('.apk')) {
                          foundApk =
                              asset['browser_download_url']?.toString();
                          break;
                        }
                      }
                    }
                  }
                  setSheetState(() {
                    latestVersionTag = tag;
                    releaseBody = notes;
                    apkUrl = foundApk;
                    statusText = foundApk != null
                        ? '发现新版本 $tag，可直接下载安装'
                        : '发现版本 $tag（未附带 APK 附件，请前往 Actions 下载）';
                  });
                }
              } else if (resp.statusCode == 404) {
                setSheetState(() {
                  statusText =
                      '当前仓库暂未发布正式 Release，请从 GitHub Actions 下载最新编译的 APK 包';
                });
              } else {
                setSheetState(() {
                  statusText = '检查失败（状态码 ${resp.statusCode}），请检查网络后重试';
                });
              }
            } catch (_) {
              setSheetState(() {
                statusText = '连接 GitHub 超时，请确认手机网络可访问 GitHub 或复制链接到浏览器打开';
              });
            } finally {
              client.close();
              setSheetState(() => isChecking = false);
            }
          }

          Future<void> downloadAndShareApk(String url) async {
            setSheetState(() {
              isDownloading = true;
              downloadProgress = 0.0;
              statusText = '正在下载最新安装包...';
            });

            final client = HttpClient();
            try {
              final req = await client.getUrl(Uri.parse(url));
              req.headers.set('User-Agent', 'quickCall-Android-App');
              final resp = await req.close();
              final totalBytes = resp.contentLength;

              final dir = await getTemporaryDirectory();
              final savePath =
                  '${dir.path}/quickCall_${latestVersionTag ?? "latest"}.apk';
              final sink = File(savePath).openWrite();

              int received = 0;
              await for (final chunk in resp) {
                sink.add(chunk);
                received += chunk.length;
                if (totalBytes > 0) {
                  setSheetState(() {
                    downloadProgress = received / totalBytes;
                  });
                }
              }
              await sink.close();

              setSheetState(() {
                isDownloading = false;
                statusText = '下载完成！请在弹出的系统菜单中选择应用安装器进行安装';
              });

              await Share.shareXFiles(
                [XFile(savePath)],
                text: '智能外呼助手最新安装包',
              );
            } catch (_) {
              setSheetState(() {
                isDownloading = false;
                statusText = '安装包下载中断，建议点击下方「复制下载链接」用手机浏览器下载';
              });
            } finally {
              client.close();
            }
          }

          final totalCustomers = contactLists.fold<int>(
              0, (sum, g) => sum + g.customers.length);

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.system_update,
                          color: Color(0xFF2563EB), size: 24),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '系统升级与旧版数据兼容',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          '当前 v$kAppVersion',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 1. 在线更新区域
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(statusText,
                            style: const TextStyle(fontSize: 13)),
                        if (releaseBody != null &&
                            releaseBody!.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            releaseBody!,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54),
                          ),
                        ],
                        if (isDownloading) ...[
                          const SizedBox(height: 10),
                          LinearProgressIndicator(
                              value: downloadProgress > 0
                                  ? downloadProgress
                                  : null),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: (isChecking || isDownloading)
                                    ? null
                                    : checkGithubRelease,
                                icon: const Icon(Icons.refresh, size: 18),
                                label: Text(
                                    isChecking ? '检查中...' : '检查新版本'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: () {
                                final targetUrl = apkUrl ??
                                    'https://github.com/$kGithubRepo/actions';
                                Clipboard.setData(
                                    ClipboardData(text: targetUrl));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('已复制下载地址，可粘贴到手机浏览器下载')),
                                );
                              },
                              icon: const Icon(Icons.copy, size: 16),
                              label: const Text('复制下载链接'),
                            ),
                          ],
                        ),
                        if (apkUrl != null && !isDownloading) ...[
                          const SizedBox(height: 8),
                          FilledButton.tonalIcon(
                            onPressed: () => downloadAndShareApk(apkUrl!),
                            icon: const Icon(Icons.download),
                            label: Text('立即下载 $latestVersionTag 安装包'),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // 2. 旧版数据兼容与跨版本备份区域
                  const Text(
                    '旧版本数据兼容与跨版本迁移',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '当前本地共存储 ${contactLists.length} 张联系表（$totalCustomers 位客户）、${floorPlans.length} 张户型图、${dealRecords.length} 条成交记录。',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final count = await _scanAndMigrateLegacyCache();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(count > 0
                              ? '兼容迁移完成：从旧版缓存恢复了 $count 条客户数据'
                              : '数据兼容性检查通过，所有历史数据均已处于最新结构'),
                        ),
                      );
                    },
                    icon: const Icon(Icons.sync_alt, size: 18),
                    label: const Text('一键扫描并兼容合并旧版数据'),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _exportFullBackupJson,
                          icon: const Icon(Icons.backup_outlined, size: 18),
                          label: const Text('导出全量备份'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _importFullBackupJson();
                          },
                          icon: const Icon(Icons.restore_page_outlined,
                              size: 18),
                          label: const Text('从备份恢复'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ==================== 通话状态流监听 ====================

  Future<void> _initPermissionsAndListener() async {
    await [Permission.phone].request();
    _phoneStateSub = PhoneState.stream.listen((PhoneState state) {
      if (state.status == PhoneStateStatus.CALL_ENDED && isCalling) {
        if (_isAppResumed) {
          _triggerRatingSheetSafely();
        } else {
          setState(() {
            isCalling = false;
            _hasLeftAppForCall = false;
            _pendingRatingSheet = true;
          });
        }
      }
    });
  }

  // ==================== 智能匹配逻辑（户型图 & 同户型成交） ====================

  String _extractRoomSuffix(String address) {
    final match = RegExp(r'(\d{2})\s*室').firstMatch(address);
    if (match != null) {
      return '${match.group(1)}室';
    }
    return '';
  }

  List<String> _extractCommunityTokens(String address) {
    final tokens = <String>[];
    final knownMap = {
      '银霄路100弄': '浦东世纪花园1期',
      '银霄路100号': '浦东世纪花园1期',
      '浦东世纪花园1期': '银霄路100弄',
      '银霄路39弄': '浦东世纪花园2期',
      '银霄路39号': '浦东世纪花园2期',
      '浦东世纪花园2期': '银霄路39弄',
      '白杨路199弄': '大唐盛世花园1期',
      '大唐盛世花园1期': '白杨路199弄',
      '樱花路801弄': '大唐盛世花园2期',
      '大唐盛世花园2期': '樱花路801弄',
      '樱花路802弄': '大唐盛世花园3期',
      '大唐盛世花园3期': '樱花路802弄',
    };
    for (final entry in knownMap.entries) {
      if (address.contains(entry.key)) {
        tokens.add(entry.key);
        tokens.add(entry.value);
      }
    }
    final roadMatch = RegExp(r'([\u4e00-\u9fa5]+路\d+[弄号])').firstMatch(address);
    if (roadMatch != null) {
      tokens.add(roadMatch.group(1)!);
    }
    return tokens.toSet().toList();
  }

  List<FloorPlanItem> _matchFloorPlansForCustomer(Customer c) {
    if (floorPlans.isEmpty) return [];
    final results = <FloorPlanItem>[];

    if (c.customFloorPlanId != null) {
      for (final fp in floorPlans) {
        if (fp.id == c.customFloorPlanId) results.add(fp);
      }
    }

    final addrTokens = _extractCommunityTokens(c.address);
    final roomSuffix = _extractRoomSuffix(c.address);

    for (final fp in floorPlans) {
      if (results.any((r) => r.id == fp.id)) continue;
      final commKw = fp.communityKeyword.trim();
      final roomKw = fp.roomKeyword.trim();

      bool commMatched = commKw.isEmpty ||
          c.address.contains(commKw) ||
          addrTokens.any((t) => t.contains(commKw) || commKw.contains(t));

      if (!commMatched) continue;

      if (roomKw.isEmpty) {
        results.add(fp);
      } else if (c.address.contains(roomKw) ||
          (roomSuffix.isNotEmpty && roomKw.contains(roomSuffix))) {
        results.add(fp);
      }
    }
    return results;
  }

  List<DealRecord> _matchDealsForCustomer(Customer c) {
    if (dealRecords.isEmpty) return [];
    final addrTokens = _extractCommunityTokens(c.address);
    final roomSuffix = _extractRoomSuffix(c.address);
    final matchedPlans = _matchFloorPlansForCustomer(c);
    final planTitles = matchedPlans.map((p) => p.title).toList();

    final exactLayoutDeals = <DealRecord>[];
    final sameCommunityDeals = <DealRecord>[];

    for (final d in dealRecords) {
      bool commMatch = addrTokens.any(
            (t) => d.community.contains(t) || t.contains(d.community),
          ) ||
          (d.community.isNotEmpty && c.address.contains(d.community));

      if (!commMatch) continue;

      bool layoutMatch = false;
      if (roomSuffix.isNotEmpty && d.roomInfo.contains(roomSuffix)) {
        layoutMatch = true;
      }
      if (planTitles.any((pt) => pt.isNotEmpty && d.roomInfo.contains(pt))) {
        layoutMatch = true;
      }

      if (layoutMatch) {
        exactLayoutDeals.add(d);
      } else {
        sameCommunityDeals.add(d);
      }
    }

    return exactLayoutDeals.isNotEmpty ? exactLayoutDeals : sameCommunityDeals;
  }

  // ==================== Excel 导入（支持多Sheet + 追加续接 / 新建联系表） ====================

  Future<void> _importExcelFlow() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
    if (result == null || result.files.single.path == null) return;

    final file = File(result.files.single.path!);
    final fileName = result.files.single.name
        .replaceAll(RegExp(r'\.xlsx$', caseSensitive: false), '');
    final bytes = file.readAsBytesSync();
    final excel = Excel.decodeBytes(bytes);

    final validSheets = <String>[];
    for (final key in excel.tables.keys) {
      final s = excel.tables[key];
      if (s != null && s.rows.isNotEmpty && key != '总览统计') {
        validSheets.add(key);
      }
    }
    if (validSheets.isEmpty && excel.tables.keys.isNotEmpty) {
      validSheets.addAll(excel.tables.keys);
    }
    if (validSheets.isEmpty || !mounted) return;

    String selectedSheet = validSheets.first;
    if (validSheets.length > 1) {
      final picked = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('选择要导入的小区工作表'),
          children: validSheets
              .map(
                (sName) => SimpleDialogOption(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  onPressed: () => Navigator.pop(ctx, sName),
                  child: Row(
                    children: [
                      const Icon(Icons.table_chart,
                          color: Color(0xFF2563EB), size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '$sName (${(excel.tables[sName]?.rows.length ?? 1) - 1} 条)',
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      );
      if (picked == null) return;
      selectedSheet = picked;
    }

    final sheet = excel.tables[selectedSheet];
    if (sheet == null || sheet.rows.isEmpty || !mounted) return;

    final headers = sheet.rows.first
        .map((c) => c?.value?.toString().trim() ?? '')
        .toList();

    int phoneCol = headers.indexWhere(
        (h) => h.contains('电话') || h.contains('手机') || h.contains('号码'));
    int nameCol = headers.indexWhere(
        (h) => h.contains('姓名') || h.contains('名字') || h.contains('客户'));
    int addrCol = headers.indexWhere(
        (h) => h.contains('地址') || h.contains('小区') || h.contains('位置'));
    int noteCol = headers.indexWhere(
        (h) => h.contains('备注') || h.contains('记录') || h.contains('跟进'));

    final defaultListName =
        selectedSheet == 'Sheet1' ? fileName : selectedSheet;

    await _showImportOptionsDialog(
      defaultListName: defaultListName,
      headers: headers,
      sheet: sheet,
      initPhone: phoneCol == -1 ? 0 : phoneCol,
      initName: nameCol == -1 ? 0 : nameCol,
      initAddr: addrCol == -1 ? 0 : addrCol,
      initNote: noteCol,
    );
  }

  Future<void> _showImportOptionsDialog({
    required String defaultListName,
    required List<String> headers,
    required Sheet sheet,
    required int initPhone,
    required int initName,
    required int initAddr,
    required int initNote,
  }) async {
    int pCol = initPhone;
    int nCol = initName;
    int aCol = initAddr;
    int rCol = initNote;
    bool appendToCurrent = false;
    final nameController = TextEditingController(text: defaultListName);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('导入设置与字段映射'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (activeList != null) ...[
                  const Text('导入方式',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 6),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('新建联系表')),
                      ButtonSegment(value: true, label: Text('续接到当前表')),
                    ],
                    selected: {appendToCurrent},
                    onSelectionChanged: (val) =>
                        setDialogState(() => appendToCurrent = val.first),
                  ),
                  const SizedBox(height: 12),
                ],
                if (!appendToCurrent) ...[
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: '新联系表名称',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                ] else if (activeList != null) ...[
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '将自动续接到「${activeList!.name}」末尾（自动跳过重复地址号码）',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF1E40AF)),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                _buildDropdown('电话号码列', headers, pCol,
                    (v) => setDialogState(() => pCol = v!)),
                _buildDropdown('客户姓名列', headers, nCol,
                    (v) => setDialogState(() => nCol = v!)),
                _buildDropdown('客户地址列', headers, aCol,
                    (v) => setDialogState(() => aCol = v!)),
                _buildOptionalDropdown('原表备注列', headers, rCol,
                    (v) => setDialogState(() => rCol = v!)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final loaded = <Customer>[];
                final dataRows = sheet.rows.skip(1).toList();
                for (int i = 0; i < dataRows.length; i++) {
                  final row = dataRows[i];
                  final rawPhoneStr =
                      (pCol < row.length ? row[pCol]?.value?.toString() : '')
                              ?.trim() ??
                          '';
                  final extractedPhones = RegExp(r'\d{7,15}')
                      .allMatches(rawPhoneStr)
                      .map((m) => m.group(0)!)
                      .toSet()
                      .toList();
                  if (extractedPhones.isEmpty) continue;

                  final cName =
                      (nCol < row.length ? row[nCol]?.value?.toString() : '')
                              ?.trim() ??
                          '未知客户';
                  final cAddr =
                      (aCol < row.length ? row[aCol]?.value?.toString() : '')
                              ?.trim() ??
                          '-';
                  final initNotes = <LeadNote>[];
                  if (rCol >= 0 && rCol < row.length) {
                    final noteStr = row[rCol]?.value?.toString().trim() ?? '';
                    if (noteStr.isNotEmpty) {
                      initNotes.add(LeadNote(time: '导入备注', content: noteStr));
                    }
                  }

                  loaded.add(Customer(
                    id: '${DateTime.now().microsecondsSinceEpoch}_$i',
                    phones: extractedPhones,
                    name: cName.isEmpty ? '未知客户' : cName,
                    address: cAddr.isEmpty ? '-' : cAddr,
                    notes: initNotes,
                  ));
                }

                setState(() {
                  if (appendToCurrent && activeList != null) {
                    final existingKeys = activeList!.customers
                        .map((c) => '${c.address}|${c.phones.join(",")}')
                        .toSet();
                    int added = 0;
                    for (final item in loaded) {
                      final key = '${item.address}|${item.phones.join(",")}';
                      if (!existingKeys.contains(key)) {
                        activeList!.customers.add(item);
                        existingKeys.add(key);
                        added++;
                      }
                    }
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已续接追加 $added 条新客户记录')),
                    );
                  } else {
                    final newGroup = ContactListGroup(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      name: nameController.text.trim().isEmpty
                          ? defaultListName
                          : nameController.text.trim(),
                      customers: loaded,
                    );
                    contactLists.add(newGroup);
                    activeListId = newGroup.id;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text(
                              '已新建联系表「${newGroup.name}」（共 ${loaded.length} 条）')),
                    );
                  }
                });
                _saveAllData();
                Navigator.pop(ctx);
              },
              child: const Text('确认导入'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDropdown(
    String label,
    List<String> headers,
    int value,
    ValueChanged<int?> onChanged,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 13)),
        DropdownButton<int>(
          value: value,
          items: List.generate(
            headers.length,
            (i) => DropdownMenuItem(
              value: i,
              child: Text(headers[i].isEmpty ? '第${i + 1}列' : headers[i]),
            ),
          ),
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildOptionalDropdown(
    String label,
    List<String> headers,
    int value,
    ValueChanged<int?> onChanged,
  ) {
    final items = <DropdownMenuItem<int>>[
      const DropdownMenuItem(value: -1, child: Text('不导入')),
      ...List.generate(
        headers.length,
        (i) => DropdownMenuItem(
          value: i,
          child: Text(headers[i].isEmpty ? '第${i + 1}列' : headers[i]),
        ),
      ),
    ];
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 13)),
        DropdownButton<int>(
          value: value,
          items: items,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Future<void> _exportCurrentListExcel() async {
    final group = activeList;
    if (group == null || group.customers.isEmpty) return;

    final excel = Excel.createExcel();
    final sheet = excel[group.name];
    excel.delete('Sheet1');

    sheet.appendRow([
      TextCellValue('客户姓名'),
      TextCellValue('有效电话'),
      TextCellValue('地址'),
      TextCellValue('意向评分(2-7)'),
      TextCellValue('回拨提醒时间'),
      TextCellValue('线索跟进记录'),
    ]);

    for (final c in group.customers) {
      final notesStr =
          c.notes.map((n) => '[${n.time}] ${n.content}').join('；');
      sheet.appendRow([
        TextCellValue(c.name),
        TextCellValue(c.phones.join(' / ')),
        TextCellValue(c.address),
        TextCellValue(c.rating?.toString() ?? '未拨打'),
        TextCellValue(c.reminderDateTime != null
            ? _formatDateTime(c.reminderDateTime!)
            : ''),
        TextCellValue(notesStr),
      ]);
    }

    final dir = await getTemporaryDirectory();
    final filePath =
        '${dir.path}/${group.name}_外呼结果_${DateTime.now().millisecondsSinceEpoch}.xlsx';
    final bytes = excel.encode();
    if (bytes != null) {
      await File(filePath).writeAsBytes(bytes);
      await Share.shareXFiles([XFile(filePath)],
          text: '${group.name} - 外呼与线索跟进结果');
    }
  }