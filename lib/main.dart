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

const String kAppVersion = '2.2.0';
const int kSchemaVersion = 2;
const String kGithubRepo = 'mosyuchang/quickCall';
const double kQueueItemExtent = 76.0;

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

// ==================== 数据模型 ====================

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
  final ScrollController _queueScrollController = ScrollController();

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
    _queueScrollController.dispose();
    super.dispose();
  }

  // ==================== 列表自动滚动居中核心方法 ====================
  void _scrollToCustomerIndex(int targetIndex, {bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_queueScrollController.hasClients) return;
      final group = activeList;
      if (group == null || group.customers.isEmpty) return;

      final safeIndex = targetIndex.clamp(0, group.customers.length - 1);
      final viewportHeight = _queueScrollController.position.viewportDimension;
      final maxScroll = _queueScrollController.position.maxScrollExtent;

      final itemCenterOffset =
          safeIndex * kQueueItemExtent + (kQueueItemExtent / 2);
      final targetOffset =
          (itemCenterOffset - viewportHeight / 2).clamp(0.0, maxScroll);

      if (jump) {
        _queueScrollController.jumpTo(targetOffset);
      } else {
        _queueScrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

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

  // ==================== 本地持久化与历史版本兼容 ====================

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
    if (mounted) {
      setState(() {});
      if (activeList != null && activeList!.customers.isNotEmpty) {
        _scrollToCustomerIndex(activeList!.currentIndex, jump: true);
      }
    }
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

  // ==================== 系统升级与数据迁移工具 ====================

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
      if (activeList != null && activeList!.customers.isNotEmpty) {
        _scrollToCustomerIndex(activeList!.currentIndex);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '恢复成功：新增 $importedCustomers 条客户记录、$importedDeals 条成交记录'),
        ),
      );
    } catch (_) {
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
                if (activeList != null && activeList!.customers.isNotEmpty) {
                  _scrollToCustomerIndex(activeList!.currentIndex, jump: true);
                }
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

  // ==================== 外呼、挂断评价与线索记录 ====================

  Future<void> _dialCustomer(ContactListGroup group, int index) async {
    if (index < 0 || index >= group.customers.length) return;
    final phone = group.customers[index].activePhone;
    if (phone.isEmpty) return;

    setState(() {
      activeListId = group.id;
      group.currentIndex = index;
      isCalling = true;
      _hasLeftAppForCall = false;
      _pendingRatingSheet = false;
      isCountingDown = false;
      _tabIndex = 0;
    });
    _saveAllData();
    _scrollToCustomerIndex(index);
    await FlutterPhoneDirectCaller.callNumber(phone);
  }

  void _showRatingSheet() {
    final group = activeList;
    if (group == null || group.currentIndex >= group.customers.length) return;
    final current = group.customers[group.currentIndex];

    _isRatingSheetOpen = true;
    final noteController = TextEditingController();
    int reminderPresetHours = 24;
    DateTime? customReminderDt;

    final quickTags = ['诚意急售', '价格可谈', '报价偏高', '在出租', '年底考虑', '加微信发资料'];

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '通话结束 · 标记与线索：${current.name}',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  '${current.address}  |  ${current.activePhone}',
                  style: const TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: quickTags.map((tag) {
                    return ActionChip(
                      label: Text(tag, style: const TextStyle(fontSize: 12)),
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        final old = noteController.text.trim();
                        noteController.text = old.isEmpty ? tag : '$old；$tag';
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteController,
                  decoration: const InputDecoration(
                    hintText: '输入本次沟通线索（如：心理价位、付款要求、看房时间）',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.alarm, size: 16, color: Color(0xFF2563EB)),
                    const SizedBox(width: 4),
                    const Text('5-7分回拨提醒：',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600)),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildReminderChip(
                                '2小时后',
                                2,
                                reminderPresetHours,
                                (v) => setSheetState(
                                    () => reminderPresetHours = v)),
                            _buildReminderChip(
                                '明天此时',
                                24,
                                reminderPresetHours,
                                (v) => setSheetState(
                                    () => reminderPresetHours = v)),
                            _buildReminderChip(
                                '3天后',
                                72,
                                reminderPresetHours,
                                (v) => setSheetState(
                                    () => reminderPresetHours = v)),
                            ChoiceChip(
                              label: Text(
                                reminderPresetHours == -1 &&
                                        customReminderDt != null
                                    ? _formatDateTime(customReminderDt!)
                                    : '自定义',
                                style: const TextStyle(fontSize: 11),
                              ),
                              selected: reminderPresetHours == -1,
                              onSelected: (_) async {
                                final picked = await _pickCustomDateTime(ctx);
                                if (picked != null) {
                                  setSheetState(() {
                                    reminderPresetHours = -1;
                                    customReminderDt = picked;
                                  });
                                }
                              },
                            ),
                            _buildReminderChip(
                                '不提醒',
                                0,
                                reminderPresetHours,
                                (v) => setSheetState(
                                    () => reminderPresetHours = v)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: ratingOptions.map((opt) {
                    return SizedBox(
                      width: (MediaQuery.of(ctx).size.width - 50) / 2,
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          backgroundColor: opt.color.withOpacity(0.12),
                          foregroundColor: opt.color,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        onPressed: () {
                          DateTime? finalReminder;
                          if (opt.score >= 5) {
                            if (reminderPresetHours == -1) {
                              finalReminder = customReminderDt;
                            } else if (reminderPresetHours > 0) {
                              finalReminder = DateTime.now()
                                  .add(Duration(hours: reminderPresetHours));
                            }
                          }
                          Navigator.pop(ctx);
                          _handleRatingResult(
                            score: opt.score,
                            noteText: noteController.text.trim(),
                            reminderTime: finalReminder,
                          );
                        },
                        child: Text(
                          opt.label,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      _isRatingSheetOpen = false;
    });
  }

  Widget _buildReminderChip(
    String label,
    int value,
    int currentVal,
    ValueChanged<int> onSelect,
  ) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 11)),
        selected: currentVal == value,
        onSelected: (_) => onSelect(value),
      ),
    );
  }

  Future<DateTime?> _pickCustomDateTime(BuildContext context) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !context.mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 10, minute: 0),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  void _handleRatingResult({
    required int score,
    required String noteText,
    DateTime? reminderTime,
  }) {
    final group = activeList;
    if (group == null || group.currentIndex >= group.customers.length) return;
    final current = group.customers[group.currentIndex];

    setState(() {
      if (noteText.isNotEmpty) {
        current.notes.insert(
          0,
          LeadNote(time: _nowFormatted(), content: noteText),
        );
      }

      if (score == 1) {
        current.phones.removeAt(current.currentPhoneIndex);
        group.removedCount++;
        if (current.phones.isEmpty) {
          group.customers.removeAt(group.currentIndex);
        } else if (current.currentPhoneIndex >= current.phones.length) {
          current.currentPhoneIndex = 0;
          group.currentIndex++;
        }
      } else if (score == 2) {
        if (current.currentPhoneIndex + 1 < current.phones.length) {
          current.currentPhoneIndex++;
        } else {
          current.rating = score;
          group.currentIndex++;
        }
      } else {
        current.rating = score;
        if (score >= 5 && reminderTime != null) {
          current.reminderAt = reminderTime.toIso8601String();
        }
        group.currentIndex++;
      }
    });

    _saveAllData();
    if (group.customers.isNotEmpty) {
      _scrollToCustomerIndex(group.currentIndex);
    }

    if (group.currentIndex < group.customers.length) {
      _start3SecondCountdown();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前联系表已全部拨打完毕！')),
      );
    }
  }

  void _start3SecondCountdown() {
    _countdownTimer?.cancel();
    final group = activeList;
    if (group == null) return;

    setState(() {
      isCountingDown = true;
      countdownSeconds = 3;
    });

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (countdownSeconds <= 1) {
        timer.cancel();
        _dialCustomer(group, group.currentIndex);
      } else {
        setState(() => countdownSeconds--);
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    setState(() => isCountingDown = false);
  }

  void _showCustomerNotesDialog(Customer c) {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('线索记录 · ${c.name}'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ctrl,
                        decoration: const InputDecoration(
                          hintText: '新增一条线索记录...',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final text = ctrl.text.trim();
                        if (text.isEmpty) return;
                        setState(() {
                          c.notes.insert(
                            0,
                            LeadNote(time: _nowFormatted(), content: text),
                          );
                        });
                        setDlgState(() => ctrl.clear());
                        _saveAllData();
                      },
                      child: const Text('添加'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (c.notes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('暂无线索记录', style: TextStyle(color: Colors.grey)),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: c.notes.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(c.notes[i].content),
                        subtitle: Text(c.notes[i].time,
                            style: const TextStyle(fontSize: 11)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
          ],
        ),
      ),
    );
  }

  void _showFullScreenImage(FloorPlanItem fp) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: Text(fp.title, style: const TextStyle(fontSize: 16)),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.65,
              width: double.maxFinite,
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.file(
                  File(fp.imagePath),
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      const Center(child: Text('图片文件已移动或损坏')),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(
                '匹配规则：${fp.communityKeyword} ${fp.roomKeyword}（双指可缩放）',
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== 聚合所有 5-7 分高意向客户 ====================

  List<HighIntentLeadRef> _getAllHighIntentLeads() {
    final list = <HighIntentLeadRef>[];
    for (final g in contactLists) {
      for (int i = 0; i < g.customers.length; i++) {
        final c = g.customers[i];
        if ((c.rating ?? 0) >= 5) {
          list.add(HighIntentLeadRef(
            listGroup: g,
            customerIndex: i,
            customer: c,
          ));
        }
      }
    }
    list.sort((a, b) {
      final da = a.customer.reminderDateTime;
      final db = b.customer.reminderDateTime;
      if (da != null && db != null) return da.compareTo(db);
      if (da != null) return -1;
      if (db != null) return 1;
      return (b.customer.rating ?? 0).compareTo(a.customer.rating ?? 0);
    });
    return list;
  }

  // ==================== 页面构建 ====================

  @override
  Widget build(BuildContext context) {
    final highIntentLeads = _getAllHighIntentLeads();
    final now = DateTime.now();
    final dueCount = highIntentLeads.where((ref) {
      final dt = ref.customer.reminderDateTime;
      return dt != null && !dt.isAfter(now);
    }).length;

    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildDialerTab(dueCount),
          _buildHighIntentTab(highIntentLeads),
          _buildFloorPlansTab(),
          _buildDealsTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) {
          _cancelCountdown();
          setState(() => _tabIndex = idx);
          if (idx == 0 &&
              activeList != null &&
              activeList!.customers.isNotEmpty) {
            _scrollToCustomerIndex(activeList!.currentIndex);
          }
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.call_outlined),
            selectedIcon: Icon(Icons.call),
            label: '外呼工作台',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: dueCount > 0,
              label: Text('$dueCount'),
              child: const Icon(Icons.star_outline),
            ),
            selectedIcon: const Icon(Icons.star),
            label: '高意向(${highIntentLeads.length})',
          ),
          const NavigationDestination(
            icon: Icon(Icons.architecture_outlined),
            selectedIcon: Icon(Icons.architecture),
            label: '户型图库',
          ),
          const NavigationDestination(
            icon: Icon(Icons.handshake_outlined),
            selectedIcon: Icon(Icons.handshake),
            label: '成交记录',
          ),
        ],
      ),
    );
  }

  // -------------------- TAB 1: 外呼工作台（支持自动滚动居中） --------------------
  Widget _buildDialerTab(int dueCount) {
    final group = activeList;
    final customers = group?.customers ?? [];
    final currentIndex = group?.currentIndex ?? 0;
    final hasCurrent = customers.isNotEmpty && currentIndex < customers.length;
    final current = hasCurrent ? customers[currentIndex] : null;
    final calledCount = customers.where((c) => c.rating != null).length;

    final isSearching = searchQuery.trim().isNotEmpty;
    final searchResults = <int>[];
    if (isSearching) {
      final kw = searchQuery.trim().toLowerCase();
      for (int i = 0; i < customers.length; i++) {
        final c = customers[i];
        if (c.name.toLowerCase().contains(kw) ||
            c.address.toLowerCase().contains(kw) ||
            c.phones.any((p) => p.contains(kw))) {
          searchResults.add(i);
        }
      }
    }

    final matchedPlans = current != null
        ? _matchFloorPlansForCustomer(current)
        : <FloorPlanItem>[];
    final matchedDeals =
        current != null ? _matchDealsForCustomer(current) : <DealRecord>[];

    return Scaffold(
      appBar: AppBar(
        title: contactLists.isEmpty
            ? const Text('外呼助手 v$kAppVersion',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17))
            : DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: group?.id,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87),
                  items: contactLists
                      .map((g) => DropdownMenuItem(
                            value: g.id,
                            child: Text(
                              '${g.name} (${g.customers.length})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    _cancelCountdown();
                    setState(() {
                      activeListId = val;
                      searchQuery = '';
                      _searchController.clear();
                    });
                    _saveAllData();
                    if (activeList != null &&
                        activeList!.customers.isNotEmpty) {
                      _scrollToCustomerIndex(activeList!.currentIndex,
                          jump: true);
                    }
                  },
                ),
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.system_update_alt),
            onPressed: _showSystemUpgradeSheet,
            tooltip: '系统升级与数据迁移',
          ),
          IconButton(
            icon: const Icon(Icons.upload_file),
            onPressed: _importExcelFlow,
            tooltip: '导入/续接Excel',
          ),
          IconButton(
            icon: const Icon(Icons.ios_share),
            onPressed: _exportCurrentListExcel,
            tooltip: '导出当前表',
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (dueCount > 0 && !isSearching)
              InkWell(
                onTap: () => setState(() => _tabIndex = 1),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.notifications_active,
                          color: Colors.red, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '有 $dueCount 位高意向客户已到提醒回拨时间！点击查看',
                          style: TextStyle(
                              color: Colors.red.shade800,
                              fontWeight: FontWeight.bold,
                              fontSize: 12),
                        ),
                      ),
                      const Icon(Icons.chevron_right,
                          color: Colors.red, size: 18),
                    ],
                  ),
                ),
              ),

            if (!isSearching) ...[
              Row(
                children: [
                  _buildStatCard(
                      '待拨打',
                      '${(customers.length - currentIndex).clamp(0, 99999)}',
                      Colors.blue),
                  const SizedBox(width: 8),
                  _buildStatCard('已跟进', '$calledCount', Colors.green),
                  const SizedBox(width: 8),
                  _buildStatCard(
                      '剔除空号', '${group?.removedCount ?? 0}', Colors.red),
                ],
              ),
              const SizedBox(height: 8),
            ],

            if (customers.isNotEmpty)
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: '搜索姓名 / 号码 / 楼栋室号 快速定位...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: isSearching
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 20),
                          onPressed: () {
                            FocusScope.of(context).unfocus();
                            _searchController.clear();
                            setState(() => searchQuery = '');
                            _scrollToCustomerIndex(currentIndex, jump: true);
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (v) => setState(() => searchQuery = v),
              ),

            const SizedBox(height: 8),

            // 搜索模式下展开全部搜索匹配结果，点击「定位」直接跳转并居中
            if (isSearching)
              Expanded(
                child: searchResults.isEmpty
                    ? const Center(
                        child: Text('未找到匹配的客户',
                            style: TextStyle(color: Colors.grey)),
                      )
                    : ListView.builder(
                        itemCount: searchResults.length,
                        itemBuilder: (ctx, rIdx) {
                          final actualIdx = searchResults[rIdx];
                          final item = customers[actualIdx];
                          return Card(
                            elevation: 0,
                            margin: const EdgeInsets.only(bottom: 6),
                            color: Colors.white,
                            child: ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                radius: 15,
                                backgroundColor: Colors.blue.shade50,
                                child: Text(
                                  '${actualIdx + 1}',
                                  style: const TextStyle(
                                      fontSize: 11, color: Color(0xFF2563EB)),
                                ),
                              ),
                              title: Text(
                                '${item.name} · ${item.address}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(item.phones.join(' / ')),
                              trailing: FilledButton.tonal(
                                onPressed: () {
                                  FocusScope.of(context).unfocus();
                                  _cancelCountdown();
                                  setState(() {
                                    group!.currentIndex = actualIdx;
                                    searchQuery = '';
                                    _searchController.clear();
                                  });
                                  _saveAllData();
                                  _scrollToCustomerIndex(actualIdx);
                                },
                                child: const Text('定位'),
                              ),
                            ),
                          );
                        },
                      ),
              )
            else ...[
              // 当前拨打客户主卡片
              if (current != null && group != null)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.43,
                  ),
                  child: Card(
                    elevation: 0,
                    margin: EdgeInsets.zero,
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '进度：第 ${currentIndex + 1} / ${customers.length} 位',
                                style: const TextStyle(
                                    color: Colors.grey, fontSize: 12),
                              ),
                              Row(
                                children: [
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                      minimumSize: const Size(0, 32),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () =>
                                        _showCustomerNotesDialog(current),
                                    icon: const Icon(Icons.edit_note, size: 17),
                                    label: Text('线索(${current.notes.length})',
                                        style: const TextStyle(fontSize: 12)),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                      minimumSize: const Size(0, 32),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () {
                                      _cancelCountdown();
                                      setState(() {
                                        isCalling = false;
                                        _hasLeftAppForCall = false;
                                        _pendingRatingSheet = false;
                                        group.currentIndex++;
                                      });
                                      _saveAllData();
                                      if (group.customers.isNotEmpty) {
                                        _scrollToCustomerIndex(
                                            group.currentIndex);
                                      }
                                    },
                                    child: const Text('跳过',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  current.name,
                                  style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              if (current.rating != null)
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text('${current.rating}分',
                                      style: const TextStyle(fontSize: 11)),
                                  backgroundColor: (current.rating! >= 5
                                          ? Colors.green
                                          : Colors.blueGrey)
                                      .withOpacity(0.15),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Text(
                                current.activePhone,
                                style: const TextStyle(
                                  fontSize: 21,
                                  color: Color(0xFF2563EB),
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1,
                                ),
                              ),
                              if (current.phones.length > 1) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '号码 ${current.currentPhoneIndex + 1}/${current.phones.length}',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF2563EB)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(Icons.location_on_outlined,
                                  size: 15, color: Colors.grey),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  current.address,
                                  style: const TextStyle(
                                      color: Colors.black87, fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                          if (current.notes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () => _showCustomerNotesDialog(current),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.amber.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.sticky_note_2_outlined,
                                        size: 15, color: Colors.amber),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '最新线索(${current.notes.first.time})：${current.notes.first.content}',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.amber.shade900),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (matchedPlans.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () =>
                                  _showFullScreenImage(matchedPlans.first),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(8),
                                  border:
                                      Border.all(color: Colors.blue.shade100),
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: Image.file(
                                        File(matchedPlans.first.imagePath),
                                        width: 40,
                                        height: 40,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            const Icon(Icons.image, size: 36),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '匹配户型：${matchedPlans.first.title}',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12),
                                          ),
                                          const Text(
                                            '点击查看高清户型大图',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFF2563EB)),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.zoom_in,
                                        size: 20, color: Color(0xFF2563EB)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (matchedDeals.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.green.shade50.withOpacity(0.6),
                                borderRadius: BorderRadius.circular(8),
                                border:
                                    Border.all(color: Colors.green.shade100),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.trending_up,
                                          size: 14,
                                          color: Colors.green.shade700),
                                      const SizedBox(width: 4),
                                      Text(
                                        '同小区/同户型近期成交 (${matchedDeals.length}条)',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.green.shade800,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  ...matchedDeals.take(3).map(
                                        (d) => Padding(
                                          padding:
                                              const EdgeInsets.only(top: 2),
                                          child: Text(
                                            '• ${d.roomInfo} | ${d.area} | ${d.totalPrice} (${d.unitPrice}) · ${d.dealDate}',
                                            style: const TextStyle(
                                                fontSize: 11,
                                                color: Colors.black87),
                                          ),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          if (isCountingDown)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.orange,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                              ),
                              onPressed: _cancelCountdown,
                              icon: const Icon(Icons.pause_circle_outline),
                              label: Text(
                                '$countdownSeconds 秒后自动拨打... (点击暂停)',
                                style: const TextStyle(fontSize: 15),
                              ),
                            )
                          else
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                              ),
                              onPressed: () =>
                                  _dialCustomer(group, currentIndex),
                              icon: const Icon(Icons.call),
                              label: const Text('立即拨打',
                                  style: TextStyle(fontSize: 15)),
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.table_chart_outlined,
                          size: 48, color: Colors.grey),
                      const SizedBox(height: 8),
                      Text(
                        customers.isEmpty
                            ? '点击右上角导入 .xlsx 客户表\n或点击「系统升级」图标恢复旧版备份'
                            : '当前联系表已全部拨打完成',
                        textAlign: TextAlign.center,
                        style:
                            const TextStyle(color: Colors.grey, fontSize: 14),
                      ),
                    ],
                  ),
                ),

              // 底部可自动居中定位的客户队列
              if (customers.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 4, top: 8, bottom: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('客户队列（自动居中当前号码，点击可定位）',
                          style: TextStyle(fontSize: 11, color: Colors.grey)),
                      InkWell(
                        onTap: () => _scrollToCustomerIndex(currentIndex),
                        child: const Text(
                          '回到当前',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF2563EB),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: _queueScrollController,
                    itemExtent: kQueueItemExtent,
                    itemCount: customers.length,
                    itemBuilder: (ctx, idx) {
                      final item = customers[idx];
                      final isCurrent = idx == currentIndex;
                      final phoneDisplay = isCurrent
                          ? '${item.activePhone}${item.phones.length > 1 ? " (第${item.currentPhoneIndex + 1}/${item.phones.length}号)" : ""}'
                          : item.phones.join(' / ');

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Material(
                          color:
                              isCurrent ? Colors.blue.shade50 : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: isCurrent
                                ? const BorderSide(
                                    color: Color(0xFF2563EB), width: 1.5)
                                : BorderSide.none,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              _cancelCountdown();
                              setState(() => group!.currentIndex = idx);
                              _saveAllData();
                              _scrollToCustomerIndex(idx);
                            },
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 15,
                                    backgroundColor: item.rating == null
                                        ? (isCurrent
                                            ? const Color(0xFF2563EB)
                                            : Colors.grey.shade200)
                                        : (item.rating! >= 5
                                            ? Colors.green.shade100
                                            : Colors.blueGrey.shade100),
                                    child: Text(
                                      item.rating?.toString() ?? '-',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: item.rating == null
                                            ? (isCurrent
                                                ? Colors.white
                                                : Colors.grey)
                                            : (item.rating! >= 5
                                                ? Colors.green.shade800
                                                : Colors.blueGrey.shade800),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${item.name}  ·  ${item.address}',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: isCurrent
                                                      ? FontWeight.bold
                                                      : FontWeight.normal,
                                                  color: isCurrent
                                                      ? const Color(0xFF1E3A8A)
                                                      : Colors.black87,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (isCurrent)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                    left: 4),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 1),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFF2563EB),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: const Text(
                                                  '当前',
                                                  style: TextStyle(
                                                      fontSize: 10,
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.notes.isNotEmpty
                                              ? '$phoneDisplay | 线索：${item.notes.first.content}'
                                              : phoneDisplay,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: isCurrent
                                                ? const Color(0xFF2563EB)
                                                : Colors.black54,
                                            fontWeight: isCurrent
                                                ? FontWeight.w600
                                                : FontWeight.normal,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.edit_note, size: 20),
                                    onPressed: () =>
                                        _showCustomerNotesDialog(item),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  // -------------------- TAB 2: 高意向线索提醒 (5-7分) --------------------
  Widget _buildHighIntentTab(List<HighIntentLeadRef> leads) {
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(
        title: const Text('高意向线索跟进 (5–7分)',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: leads.isEmpty
          ? const Center(
              child: Text(
                '暂无 5–7 分高意向客户\n外呼标记 5 分以上会自动归集到这里',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: leads.length,
              itemBuilder: (ctx, idx) {
                final ref = leads[idx];
                final c = ref.customer;
                final dt = c.reminderDateTime;
                final isDue = dt != null && !dt.isAfter(now);

                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 10),
                  color: isDue ? Colors.red.shade50 : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: isDue
                        ? BorderSide(color: Colors.red.shade300, width: 1.2)
                        : BorderSide.none,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.green.shade100,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${c.rating}分意向',
                                style: TextStyle(
                                  color: Colors.green.shade900,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${c.name} · ${c.phones.join(" / ")}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 15),
                              ),
                            ),
                            Text(
                              ref.listGroup.name,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.grey),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text('地址：${c.address}',
                            style: const TextStyle(fontSize: 13)),
                        if (dt != null) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                Icons.alarm,
                                size: 15,
                                color: isDue
                                    ? Colors.red
                                    : const Color(0xFF2563EB),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isDue
                                    ? '已到提醒时间：${_formatDateTime(dt)}'
                                    : '预约回拨：${_formatDateTime(dt)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: isDue
                                      ? Colors.red
                                      : const Color(0xFF2563EB),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (c.notes.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            '最新线索：${c.notes.first.content}',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black87),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _showCustomerNotesDialog(c),
                              icon: const Icon(Icons.edit_note, size: 16),
                              label: const Text('记线索'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await _pickCustomDateTime(ctx);
                                if (picked != null) {
                                  setState(() {
                                    c.reminderAt = picked.toIso8601String();
                                  });
                                  _saveAllData();
                                }
                              },
                              icon: const Icon(Icons.schedule, size: 16),
                              label: const Text('改提醒'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed: () => _dialCustomer(
                                  ref.listGroup, ref.customerIndex),
                              icon: const Icon(Icons.call, size: 16),
                              label: const Text('立即回拨'),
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

  // -------------------- TAB 3: 户型图库 --------------------
  Widget _buildFloorPlansTab() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('小区户型图库',
            style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          FilledButton.icon(
            onPressed: _addFloorPlanFlow,
            icon: const Icon(Icons.add_photo_alternate, size: 18),
            label: const Text('上传户型图'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: floorPlans.isEmpty
          ? const Center(
              child: Text(
                '暂无户型图\n点击右上角上传图片并绑定小区/室号关键词\n外呼对应房号时将自动弹出对比',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(14),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.82,
              ),
              itemCount: floorPlans.length,
              itemBuilder: (ctx, idx) {
                final fp = floorPlans[idx];
                return Card(
                  elevation: 0,
                  color: Colors.white,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  child: InkWell(
                    onTap: () => _showFullScreenImage(fp),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Image.file(
                            File(fp.imagePath),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const Center(child: Icon(Icons.broken_image)),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                fp.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${fp.communityKeyword} ${fp.roomKeyword}',
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.grey),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () {
                                      setState(() => floorPlans.removeAt(idx));
                                      _saveAllData();
                                    },
                                    child: const Icon(Icons.delete_outline,
                                        size: 16, color: Colors.red),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _addFloorPlanFlow() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image);
    if (result == null || result.files.single.path == null) return;

    final srcFile = File(result.files.single.path!);
    final appDir = await getApplicationDocumentsDirectory();
    final savedPath =
        '${appDir.path}/fp_${DateTime.now().millisecondsSinceEpoch}_${result.files.single.name}';
    await srcFile.copy(savedPath);

    if (!mounted) return;
    final titleCtrl = TextEditingController();
    final commCtrl = TextEditingController();
    final roomCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('设置户型图匹配规则'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: '户型名称与面积（如：138㎡ 三房两厅）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: commCtrl,
                decoration: const InputDecoration(
                  labelText: '小区或路名弄号（如：银霄路39弄）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: roomCtrl,
                decoration: const InputDecoration(
                  labelText: '室号尾号（如：01室，留空匹配整小区）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              setState(() {
                floorPlans.add(FloorPlanItem(
                  id: DateTime.now().millisecondsSinceEpoch.toString(),
                  title: titleCtrl.text.trim().isEmpty
                      ? '未命名户型'
                      : titleCtrl.text.trim(),
                  communityKeyword: commCtrl.text.trim(),
                  roomKeyword: roomCtrl.text.trim(),
                  imagePath: savedPath,
                ));
              });
              _saveAllData();
              Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  // -------------------- TAB 4: 成交记录库 --------------------
  Widget _buildDealsTab() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('小区成交记录库',
            style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.upload_file),
            onPressed: _importDealsExcel,
            tooltip: '导入成交Excel',
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: _addManualDealDialog,
            tooltip: '手动添加成交',
          ),
        ],
      ),
      body: dealRecords.isEmpty
          ? const Center(
              child: Text(
                '暂无历史成交记录\n支持点击右上角导入成交 Excel 或手动添加\n外呼同小区同户型时将自动显示成交价参考',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: dealRecords.length,
              itemBuilder: (ctx, idx) {
                final d = dealRecords[idx];
                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  color: Colors.white,
                  child: ListTile(
                    title: Text('${d.community} · ${d.roomInfo}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '面积：${d.area} | 总价：${d.totalPrice} | 单价：${d.unitPrice} | 日期：${d.dealDate}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: () {
                        setState(() => dealRecords.removeAt(idx));
                        _saveAllData();
                      },
                    ),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _addManualDealDialog() async {
    final commCtrl = TextEditingController();
    final roomCtrl = TextEditingController();
    final areaCtrl = TextEditingController();
    final totalCtrl = TextEditingController();
    final unitCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: '2026-12');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加成交记录'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: commCtrl,
                decoration: const InputDecoration(
                    labelText: '小区/路名弄号（如：银霄路39弄）', isDense: true),
              ),
              TextField(
                controller: roomCtrl,
                decoration: const InputDecoration(
                    labelText: '房号或室号（如：9号801室 或 01室）', isDense: true),
              ),
              TextField(
                controller: areaCtrl,
                decoration: const InputDecoration(
                    labelText: '面积（如：138㎡）', isDense: true),
              ),
              TextField(
                controller: totalCtrl,
                decoration: const InputDecoration(
                    labelText: '成交总价（如：1180万）', isDense: true),
              ),
              TextField(
                controller: unitCtrl,
                decoration: const InputDecoration(
                    labelText: '成交单价（如：8.55万/㎡）', isDense: true),
              ),
              TextField(
                controller: dateCtrl,
                decoration: const InputDecoration(
                    labelText: '成交日期（如：2026-11）', isDense: true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              setState(() {
                dealRecords.insert(
                  0,
                  DealRecord(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    community: commCtrl.text.trim(),
                    roomInfo: roomCtrl.text.trim(),
                    area: areaCtrl.text.trim(),
                    totalPrice: totalCtrl.text.trim(),
                    unitPrice: unitCtrl.text.trim(),
                    dealDate: dateCtrl.text.trim(),
                  ),
                );
              });
              _saveAllData();
              Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Future<void> _importDealsExcel() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
    if (result == null || result.files.single.path == null) return;

    final bytes = File(result.files.single.path!).readAsBytesSync();
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel.tables[excel.tables.keys.first];
    if (sheet == null || sheet.rows.isEmpty || !mounted) return;

    final headers = sheet.rows.first
        .map((c) => c?.value?.toString().trim() ?? '')
        .toList();

    int cCol = headers.indexWhere((h) => h.contains('小区') || h.contains('地址'));
    int rCol = headers
        .indexWhere((h) => h.contains('房号') || h.contains('户型') || h.contains('室'));
    int aCol = headers.indexWhere((h) => h.contains('面积'));
    int tCol = headers.indexWhere((h) => h.contains('总价') || h.contains('成交价'));
    int uCol = headers.indexWhere((h) => h.contains('单价'));
    int dCol = headers.indexWhere((h) => h.contains('日期') || h.contains('时间'));

    cCol = cCol == -1 ? 0 : cCol;
    rCol = rCol == -1 ? (headers.length > 1 ? 1 : 0) : rCol;
    aCol = aCol == -1 ? (headers.length > 2 ? 2 : 0) : aCol;
    tCol = tCol == -1 ? (headers.length > 3 ? 3 : 0) : tCol;
    uCol = uCol == -1 ? (headers.length > 4 ? 4 : 0) : uCol;
    dCol = dCol == -1 ? (headers.length > 5 ? 5 : 0) : dCol;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('成交记录字段映射'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDropdown('小区/地址列', headers, cCol,
                    (v) => setDlgState(() => cCol = v!)),
                _buildDropdown('房号/户型列', headers, rCol,
                    (v) => setDlgState(() => rCol = v!)),
                _buildDropdown('面积列', headers, aCol,
                    (v) => setDlgState(() => aCol = v!)),
                _buildDropdown('成交总价列', headers, tCol,
                    (v) => setDlgState(() => tCol = v!)),
                _buildDropdown('成交单价列', headers, uCol,
                    (v) => setDlgState(() => uCol = v!)),
                _buildDropdown('成交日期列', headers, dCol,
                    (v) => setDlgState(() => dCol = v!)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                int added = 0;
                final rows = sheet.rows.skip(1).toList();
                setState(() {
                  for (int i = 0; i < rows.length; i++) {
                    final row = rows[i];
                    final comm = (cCol < row.length
                                ? row[cCol]?.value?.toString()
                                : '')
                            ?.trim() ??
                        '';
                    if (comm.isEmpty) continue;
                    dealRecords.add(DealRecord(
                      id: '${DateTime.now().microsecondsSinceEpoch}_d_$i',
                      community: comm,
                      roomInfo: (rCol < row.length
                                  ? row[rCol]?.value?.toString()
                                  : '')
                              ?.trim() ??
                          '',
                      area: (aCol < row.length
                                  ? row[aCol]?.value?.toString()
                                  : '')
                              ?.trim() ??
                          '',
                      totalPrice: (tCol < row.length
                                  ? row[tCol]?.value?.toString()
                                  : '')
                              ?.trim() ??
                          '',
                      unitPrice: (uCol < row.length
                                  ? row[uCol]?.value?.toString()
                                  : '')
                              ?.trim() ??
                          '',
                      dealDate: (dCol < row.length
                                  ? row[dCol]?.value?.toString()
                                  : '')
                              ?.trim() ??
                          '',
                    ));
                    added++;
                  }
                });
                _saveAllData();
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('已成功导入 $added 条成交记录')),
                );
              },
              child: const Text('导入成交记录'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(String title, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                  fontSize: 19, fontWeight: FontWeight.bold, color: color),
            ),
            const SizedBox(height: 1),
            Text(title,
                style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}