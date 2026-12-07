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
      title: '智能外呼助手',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF2563EB),
        scaffoldBackgroundColor: const Color(0xFFF3F4F6),
      ),
      home: const AutoDialerPage(),
    );
  }
}

class Customer {
  final String name;
  final List<String> phones; // 支持多号码
  final String address;
  int currentPhoneIndex;     // 当前拨打到第几个号码
  int? rating;               // 2-7 有效评分（1为空号直接剔除）

  Customer({
    required this.name,
    required this.phones,
    required this.address,
    this.currentPhoneIndex = 0,
    this.rating,
  });

  String get activePhone =>
      phones.isNotEmpty && currentPhoneIndex < phones.length
          ? phones[currentPhoneIndex]
          : '';

  Map<String, dynamic> toJson() => {
        'name': name,
        'phones': phones,
        'address': address,
        'currentPhoneIndex': currentPhoneIndex,
        'rating': rating,
      };

  factory Customer.fromJson(Map<String, dynamic> json) => Customer(
        name: json['name'] ?? '',
        phones: List<String>.from(json['phones'] ?? []),
        address: json['address'] ?? '',
        currentPhoneIndex: json['currentPhoneIndex'] ?? 0,
        rating: json['rating'],
      );
}

class AutoDialerPage extends StatefulWidget {
  const AutoDialerPage({super.key});

  @override
  State<AutoDialerPage> createState() => _AutoDialerPageState();
}

class _AutoDialerPageState extends State<AutoDialerPage> {
  List<Customer> customers = [];
  int currentIndex = 0;
  int removedCount = 0; // 已剔除空号数

  bool isCalling = false;
  bool isCountingDown = false;
  int countdownSeconds = 3;
  Timer? _countdownTimer;
  StreamSubscription<PhoneState>? _phoneStateSub;

  final List> ratingOptions = [
    {'score': 1, 'label': '1 · 空号剔除', 'color': Colors.red},
    {'score': 2, 'label': '2 · 拒接/未通', 'color': Colors.blueGrey},
    {'score': 3, 'label': '3 · 无意向', 'color': Colors.grey},
    {'score': 4, 'label': '4 · 犹豫再联系', 'color': Colors.orange},
    {'score': 5, 'label': '5 · 一般意向', 'color': Colors.blue},
    {'score': 6, 'label': '6 · 较强意向', 'color': Colors.teal},
    {'score': 7, 'label': '7 · 极高诚意', 'color': Colors.green},
  ];

  @override
  void initState() {
    super.initState();
    _loadPersistedData();
    _initPermissionsAndListener();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _phoneStateSub?.cancel();
    super.dispose();
  }

  // ==================== 本地持久化 ====================
  Future<void> _loadPersistedData() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getString('customers_json');
    if (rawList != null) {
      final List decoded = jsonDecode(rawList);
      setState(() {
        customers = decoded
            .map((e) => Customer.fromJson(e))
            .where((c) => c.phones.isNotEmpty)
            .toList();
        currentIndex = prefs.getInt('current_index') ?? 0;
        removedCount = prefs.getInt('removed_count') ?? 0;
        if (currentIndex > customers.length) currentIndex = customers.length;
      });
    }
  }

  Future<void> _savePersistedData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'customers_json',
      jsonEncode(customers.map((e) => e.toJson()).toList()),
    );
    await prefs.setInt('current_index', currentIndex);
    await prefs.setInt('removed_count', removedCount);
  }

  // ==================== 权限与通话监听 ====================
  Future<void> _initPermissionsAndListener() async {
    await [Permission.phone].request();
    _phoneStateSub = PhoneState.stream.listen((PhoneState state) {
      if (state.status == PhoneStateStatus.CALL_ENDED && isCalling) {
        setState(() => isCalling = false);
        _showRatingSheet();
      }
    });
  }

  // ==================== 导入与导出 Excel ====================
  Future<void> _importExcel() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
    if (result == null || result.files.single.path == null) return;

    final bytes = File(result.files.single.path!).readAsBytesSync();
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel.tables[excel.tables.keys.first];
    if (sheet == null || sheet.rows.isEmpty) return;

    final headers = sheet.rows.first
        .map((c) => c?.value?.toString().trim() ?? '')
        .toList();

    int phoneCol = headers.indexWhere(
        (h) => h.contains('电话') || h.contains('手机') || h.contains('号码'));
    int nameCol = headers.indexWhere(
        (h) => h.contains('姓名') || h.contains('名字') || h.contains('客户'));
    int addrCol = headers.indexWhere(
        (h) => h.contains('地址') || h.contains('小区') || h.contains('位置'));

    if (!mounted) return;
    await _showColumnMappingDialog(
      headers,
      sheet.rows.skip(1).toList(),
      phoneCol == -1 ? 0 : phoneCol,
      nameCol == -1 ? 0 : nameCol,
      addrCol == -1 ? 0 : addrCol,
    );
  }

  Future<void> _showColumnMappingDialog(
    List<String> headers,
    List<List<Data?>> dataRows,
    int initPhone,
    int initName,
    int initAddr,
  ) async {
    int pCol = initPhone, nCol = initName, aCol = initAddr;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('确认字段映射'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildDropdown('电话号码列', headers, pCol,
                  (v) => setDialogState(() => pCol = v!)),
              _buildDropdown('客户姓名列', headers, nCol,
                  (v) => setDialogState(() => nCol = v!)),
              _buildDropdown('客户地址列', headers, aCol,
                  (v) => setDialogState(() => aCol = v!)),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final loaded = <Customer>[];
                for (final row in dataRows) {
                  final rawPhoneStr =
                      (pCol < row.length ? row[pCol]?.value?.toString() : '')
                              ?.trim() ??
                          '';
                  // 自动提取单元格内的多个号码（兼容逗号、斜杠、空格、换行分隔）
                  final extractedPhones = RegExp(r'\d{7,15}')
                      .allMatches(rawPhoneStr)
                      .map((m) => m.group(0)!)
                      .toSet()
                      .toList();

                  if (extractedPhones.isEmpty) continue;

                  loaded.add(Customer(
                    phones: extractedPhones,
                    name: (nCol < row.length ? row[nCol]?.value?.toString() : '')
                            ?.trim() ??
                        '未知客户',
                    address: (aCol < row.length
                                ? row[aCol]?.value?.toString()
                                : '')
                            ?.trim() ??
                        '-',
                  ));
                }
                setState(() {
                  customers = loaded;
                  currentIndex = 0;
                  removedCount = 0;
                });
                _savePersistedData();
                Navigator.pop(ctx);
              },
              child: const Text('导入并覆盖'),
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
        Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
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

  Future<void> _exportExcel() async {
    if (customers.isEmpty) return;
    final excel = Excel.createExcel();
    final sheet = excel['外呼结果'];
    excel.delete('Sheet1');

    sheet.appendRow([
      TextCellValue('姓名'),
      TextCellValue('有效电话'),
      TextCellValue('地址'),
      TextCellValue('意向评分(2-7)'),
    ]);

    for (final c in customers) {
      sheet.appendRow([
        TextCellValue(c.name),
        TextCellValue(c.phones.join(' / ')),
        TextCellValue(c.address),
        TextCellValue(c.rating?.toString() ?? '未拨打'),
      ]);
    }

    final dir = await getTemporaryDirectory();
    final filePath =
        '${dir.path}/外呼结果_${DateTime.now().millisecondsSinceEpoch}.xlsx';
    final bytes = excel.encode();
    if (bytes != null) {
      await File(filePath).writeAsBytes(bytes);
      await Share.shareXFiles([XFile(filePath)], text: '外呼跟进结果（已自动剔除空号）');
    }
  }

  // ==================== 外呼与 3 秒连播 ====================
  Future<void> _dialCurrent() async {
    if (customers.isEmpty || currentIndex >= customers.length) return;
    final phone = customers[currentIndex].activePhone;
    if (phone.isEmpty) return;

    setState(() {
      isCalling = true;
      isCountingDown = false;
    });
    await FlutterPhoneDirectCaller.callNumber(phone);
  }

  void _showRatingSheet() {
    if (currentIndex >= customers.length) return;
    final current = customers[currentIndex];

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '标记意向：${current.name}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              '${current.activePhone}  (号码 ${current.currentPhoneIndex + 1}/${current.phones.length})',
              style: const TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: ratingOptions.map((opt) {
                final Color color = opt['color'];
                return SizedBox(
                  width: (MediaQuery.of(ctx).size.width - 50) / 2,
                  child: FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      backgroundColor: color.withOpacity(0.12),
                      foregroundColor: color,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _handleRatingResult(opt['score']);
                    },
                    child: Text(
                      opt['label'],
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _handleRatingResult(int score) {
    final current = customers[currentIndex];

    setState(() {
      if (score == 1) {
        // 1. 空号：剔除当前这个空号
        current.phones.removeAt(current.currentPhoneIndex);
        removedCount++;
        if (current.phones.isEmpty) {
          // 所有号码都是空号，剔除整个客户
          customers.removeAt(currentIndex);
        } else if (current.currentPhoneIndex >= current.phones.length) {
          // 最后一个号码是空号，切到下一位客户
          current.currentPhoneIndex = 0;
          currentIndex++;
        }
      } else if (score == 2) {
        // 2. 拒接/未通：有备用号则顺延打下一个号，否则换下一位客户
        if (current.currentPhoneIndex + 1 < current.phones.length) {
          current.currentPhoneIndex++;
        } else {
          current.rating = score;
          currentIndex++;
        }
      } else {
        // 3-7. 已接通：记录意向度，跳过剩余备用号，直接下一位客户
        current.rating = score;
        currentIndex++;
      }
    });

    _savePersistedData();

    if (currentIndex < customers.length) {
      _start3SecondCountdown();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('全部客户已拨打完毕！可点击右上角导出结果')),
      );
    }
  }

  void _start3SecondCountdown() {
    _countdownTimer?.cancel();
    setState(() {
      isCountingDown = true;
      countdownSeconds = 3;
    });

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (countdownSeconds <= 1) {
        timer.cancel();
        _dialCurrent();
      } else {
        setState(() => countdownSeconds--);
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    setState(() => isCountingDown = false);
  }

  // ==================== UI 构建 ====================
  @override
  Widget build(BuildContext context) {
    final hasData = customers.isNotEmpty && currentIndex < customers.length;
    final current = hasData ? customers[currentIndex] : null;
    final calledCount = customers.where((c) => c.rating != null).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('智能外呼助手', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
              icon: const Icon(Icons.upload_file),
              onPressed: _importExcel,
              tooltip: '导入Excel'),
          IconButton(
              icon: const Icon(Icons.ios_share),
              onPressed: _exportExcel,
              tooltip: '导出结果'),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // 顶部数据看板
            Row(
              children: [
                _buildStatCard('待拨打', '${customers.length - currentIndex}', Colors.blue),
                const SizedBox(width: 10),
                _buildStatCard('已跟进', '$calledCount', Colors.green),
                const SizedBox(width: 10),
                _buildStatCard('剔除空号', '$removedCount', Colors.red),
              ],
            ),
            const SizedBox(height: 16),

            // 当前客户主卡片
            if (current != null)
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '当前第 ${currentIndex + 1} / ${customers.length} 位',
                            style: const TextStyle(color: Colors.grey, fontSize: 13),
                          ),
                          TextButton(
                            onPressed: () {
                              _cancelCountdown();
                              setState(() => currentIndex++);
                              _savePersistedData();
                            },
                            child: const Text('跳过此人'),
                          ),
                        ],
                      ),
                      Text(
                        current.name,
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            current.activePhone,
                            style: const TextStyle(
                              fontSize: 22,
                              color: Color(0xFF2563EB),
                              letterSpacing: 1,
                            ),
                          ),
                          if (current.phones.length > 1) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.blue.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '号码 ${current.currentPhoneIndex + 1}/${current.phones.length}',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF2563EB)),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.location_on_outlined, size: 16, color: Colors.grey),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(current.address, style: const TextStyle(color: Colors.black54)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      if (isCountingDown)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.orange,
                            padding: const EdgeInsets.symmetric(vertical: 16),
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
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          onPressed: _dialCurrent,
                          icon: const Icon(Icons.call),
                          label: const Text('立即拨打', style: TextStyle(fontSize: 16)),
                        ),
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.table_chart_outlined, size: 64, color: Colors.grey),
                      const SizedBox(height: 12),
                      Text(
                        customers.isEmpty ? '点击右上角导入 .xlsx 客户表' : '所有客户已拨打完成',
                        style: const TextStyle(color: Colors.grey, fontSize: 16),
                      ),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 16),

            // 底部客户列表
            if (customers.isNotEmpty)
              Expanded(
                child: ListView.separated(
                  itemCount: customers.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (ctx, idx) {
                    final item = customers[idx];
                    final isCurrent = idx == currentIndex;
                    return ListTile(
                      tileColor: isCurrent ? Colors.blue.withOpacity(0.06) : Colors.white,
                      leading: CircleAvatar(
                        backgroundColor:
                            item.rating == null ? Colors.grey.shade200 : Colors.green.shade100,
                        child: Text(
                          item.rating?.toString() ?? '-',
                          style: TextStyle(
                            color: item.rating == null ? Colors.grey : Colors.green.shade800,
                          ),
                        ),
                      ),
                      title: Text(
                        item.name,
                        style: TextStyle(
                            fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal),
                      ),
                      subtitle: Text(item.phones.join(' / ')),
                      trailing: isCurrent ? const Chip(label: Text('当前')) : null,
                      onTap: () {
                        _cancelCountdown();
                        setState(() => currentIndex = idx);
                        _savePersistedData();
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(String title, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 4),
            Text(title, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}