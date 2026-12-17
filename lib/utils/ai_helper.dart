import 'dart:convert';
import 'package:dio/dio.dart';
import 'storage.dart';
import 'logger.dart';
import '../models/presentation.dart';

class AiHelper {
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

  static Future<List<String>?> askAi(Problem problem, {String? imageUrl}) async {
    final prefs = StorageManager.prefs;
    String apiUrl = (prefs.getString('ai_url') ??
            'https://api.openai.com/v1/chat/completions')
        .trim();
    final String apiKey = prefs.getString('ai_key') ?? '';
    final String model = prefs.getString('ai_model') ?? 'gpt-3.5-turbo';

    if (apiKey.isEmpty) {
      logger.e('AI 答题失败：未配置 API Key');
      return null;
    }

    // 自动补全 /chat/completions，兼容只填域名或 /v1 的情况
    if (apiUrl.endsWith('/')) {
      apiUrl = apiUrl.substring(0, apiUrl.length - 1);
    }
    if (!apiUrl.contains('/chat/completions')) {
      apiUrl = '$apiUrl/chat/completions';
    }

    String questionText = '题目：${problem.body}\n';
    questionText +=
        '题型：${ProblemType.fromId(problem.problemType).label}\n';

    if (problem.options != null && problem.options!.isNotEmpty) {
      questionText += '选项文本：\n';
      for (var opt in problem.options!) {
        questionText += '${opt.key}. ${opt.value}\n';
      }
    }

    List<dynamic> userContent = [
      {"type": "text", "text": questionText}
    ];

    if (imageUrl != null && imageUrl.isNotEmpty) {
      userContent.add({
        "type": "image_url",
        "image_url": {"url": imageUrl}
      });
      logger.d('🤖 AI 请求已附加 PPT 图片 URL: $imageUrl');
    }

    try {
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 15),
      ));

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
        final content =
            response.data['choices'][0]['message']['content'].toString();
        String jsonStr = content.trim();

        final first = jsonStr.indexOf('{');
        final last = jsonStr.lastIndexOf('}');
        if (first >= 0 && last > first) {
          jsonStr = jsonStr.substring(first, last + 1);
        }

        final decoded = jsonDecode(jsonStr);
        if (decoded is Map) {
          final ans = decoded['answer'];
          List<String> answerList;

          if (ans is List) {
            answerList = ans.map((e) => e.toString()).toList();
          } else if (ans != null) {
            answerList = [ans.toString()];
          } else {
            return null;
          }

          // 多选：拆分 ["AB"] / ["A,B"] 为 ["A","B"]
          if (problem.problemType == 2) {
            if (answerList.length == 1 && answerList.first.length > 1) {
              final cleaned =
                  answerList.first.replaceAll(RegExp(r'[^A-Za-z]'), '');
              if (cleaned.isNotEmpty &&
                  RegExp(r'^[A-Za-z]+$').hasMatch(cleaned)) {
                return cleaned.toUpperCase().split('').toSet().toList()
                  ..sort();
              }
            }

            final normalized = answerList
                .map((e) => e.trim().toUpperCase())
                .where((e) => e.isNotEmpty)
                .toSet()
                .toList()
              ..sort();
            return normalized.isEmpty ? null : normalized;
          }

          // 单选 / 投票：统一大写 trim
          if (problem.problemType == 1 || problem.problemType == 3) {
            final normalized = answerList
                .map((e) => e.trim().toUpperCase())
                .where((e) => e.isNotEmpty)
                .toList();
            return normalized.isEmpty ? null : normalized;
          }

          // 填空：只去首尾空格
          if (problem.problemType == 4) {
            final normalized =
                answerList.map((e) => e.trim()).toList();
            return normalized.isEmpty ? null : normalized;
          }

          // 主观题：返回第一段
          return answerList;
        }
      }
    } catch (e) {
      logger.e('AI 请求异常: $e');
    }
    return null;
  }
}