import 'dart:convert';
import 'package:dio/dio.dart';
import 'storage.dart';
import 'logger.dart';
import '../models/presentation.dart';

class AiHelper {
  // 👇 这一块就是多出来的几行，必须让 AI 优先看图！
  static const String systemPrompt = '''
你是一个全能的答题机器人。请根据用户提供的文字和图片（如果有），严格按照 JSON 格式返回答案。
规则：
1. 如果提供了图片，请优先阅读图片上的完整题目和选项，因为文字提取可能缺失（尤其是图片选项）。
2. 单选题：返回选项的字母键，例如 {"answer": ["A"]}
3. 多选题：返回多个选项的字母键，例如 {"answer": ["A", "C"]}
4. 填空题：返回填空的文字或数字，如果多个空则按顺序返回数组。除了答案本身，绝对不要包含任何标点符号、解释或空格。例如 {"answer": ["114514"]}
5. 主观题：返回正常的简短回答。
无论发生什么，你的回复只能包含一个合法的 JSON 对象，不要包含 ```json 等 markdown 标记。
''';

  /// 向 AI 提问并返回答案列表
  /// [imageUrl] 可选，如果提供，则会作为图片发给多模态模型
  static Future<List<String>?> askAi(Problem problem, {String? imageUrl}) async {
    final prefs = StorageManager.prefs;
    final String apiUrl = prefs.getString('ai_url') ?? 'https://api.openai.com/v1/chat/completions';
    final String apiKey = prefs.getString('ai_key') ?? '';
    final String model = prefs.getString('ai_model') ?? 'gpt-3.5-turbo';

    if (apiKey.isEmpty) {
      logger.e('AI 答题失败：未配置 API Key');
      return null;
    }

    // 组装文字题目
    String questionText = '题目：${problem.body}\n';
    questionText += '题型：${ProblemType.fromId(problem.problemType).label}\n';
    
    if (problem.options != null && problem.options!.isNotEmpty) {
      questionText += '选项文本：\n';
      for (var opt in problem.options!) {
        questionText += '${opt.key}. ${opt.value}\n';
      }
    }

    // 构造多模态的 content
    List<dynamic> userContent = [
      {"type": "text", "text": questionText}
    ];

    // 如果有图片，加入 image_url
    if (imageUrl != null && imageUrl.isNotEmpty) {
      userContent.add({
        "type": "image_url",
        "image_url": {"url": imageUrl}
      });
      logger.d('🤖 AI 请求已附加 PPT 图片 URL: $imageUrl');
    }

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
        // 清理 markdown 标记，防止解析失败
        final jsonStr = content.replaceAll('```json', '').replaceAll('```', '').trim();
        final Map<String, dynamic> result = jsonDecode(jsonStr);
        
        if (result['answer'] is List) {
          return List<String>.from(result['answer']);
        }
      }
    } catch (e) {
      logger.e('AI 请求异常: $e');
    }
    return null;
  }
}