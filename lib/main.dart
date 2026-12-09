import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:phone_state/phone_state.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

void main() => runApp(const AutoDialerApp());

class AutoDialerApp extends StatelessWidget {
  const AutoDialerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '智能外呼助手 V2',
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
        time: json['time'] ?? '',
        content: json['content'] ?? '',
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
    final rawNotes = json['notes'];
    final parsedNotes = <LeadNote>[];
    if (rawNotes is List) {
      for (final item in rawNotes) {
        if (item is Map) {
          parsedNotes.add(LeadNote.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return Customer(
      id: json['id'] ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: json['name'] ?? '',
      phones: List<String>.from(json['phones'] ?? []),
      address: json['address'] ?? '',
      currentPhoneIndex: json['currentPhoneIndex'] ?? 0,
      rating: json['rating'],
      notes: parsedNotes,
      reminderAt: json['reminderAt'],
      customFloorPlanId: json['customFloorPlanId'],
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
    int idx = json['currentIndex'] ?? 0;
    if (idx > parsedCustomers.length) idx = parsedCustomers.length;
    return ContactListGroup(
      id: json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: json['name'] ?? '默认联系表',
      customers: parsedCustomers,
      currentIndex: idx,
      removedCount: json['removedCount'] ?? 0,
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
        id: json['id'] ?? '',
        title: json['title'] ?? '',
        communityKeyword: json['communityKeyword'] ?? '',
        roomKeyword: json['roomKeyword'] ?? '',
        imagePath: json['imagePath'] ?? '',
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
        id: json['id'] ?? '',
        community: json['community'] ?? '',
        roomInfo: json['roomInfo'] ?? '',
        area: json['area'] ?? '',
        totalPrice: json['totalPrice'] ?? '',
        unitPrice: json['unitPrice'] ?? '',
        dealDate: json['dealDate'] ?? '',
        note: json['note'] ?? '',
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

// ==================== 主容器（四栏导航 + 双保险挂断监听） ====================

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
        // 对方挂断或空号断线时，系统拨号界面关闭切回App，延迟350ms兜底弹出评价面板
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

  // ==================== 本地持久化 ====================

  Future<void> _loadAllData() async {
    final prefs = await SharedPreferences.getInstance();

    final rawLists = prefs.getString('v2_contact_lists');
    if (rawLists != null) {
      final decoded = jsonDecode(rawLists);
      if (decoded is List) {
        for (final e in decoded) {
          if (e is Map) {
            contactLists
                .add(ContactListGroup.fromJson(Map<String, dynamic>.from(e)));
          }
        }
      }
      activeListId = prefs.getString('v2_active_list_id') ?? '';
    } else {
      final legacyJson = prefs.getString('customers_json');
      if (legacyJson != null) {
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
            final group = ContactListGroup(
              id: 'legacy_default',
              name: '默认联系表',
              customers: legacyCustomers,
              currentIndex: prefs.getInt('current_index') ?? 0,
              removedCount: prefs.getInt('removed_count') ?? 0,
            );
            contactLists = [group];
            activeListId = group.id;
          }
        }
      }
    }

    if (contactLists.isNotEmpty &&
        !contactLists.any((g) => g.id == activeListId)) {
      activeListId = contactLists.first.id;
    }

    final rawPlans = prefs.getString('v2_floor_plans');
    if (rawPlans != null) {
      final decoded = jsonDecode(rawPlans);
      if (decoded is List) {
        for (final e in decoded) {
          if (e is Map) {
            floorPlans
                .add(FloorPlanItem.fromJson(Map<String, dynamic>.from(e)));
          }
        }
      }
    }

    final rawDeals = prefs.getString('v2_deal_records');
    if (rawDeals != null) {
      final decoded = jsonDecode(rawDeals);
      if (decoded is List) {
        for (final e in decoded) {
          if (e is Map) {
            dealRecords.add(DealRecord.fromJson(Map<String, dynamic>.from(e)));
          }
        }
      }
    }

    setState(() {});
  }

  Future<void> _saveAllData() async {
    final prefs = await SharedPreferences.getInstance();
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

  // ==================== 通话状态流监听 ====================

  Future<void> _initPermissionsAndListener() async {
    await [Permission.phone].request();
    _phoneStateSub = PhoneState.stream.listen((PhoneState state) {
      if (state.status == PhoneStateStatus.CALL_ENDED && isCalling) {
        if (_isAppResumed) {
          _triggerRatingSheetSafely();
        } else {
          // 通话已结束但系统拨号界面尚未退出，等切回App前台瞬间立即弹出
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

  // -------------------- TAB 1: 外呼工作台 --------------------
  Widget _buildDialerTab(int dueCount) {
    final group = activeList;
    final customers = group?.customers ?? [];
    final currentIndex = group?.currentIndex ?? 0;
    final hasCurrent = customers.isNotEmpty && currentIndex < customers.length;
    final current = hasCurrent ? customers[currentIndex] : null;
    final calledCount = customers.where((c) => c.rating != null).length;

    final searchResults = <int>[];
    if (searchQuery.trim().isNotEmpty) {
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
            ? const Text('智能外呼助手 V2',
                style: TextStyle(fontWeight: FontWeight.bold))
            : DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: group?.id,
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87),
                  items: contactLists
                      .map((g) => DropdownMenuItem(
                            value: g.id,
                            child: Text('${g.name} (${g.customers.length})'),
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
                  },
                ),
              ),
        actions: [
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
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (dueCount > 0)
            InkWell(
              onTap: () => setState(() => _tabIndex = 1),
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.notifications_active,
                        color: Colors.red, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '有 $dueCount 位高意向客户已到提醒回拨时间！点击查看',
                        style: TextStyle(
                            color: Colors.red.shade800,
                            fontWeight: FontWeight.bold,
                            fontSize: 13),
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.red),
                  ],
                ),
              ),
            ),

          Row(
            children: [
              _buildStatCard(
                  '待拨打',
                  '${(customers.length - currentIndex).clamp(0, 99999)}',
                  Colors.blue),
              const SizedBox(width: 8),
              _buildStatCard('已跟进', '$calledCount', Colors.green),
              const SizedBox(width: 8),
              _buildStatCard('剔除空号', '${group?.removedCount ?? 0}', Colors.red),
            ],
          ),
          const SizedBox(height: 10),

          if (customers.isNotEmpty)
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索姓名 / 号码 / 楼栋室号 快速定位...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (v) => setState(() => searchQuery = v),
            ),

          if (searchQuery.trim().isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withOpacity(0.06), blurRadius: 8),
                ],
              ),
              child: searchResults.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child:
                          Text('未找到匹配的客户', style: TextStyle(color: Colors.grey)),
                    )
                  : Column(
                      children: searchResults.take(8).map((idx) {
                        final item = customers[idx];
                        return ListTile(
                          dense: true,
                          title: Text('${item.name} · ${item.address}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(item.phones.join(' / ')),
                          trailing: FilledButton.tonal(
                            onPressed: () {
                              _cancelCountdown();
                              setState(() {
                                group!.currentIndex = idx;
                                searchQuery = '';
                                _searchController.clear();
                              });
                              _saveAllData();
                            },
                            child: const Text('定位'),
                          ),
                        );
                      }).toList(),
                    ),
            ),

          const SizedBox(height: 12),

          if (current != null && group != null)
            Card(
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '进度：第 ${currentIndex + 1} / ${customers.length} 位',
                          style:
                              const TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                        Row(
                          children: [
                            TextButton.icon(
                              onPressed: () =>
                                  _showCustomerNotesDialog(current),
                              icon: const Icon(Icons.edit_note, size: 18),
                              label: Text('线索(${current.notes.length})'),
                            ),
                            TextButton(
                              onPressed: () {
                                _cancelCountdown();
                                setState(() {
                                  isCalling = false;
                                  _hasLeftAppForCall = false;
                                  _pendingRatingSheet = false;
                                  group.currentIndex++;
                                });
                                _saveAllData();
                              },
                              child: const Text('跳过'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            current.name,
                            style: const TextStyle(
                                fontSize: 24, fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (current.rating != null)
                          Chip(
                            label: Text('${current.rating}分'),
                            backgroundColor: (current.rating! >= 5
                                    ? Colors.green
                                    : Colors.blueGrey)
                                .withOpacity(0.15),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          current.activePhone,
                          style: const TextStyle(
                            fontSize: 22,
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
                                  fontSize: 12, color: Color(0xFF2563EB)),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined,
                            size: 16, color: Colors.grey),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            current.address,
                            style: const TextStyle(
                                color: Colors.black87, fontSize: 14),
                          ),
                        ),
                      ],
                    ),

                    if (current.notes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: () => _showCustomerNotesDialog(current),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.sticky_note_2_outlined,
                                  size: 16, color: Colors.amber),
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
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: () => _showFullScreenImage(matchedPlans.first),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.blue.shade100),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.file(
                                  File(matchedPlans.first.imagePath),
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const Icon(Icons.image, size: 40),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '匹配户型：${matchedPlans.first.title}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13),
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
                                  color: Color(0xFF2563EB)),
                            ],
                          ),
                        ),
                      ),
                    ],

                    if (matchedDeals.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.green.shade100),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.trending_up,
                                    size: 15, color: Colors.green.shade700),
                                const SizedBox(width: 4),
                                Text(
                                  '同小区/同户型近期成交参考 (${matchedDeals.length}条)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green.shade800,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ...matchedDeals.take(3).map(
                                  (d) => Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      '• ${d.roomInfo} | ${d.area} | ${d.totalPrice} (${d.unitPrice}) · ${d.dealDate}',
                                      style: const TextStyle(
                                          fontSize: 12, color: Colors.black87),
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),
                    if (isCountingDown)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.orange,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        onPressed: _cancelCountdown,
                        icon: const Icon(Icons.pause_circle_outline),
                        label: Text(
                          '$countdownSeconds 秒后自动拨打... (点击暂停)',
                          style: const TextStyle(fontSize: 16),
                        ),
                      )
                    else
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        onPressed: () => _dialCustomer(group, currentIndex),
                        icon: const Icon(Icons.call),
                        label: const Text('立即拨打', style: TextStyle(fontSize: 16)),
                      ),
                  ],
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(vertical: 48),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  const Icon(Icons.table_chart_outlined,
                      size: 56, color: Colors.grey),
                  const SizedBox(height: 10),
                  Text(
                    customers.isEmpty
                        ? '点击右上角导入 .xlsx 客户表'
                        : '当前联系表已全部拨打完成',
                    style: const TextStyle(color: Colors.grey, fontSize: 15),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 14),

          if (customers.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 6),
              child: Text('客户队列（点击任意行可定位）',
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
            ),
            ...List.generate(customers.length, (idx) {
              final item = customers[idx];
              final isCurrent = idx == currentIndex;
              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 6),
                color: isCurrent ? Colors.blue.shade50 : Colors.white,
                child: ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: item.rating == null
                        ? Colors.grey.shade200
                        : (item.rating! >= 5
                            ? Colors.green.shade100
                            : Colors.blueGrey.shade100),
                    child: Text(
                      item.rating?.toString() ?? '-',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: item.rating == null
                            ? Colors.grey
                            : (item.rating! >= 5
                                ? Colors.green.shade800
                                : Colors.blueGrey.shade800),
                      ),
                    ),
                  ),
                  title: Text(
                    '${item.name}  ·  ${item.address}',
                    style: TextStyle(
                      fontWeight:
                          isCurrent ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  subtitle: Text(
                    item.notes.isNotEmpty
                        ? '${item.phones.join(" / ")} | 线索：${item.notes.first.content}'
                        : item.phones.join(' / '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.edit_note, size: 20),
                    onPressed: () => _showCustomerNotesDialog(item),
                  ),
                  onTap: () {
                    _cancelCountdown();
                    setState(() => group!.currentIndex = idx);
                    _saveAllData();
                  },
                ),
              );
            }),
          ],
        ],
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
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold, color: color),
            ),
            const SizedBox(height: 2),
            Text(title,
                style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}