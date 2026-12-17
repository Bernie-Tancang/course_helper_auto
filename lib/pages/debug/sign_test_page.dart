import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../api/course.dart';
import '../../session/account.dart';
import '../../utils/storage.dart';
import '../widget/map.dart';
import 'ai_test_page.dart';

class SignTestPage extends StatefulWidget {
  const SignTestPage({super.key});

  @override
  State<SignTestPage> createState() => _SignTestPageState();
}

class _SignTestPageState extends State<SignTestPage> {
  final TextEditingController _qrUrlController = TextEditingController();
  final TextEditingController _lessonIdController = TextEditingController();
  final TextEditingController _latController =
      TextEditingController(text: "30.123456");
  final TextEditingController _lngController =
      TextEditingController(text: "120.123456");
  final TextEditingController _addressController =
      TextEditingController(text: "测试地点");

  // 漂移测试控制器
  final TextEditingController _centerLatController =
      TextEditingController(text: "30.123456");
  final TextEditingController _centerLngController =
      TextEditingController(text: "120.123456");
  final TextEditingController _radiusController =
      TextEditingController(text: "50");

  bool _isLoading = false;
  String _log = "等待测试...\n";

  int _testSource = RCCourseApi.preferredSource;

  void _appendLog(String text) {
    setState(() {
      _log = "$text\n$_log";
    });
  }

  // 修复后的地图选点：点击确认才返回
  void _openMapPicker({
    required Function(double lat, double lng, String address) onSelected,
  }) {
    MapPoint? selectedPoint;
    String? selectedAddress;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('在地图上选点')),
          body: LocationMapWidget(
            onLocationSelectedWithAddress: (point, address) {
              selectedPoint = point;
              selectedAddress = address;
            },
          ),
          floatingActionButton: Builder(
            builder: (fabContext) => FloatingActionButton.extended(
              onPressed: () {
                if (selectedPoint != null) {
                  onSelected(
                    selectedPoint!.latitude,
                    selectedPoint!.longitude,
                    selectedAddress ?? '未知位置',
                  );
                  Navigator.pop(fabContext);
                } else {
                  ScaffoldMessenger.of(fabContext).showSnackBar(
                    const SnackBar(content: Text('请先在地图上点击选择位置')),
                  );
                }
              },
              icon: const Icon(Icons.check),
              label: const Text("确认选择"),
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  // 测试漂移算法
  void _testDrift() {
    final centerLat = double.tryParse(_centerLatController.text) ?? 0.0;
    final centerLng = double.tryParse(_centerLngController.text) ?? 0.0;
    final radius = double.tryParse(_radiusController.text) ?? 50.0;

    if (centerLat == 0 || centerLng == 0) {
      _appendLog("❌ 请输入有效的中心点经纬度");
      return;
    }

    const double metersPerDegreeLat = 111133.0;
    final double metersPerDegreeLng =
        metersPerDegreeLat * math.cos(centerLat * math.pi / 180.0);

    final double randomRatio = 0.05 + (math.Random().nextDouble() * 0.25);
    final double randomDistance = radius * randomRatio;
    final double randomAngle = math.Random().nextDouble() * 2 * math.pi;

    final double deltaLat =
        (randomDistance * math.sin(randomAngle)) / metersPerDegreeLat;
    final double deltaLng =
        (randomDistance * math.cos(randomAngle)) / metersPerDegreeLng;

    final finalLat = centerLat + deltaLat;
    final finalLng = centerLng + deltaLng;

    _appendLog("🎯 中心点: $centerLat, $centerLng (半径: ${radius}米)");
    _appendLog(
        "🎲 漂移点: ${finalLat.toStringAsFixed(6)}, ${finalLng.toStringAsFixed(6)}");
    _appendLog("📏 随机偏移距离: ${randomDistance.toStringAsFixed(2)} 米");

    setState(() {
      _latController.text = finalLat.toStringAsFixed(6);
      _lngController.text = finalLng.toStringAsFixed(6);
    });
  }

  Future<void> _testScan() async {
    if (_qrUrlController.text.isEmpty) return _appendLog("❌ 请先输入二维码链接");
    setState(() => _isLoading = true);
    _appendLog("⏳ 正在测试新版扫码接口 /app/scan → verify → ticket → checkin...");
    try {
      final user = AccountManager.allAccounts.first;
      final result = await RCCourseApi(user).scan(_qrUrlController.text);
      _appendLog(result == 0
          ? "✅ 扫码并签到成功！"
          : "❌ 扫码失败，错误码: $result");
    } catch (e) {
      _appendLog("💥 异常: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _testCheckIn() async {
    if (_lessonIdController.text.isEmpty) return _appendLog("❌ 请先输入 LessonId");
    setState(() => _isLoading = true);
    try {
      final user = AccountManager.allAccounts.first;
      final result = await RCCourseApi(user).checkIn(
        _lessonIdController.text,
        source: _testSource,
        joinIfNotIn: false,
      );
      _appendLog(result == 0
          ? "✅ 直接签到成功！source=$_testSource"
          : "❌ 签到失败，source=$_testSource，错误码: $result");
    } catch (e) {
      _appendLog("💥 异常: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _testLocationCheckIn() async {
    if (_lessonIdController.text.isEmpty) return _appendLog("❌ 请先输入 LessonId");
    setState(() => _isLoading = true);
    try {
      final user = AccountManager.allAccounts.first;
      final api = RCCourseApi(user);
      final lat = double.tryParse(_latController.text) ?? 0.0;
      final lng = double.tryParse(_lngController.text) ?? 0.0;

      final checkinRes = await api.checkIn(
        _lessonIdController.text,
        source: _testSource,
        joinIfNotIn: true,
      );
      _appendLog("  签到接口激活返回: $checkinRes，source=$_testSource");

      final result = await api.submitLocationCheckIn(
        _lessonIdController.text,
        lat,
        lng,
        _addressController.text,
      );
      _appendLog("📍 位置签到返回: $result");
    } catch (e) {
      _appendLog("💥 异常: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final globalUse91 = StorageManager.prefs.getBool('use_source_91') ?? true;

    return Scaffold(
      appBar: AppBar(
        title: const Text('接口测试与漂移模拟'),
        actions: [
          IconButton(
            icon: const Icon(Icons.smart_toy),
            tooltip: 'AI 答题测试',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const AiTestPage()),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "全局开关 use_source_91 = $globalUse91（当前默认 source=${RCCourseApi.preferredSource}）",
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),

            const Divider(height: 24),

            const Text("1. 扫码测试",
                style: TextStyle(fontWeight: FontWeight.bold)),
            TextField(
              controller: _qrUrlController,
              decoration: const InputDecoration(hintText: "二维码 URL"),
            ),
            ElevatedButton(
              onPressed: _isLoading ? null : _testScan,
              child: const Text("测试扫码"),
            ),

            const Divider(height: 32),

            const Text("2. 直接签到测试",
                style: TextStyle(fontWeight: FontWeight.bold)),
            TextField(
              controller: _lessonIdController,
              decoration: const InputDecoration(hintText: "LessonId"),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('直签 source: '),
                DropdownButton<int>(
                  value: _testSource,
                  items: const [
                    DropdownMenuItem(value: 91, child: Text('91（免 ticket 兼容）')),
                    DropdownMenuItem(value: 21, child: Text('21（需 ticket）')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _testSource = v);
                  },
                ),
              ],
            ),
            ElevatedButton(
              onPressed: _isLoading ? null : _testCheckIn,
              child: const Text("测试 checkIn()"),
            ),

            const Divider(height: 32),

            const Text("3. 位置漂移模拟测试",
                style: TextStyle(fontWeight: FontWeight.bold)),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _centerLatController,
                    decoration: const InputDecoration(labelText: "中心点 Lat"),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _centerLngController,
                    decoration: const InputDecoration(labelText: "中心点 Lng"),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _radiusController,
                    decoration: const InputDecoration(labelText: "半径 (米)"),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _openMapPicker(
                    onSelected: (lat, lng, address) {
                      setState(() {
                        _centerLatController.text = lat.toStringAsFixed(6);
                        _centerLngController.text = lng.toStringAsFixed(6);
                      });
                      _appendLog("📍 中心点已更新为：$address");
                    },
                  ),
                  icon: const Icon(Icons.map, size: 16),
                  label: const Text("选中心点"),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _testDrift,
              style: ElevatedButton.styleFrom(backgroundColor: Colors.purple),
              child: const Text(
                "计算漂移并填入下方",
                style: TextStyle(color: Colors.white),
              ),
            ),

            const Divider(height: 32),

            const Text("4. 提交位置签到 (使用上方生成的坐标)",
                style: TextStyle(fontWeight: FontWeight.bold)),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _latController,
                    decoration: const InputDecoration(labelText: "最终纬度"),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _lngController,
                    decoration: const InputDecoration(labelText: "最终经度"),
                  ),
                ),
              ],
            ),
            TextField(
              controller: _addressController,
              decoration: const InputDecoration(labelText: "地址"),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _openMapPicker(
                      onSelected: (lat, lng, address) {
                        setState(() {
                          _latController.text = lat.toStringAsFixed(6);
                          _lngController.text = lng.toStringAsFixed(6);
                          _addressController.text = address;
                        });
                        _appendLog("📍 提交点已手动更新：$address");
                      },
                    ),
                    icon: const Icon(Icons.location_on, size: 16),
                    label: const Text("手动选提交点"),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _testLocationCheckIn,
                    style:
                        ElevatedButton.styleFrom(backgroundColor: Colors.orange),
                    child: const Text(
                      "提交位置签到",
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),

            const Divider(height: 32),

            const Text(
              "📋 运行日志:",
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              color: Colors.black87,
              child: Text(
                _log,
                style: const TextStyle(
                  color: Colors.greenAccent,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}