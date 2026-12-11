import 'package:flutter/material.dart';
import '../utils/storage.dart';

class GlobalSettingsPage extends StatefulWidget {
  const GlobalSettingsPage({super.key});

  @override
  State<GlobalSettingsPage> createState() => _GlobalSettingsPageState();
}

class _GlobalSettingsPageState extends State<GlobalSettingsPage> {
  final _urlController = TextEditingController();
  final _keyController = TextEditingController();
  final _modelController = TextEditingController();
  
  // 延时答题控制器
  final _delayMinController = TextEditingController();
  final _delaySecController = TextEditingController();

  bool _enableFakeCourse = false;
  bool _enableDebug = true;
  bool _enableAiAnswer = false;
  bool _forceAiImage = false; // 👈 新增：强制读图开关

  @override
  void initState() {
    super.initState();
    final prefs = StorageManager.prefs;
    
    _urlController.text = prefs.getString('ai_url') ?? 'https://api.openai.com/v1/chat/completions';
    _keyController.text = prefs.getString('ai_key') ?? '';
    _modelController.text = prefs.getString('ai_model') ?? 'gpt-3.5-turbo';
    
    // 读取延时设置，默认 0分0秒 (即不延时)
    int delaySeconds = prefs.getInt('ai_delay_seconds') ?? 0;
    _delayMinController.text = (delaySeconds ~/ 60).toString();
    _delaySecController.text = (delaySeconds % 60).toString();

    _enableFakeCourse = prefs.getBool('enable_fake_course') ?? false;
    _enableDebug = prefs.getBool('enable_debug') ?? true;
    _enableAiAnswer = prefs.getBool('enable_ai_answer') ?? false;
    _forceAiImage = prefs.getBool('ai_force_image') ?? false;
  }

  void _saveSetting(String key, dynamic value) {
    if (value is bool) {
      StorageManager.prefs.setBool(key, value);
    } else if (value is String) {
      StorageManager.prefs.setString(key, value);
    } else if (value is int) {
      StorageManager.prefs.setInt(key, value);
    }
  }

  void _saveDelaySetting() {
    final min = int.tryParse(_delayMinController.text) ?? 0;
    final sec = int.tryParse(_delaySecController.text) ?? 0;
    final totalSeconds = min * 60 + sec;
    _saveSetting('ai_delay_seconds', totalSeconds);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('全局设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('开发者选项', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
          SwitchListTile(
            title: const Text('显示 Debug 测试工具'),
            value: _enableDebug,
            onChanged: (val) {
              setState(() => _enableDebug = val);
              _saveSetting('enable_debug', val);
            },
          ),
          SwitchListTile(
            title: const Text('开启模拟假课'),
            value: _enableFakeCourse,
            onChanged: (val) {
              setState(() => _enableFakeCourse = val);
              _saveSetting('enable_fake_course', val);
            },
          ),
          
          const Divider(height: 40),
          
          const Text('AI 自动答题设置', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
          SwitchListTile(
            title: const Text('开启自动答题'),
            value: _enableAiAnswer,
            onChanged: (val) {
              setState(() => _enableAiAnswer = val);
              _saveSetting('enable_ai_answer', val);
            },
          ),
          SwitchListTile(
            title: const Text('强制发送 PPT 图片给 AI'),
            subtitle: const Text('如果选项是图片，必须开启此项（需配置视觉模型）'),
            value: _forceAiImage,
            onChanged: (val) {
              setState(() => _forceAiImage = val);
              _saveSetting('ai_force_image', val);
            },
          ),
          TextField(
            controller: _urlController,
            decoration: const InputDecoration(labelText: 'API Base URL', hintText: 'https://api.openai.com/v1/chat/completions'),
            onChanged: (v) => _saveSetting('ai_url', v),
          ),
          TextField(
            controller: _keyController,
            decoration: const InputDecoration(labelText: 'API Key', hintText: 'sk-...'),
            obscureText: true,
            onChanged: (v) => _saveSetting('ai_key', v),
          ),
          TextField(
            controller: _modelController,
            decoration: const InputDecoration(labelText: '模型名称', hintText: 'gpt-4o / qwen-vl-max / glm-4v'),
            onChanged: (v) => _saveSetting('ai_model', v),
          ),
          
          const SizedBox(height: 20),
          const Text('延时答题设置（卡点提交，防查水表）', style: TextStyle(fontWeight: FontWeight.w500)),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _delayMinController,
                  decoration: const InputDecoration(labelText: '分', suffixText: '分钟'),
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _saveDelaySetting(),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  controller: _delaySecController,
                  decoration: const InputDecoration(labelText: '秒', suffixText: '秒'),
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _saveDelaySetting(),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 8.0),
            child: Text(
              '说明：例如题目限时 120 秒，这里设置延时 1 分 0 秒，则 AI 会在倒计时剩 60 秒时自动开始答题并提交。',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
        ],
      ),
    );
  }
}