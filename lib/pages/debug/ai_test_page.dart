import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import '../../utils/storage.dart';

class AiTestPage extends StatefulWidget {
  const AiTestPage({super.key});

  @override
  State<AiTestPage> createState() => _AiTestPageState();
}

class _AiTestPageState extends State<AiTestPage> {
  final _bodyController = TextEditingController(text: "请解答图片中的题目");
  final _optionsController = TextEditingController();
  
  int _problemType = 1; 
  String _result = "等待测试...\n";
  bool _isLoading = false;
  
  XFile? _selectedImage;

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      setState(() {
        _selectedImage = image;
      });
    }
  }

  Future<void> _testAi() async {
    final prefs = StorageManager.prefs;
    final String apiUrl = prefs.getString('ai_url') ?? 'https://api.openai.com/v1/chat/completions';
    final String apiKey = prefs.getString('ai_key') ?? '';
    final String model = prefs.getString('ai_model') ?? 'gpt-3.5-turbo';

    if (apiKey.isEmpty) {
      setState(() => _result = "❌ 错误：请先在全局设置中配置 API Key！");
      return;
    }

    setState(() {
      _isLoading = true;
      _result = "🤖 AI 正在思考中... (当前模型: $model)";
    });

    String questionText = '题目：${_bodyController.text}\n';
    if (_problemType == 1) questionText += '题型：单选题\n';
    if (_problemType == 2) questionText += '题型：多选题\n';
    if (_problemType == 4) questionText += '题型：填空题\n';

    if (_problemType != 4 && _optionsController.text.isNotEmpty) {
      questionText += '选项文本：\n${_optionsController.text}\n';
    }

    List<dynamic> userContent = [
      {"type": "text", "text": questionText}
    ];

    // 如果选了图片，转成 Base64 发送
    if (_selectedImage != null) {
      try {
        final bytes = await File(_selectedImage!.path).readAsBytes();
        final base64Str = base64Encode(bytes);
        userContent.add({
          "type": "image_url",
          "image_url": {"url": "data:image/jpeg;base64,$base64Str"}
        });
      } catch (e) {
        setState(() => _result = "❌ 图片读取失败: $e");
        _isLoading = false;
        return;
      }
    }

    const systemPrompt = '''
你是一个答题机器人。请根据用户提供的题目（可能包含图片），严格按照 JSON 格式返回答案。
规则：
1. 单选题：返回选项的字母键，例如 {"answer": ["A"]}
2. 多选题：返回多个选项的字母键，例如 {"answer": ["A", "C"]}
3. 填空题：返回答案文字，例如 {"answer": ["北京"]}
无论发生什么，你的回复只能包含一个合法的 JSON 对象，不要包含 ```json 等 markdown 标记。
''';

    try {
      final dio = Dio();
      final response = await dio.post(
        apiUrl,
        options: Options(
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
        ),
        data: {
          "model": model,
          "messages": [
            {"role": "system", "content": systemPrompt},
            {"role": "user", "content": userContent}
          ],
          "temperature": 0.1,
        },
      );

      if (response.statusCode == 200) {
        final content = response.data['choices'][0]['message']['content'];
        setState(() {
          _result = "✅ 请求成功！\n\nAI 原始返回内容：\n$content";
        });
      } else {
        setState(() => _result = "❌ 请求失败，状态码：${response.statusCode}\n${response.data}");
      }
    } catch (e) {
      setState(() => _result = "💥 请求异常：$e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI 答题接口测试')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<int>(
              value: _problemType,
              decoration: const InputDecoration(labelText: '题型', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 1, child: Text('单选题')),
                DropdownMenuItem(value: 2, child: Text('多选题')),
                DropdownMenuItem(value: 4, child: Text('填空题/主观题')),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _problemType = val);
              },
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _bodyController,
              decoration: const InputDecoration(labelText: '题干 (如果是图片题，随便写点提示词即可)', border: OutlineInputBorder()),
              maxLines: 3,
            ),
            const SizedBox(height: 16),
            if (_problemType != 4) ...[
              TextField(
                controller: _optionsController,
                decoration: const InputDecoration(
                  labelText: '选项 (每行一个，图片题可留空)',
                  border: OutlineInputBorder(),
                ),
                maxLines: 4,
              ),
              const SizedBox(height: 16),
            ],
            
            // 选图区域
            Row(
              children: [
                ElevatedButton.icon(
                  onPressed: _pickImage,
                  icon: const Icon(Icons.image),
                  label: Text(_selectedImage == null ? '上传图片测试 (多模态)' : '已选择图片，点击重选'),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey),
                ),
                if (_selectedImage != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _selectedImage!.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.clear, color: Colors.red),
                    onPressed: () => setState(() => _selectedImage = null),
                  )
                ]
              ],
            ),
            
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _isLoading ? null : _testAi,
              icon: const Icon(Icons.smart_toy),
              label: const Text('发送给 AI 测试'),
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            ),
            const SizedBox(height: 24),
            const Text('测试结果：', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              color: Colors.black87,
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 150),
              child: Text(
                _result,
                style: const TextStyle(color: Colors.greenAccent, fontFamily: 'monospace'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}