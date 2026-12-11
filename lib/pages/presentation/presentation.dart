import '../../utils/ai_helper.dart';
import '../widget/map.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart' hide NotificationVisibility;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show WebSocket, File;

import '../../api/course.dart';
import '../../api/image.dart';
import '../../api/api_service.dart';
import '../../models/presentation.dart';
import '../../session/account.dart';
import '../../platform.dart';
import '../../push/notification.dart';
import '../../utils/logger.dart';
import '../../utils/storage.dart';
import '../../utils/time.dart';
import '../widget/image_thumbnail.dart';

part 'connect.dart';
part 'timeline.dart';
part 'ppt_view.dart';

class PresentationPage extends StatefulWidget {
  final String lessonId;
  final String title;

  const PresentationPage({
    super.key,
    required this.lessonId,
    required this.title,
  });

  @override
  State<PresentationPage> createState() => _PresentationPageState();
}

abstract class _PresentationPageStateBase extends State<PresentationPage> {
  WebSocket? _ws;
  final ScrollController _scrollController = ScrollController();
  final PageController _pageController = PageController();

  int _currentSlideIndex = 0; // 当前浏览的页码
  int _currentLessonSlideIndex = 0; // 课堂播放的页码
  int _totalCount = 0;
  List<Map<String, dynamic>> _slides = [];
  String? _currentPresentationId;
  String? _currentPresentationTitle;
  final List<String> _unlockedProblemIds = [];
  
  // 👇 新增：用于记录 AI 已经答过的题，防止重复提交
  final Set<String> _aiAnsweredProblemIds = {};
  
  // 👇 新增：延时答题定时器
  Timer? _autoAnswerTimer;

  bool _isLoading = false;
  bool _isInitialized = false;
  final List<TimelineEvent> _timeline = [];

  Problem? _currentProblem;
  String? _timelineProblemId; // 从timeline点击的题目
  final Map<String, String> _textAnswersByProblem = {};
  bool _isProblemExpanded = true;

  String? get _currentProblemId => _currentProblem?.problemId;

  List<String>? get _answer {
    final answers = _currentProblem?.answers;
    if (answers == null || answers.isEmpty) return null;
    return List<String>.from(answers);
  }

  set _answer(List<String>? value) {
    final problem = _currentProblem;
    if (problem == null) return;
    problem.answers
      ..clear()
      ..addAll(value ?? <String>[]);
  }

  String? get _textAnswer =>
      _currentProblemId == null ? null : _textAnswersByProblem[_currentProblemId];
  set _textAnswer(String? value) {
    final id = _currentProblemId;
    if (id == null) return;
    value == null ? _textAnswersByProblem.remove(id) : _textAnswersByProblem[id] = value;
  }

  // 图片选择相关
  final List<XFile> _selectedImages = [];
  static const int _maxImageCount = 9;
  final List<String> _uploadedImageUrls = []; // 已上传的图片 URL

  // 倒计时相关
  int? _countdownSeconds;
  Timer? _countdownTimer;

  // 全屏状态
  bool _isFullScreen = false;

  // 控件可见性
  bool _isControlsVisible = true;

  // 下载进度
  bool _isDownloading = false;
  int _downloadedCount = 0;
  int _downloadTotal = 0;

  Future<void> _triggerAutoAnswer();
  
  // 👇 新增：处理延时启动逻辑
  void _startAutoAnswerTimer(int totalSeconds) {
    _autoAnswerTimer?.cancel();
    
    final enable = StorageManager.prefs.getBool('enable_ai_answer') ?? false;
    if (!enable) return;

    final delaySeconds = StorageManager.prefs.getInt('ai_delay_seconds') ?? 0;
    int waitSeconds = totalSeconds - delaySeconds;

    if (waitSeconds < 0) waitSeconds = 0; // 避免负数直接爆掉

    if (waitSeconds == 0) {
      _triggerAutoAnswer();
    } else {
      logger.d('🤖 AI 进入延时倒计时，将在 $waitSeconds 秒后开始答题');
      _autoAnswerTimer = Timer(Duration(seconds: waitSeconds), () {
        _triggerAutoAnswer();
      });
    }
  }

  void _toSlide(int slideIndex, {bool animate = true}) {
    final targetIndex = slideIndex - 1;
    if (targetIndex < 0) return;

    setState(() {
      _currentLessonSlideIndex = targetIndex;
      _currentSlideIndex = targetIndex;
      if (targetIndex < _slides.length) {
        _currentProblem = _slides[targetIndex]['problem'];
      }
    });

    // 注意：翻页时不自动带延时触发，防止乱套。只在 webSocket 收到题目时延时触发。

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) return;

      if (animate) {
        _pageController.animateToPage(
          targetIndex,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut
        );
      } else {
        _pageController.jumpToPage(targetIndex);
      }
    });
  }

  Future<void> _loadPresentation(String presentationId) async {
    if (_isLoading || presentationId == _currentPresentationId) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final pptData = await RCCourseApi().getPresentation(presentationId);
      if (pptData != null) {
        final presentation = Presentation.fromJson(pptData);
        setState(() {
          _slides = presentation.slides
              .map((slide) => {
                    'index': slide.index,
                    'cover': slide.cover,
                    'coverAlt': slide.coverAlt,
                    'thumbnail': slide.thumbnail,
                    'problem': slide.problem,
                  })
              .toList();
          _totalCount = presentation.slides.length;
          _currentPresentationId = presentationId;
          _currentPresentationTitle = presentation.title;
          if (_slides.isNotEmpty && _currentSlideIndex >= 0 && _currentSlideIndex < _slides.length) {
            _currentProblem = presentation.slides[_currentSlideIndex].problem;
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      logger.e('加载 PPT 失败：$e');
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _startCountdown(int seconds) {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      setState(() {
        if (_countdownSeconds != null && _countdownSeconds! > 0) {
          _countdownSeconds = _countdownSeconds! - 1;
        } else {
          timer.cancel();
        }
      });
    });
  }

  void _addTimelineEvents(List timeline) {
    for (var event in timeline) {
      final type = event['type'];
      final code = event['code'];
      final title = event['title'];
      final dt = event['dt'];
      final si = event['si'];
      final total = event['total'];
      final limit = event['limit'];
      final prob = event['prob'];
      final pres = event['pres'];

      if (type != null) {
        String eventType = type;
        String eventTitle = title ?? '';

        if (type == 'event' && code != null) {
          if (code == 'RANDOM_PICK') {
            eventType = 'randompick';
            eventTitle = title ?? '随机点名';
          }
        }

        if (eventType == 'slide') {
          continue;
        }

        setState(() {
          _timeline.add(TimelineEvent(
            type: eventType,
            code: code,
            title: eventTitle,
            slideIndex: si,
            total: total,
            limit: limit,
            timestamp: DateTime.fromMillisecondsSinceEpoch(dt),
            problemId: prob,
            presentationId: pres,
            problemDt: dt
          ));

          if (eventType == 'problem' && prob != null && !_unlockedProblemIds.contains(prob)) {
            _unlockedProblemIds.add(prob);
          }
        });
      }
    }

    _scrollTimelineToBottom();
  }

  /// 时间线滚动到底部
  void _scrollTimelineToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _getProblemTypeLabel(int type) {
    return ProblemType.fromId(type).label;
  }
}

class _PresentationPageState extends _PresentationPageStateBase
    with _ConnectMixin, _TimelineMixin, _PptViewMixin {
  @override
  void initState() {
    super.initState();
    _initialize();
    _startForegroundService();
  }

  @override
  void dispose() {
    // 发送离开课堂消息
    if (_ws != null) {
      final leaveData = {
        "op": "leavelesson",
        "lessonid": widget.lessonId
      };
      _ws?.add(jsonEncode(leaveData));
    }

    _countdownTimer?.cancel();
    _autoAnswerTimer?.cancel(); // 👈 释放定时器
    _ws?.close();
    _pageController.dispose();
    _scrollController.dispose();
    _stopForegroundService();

    // 恢复方向与系统栏
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

    super.dispose();
  }

  Future<void> _initialize() async {
    await _checkToken();
    _connectWebSocket();
  }

  @override
    Future<void> _triggerAutoAnswer() async {
    if (_currentProblem == null) return;
    final problem = _currentProblem!;
    
    final enable = StorageManager.prefs.getBool('enable_ai_answer') ?? false;
    if (!enable) return;

    if (_aiAnsweredProblemIds.contains(problem.problemId)) return;
    _aiAnsweredProblemIds.add(problem.problemId);

    // 👇 核心修改：判断是否强制发图，或者题目纯空（只抓到了 A. B. 这种空壳）
    final forceImage = StorageManager.prefs.getBool('ai_force_image') ?? false;
    final isTextEmpty = problem.body.trim().isEmpty || 
                        (problem.options != null && problem.options!.every((o) => o.value.trim().isEmpty));

    String? currentImageUrl;
    if ((forceImage || isTextEmpty) && _slides.isNotEmpty && _currentSlideIndex >= 0 && _currentSlideIndex < _slides.length) {
      currentImageUrl = _slides[_currentSlideIndex]['coverAlt'] as String?;
    }

    logger.d('🤖 触发 AI 自动答题，题目：${problem.body}');
    if (currentImageUrl != null) {
      logger.d('🤖 已附加 PPT 图片请求: $currentImageUrl');
    }

    final answers = await AiHelper.askAi(problem, imageUrl: currentImageUrl);
    
    if (answers == null || answers.isEmpty) {
      logger.e('🤖 AI 返回空答案，取消提交');
      return;
    }

    logger.d('🤖 AI 返回答案：$answers');

    if (mounted) {
      setState(() {
        if (problem.problemType == 1 || problem.problemType == 2 || problem.problemType == 3) {
          _answer = answers;
        } else {
          _textAnswer = answers.first;
        }
      });

      await Future.delayed(const Duration(milliseconds: 500));
      _submitAnswer();
    }
  }

  Future<void> _checkToken() async {
    final lessonToken = RCCourseApi().lessonToken;
    if (lessonToken == null) {
      final allAccounts = AccountManager.allAccounts;

      final results = await ApiService.sendForEachUser(
        allAccounts,
        (user) async {
          final api = RCCourseApi(user);
          return await api.checkIn(widget.lessonId);
        },
      );

      for (int i = 0; i < results.length; i++) {
        final result = results[i];
        final user = allAccounts[i];

        if (result != 0) {
          if (result == 50070){
            if (mounted) {
              showDialog(
                context: context,
                builder: (BuildContext context) {
                  return AlertDialog(
                    content: const Text('请先扫描动态二维码'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('确定')
                      ),
                    ]
                  );
                },
              );
            }
            return;
          } else {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Uid${user.uid}签到错误：$result'))
              );
            }
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isFullScreen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isFullScreen) {
          _toggleFullScreen();
        }
      },
      child: Scaffold(
        appBar: _isFullScreen ? null : AppBar(
        title: Text(widget.title),
      ),
      body: _isLoading
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text(
                    '加载 PPT 中...',
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            )
          : !_isInitialized
              ? const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text(
                        '等待课堂数据...',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                )
              : _isFullScreen
                  ? ColoredBox(
                      color: Colors.black,
                      child: _buildFullScreenPPT(),
                    )
                  : Column(
                  children: [
                    _buildSlideViewer(),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            if (_currentProblem != null)
                              _buildProblemPanel(),
                            _buildTimelineList(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
      ),
    );
  }
}