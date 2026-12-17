import 'dart:math' as math;
part of 'presentation.dart';

@pragma('vm:entry-point')
void _startForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(_WebSocketKeepAliveHandler());
}

class _WebSocketKeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

mixin _ConnectMixin on _PresentationPageStateBase {
  Future<void> _startForegroundService() async {
    // 请求忽略电池优化（使用 FlutterForegroundTask 内置方法，不再依赖第三方包）
    final pref = StorageManager.prefs;
    final bool isBatteryOptimizationDisabled =
        pref.getBool('isBatteryOptimizationDisabled') ?? false;

    if (!isBatteryOptimizationDisabled) {
      try {
        if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
          await FlutterForegroundTask.requestIgnoreBatteryOptimization();
        }
      } catch (e) {
        logger.e('请求忽略电池优化失败: $e');
      }
      pref.setBool('isBatteryOptimizationDisabled', true);
    }

    // 初始化前台服务
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'websocket_service',
          channelName: 'WebSocket Background Service',
          channelDescription: 'Keep WebSocket connection alive'),
      iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false),
      foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.repeat(5000),
          allowWifiLock: true),
    );

    // 启动前台服务
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.restartService();
    } else {
      await FlutterForegroundTask.startService(
        notificationTitle: '课堂助手',
        notificationText: '正在保持 WebSocket 连接...',
        callback: _startForegroundCallback,
      );
    }
  }

  Future<void> _stopForegroundService() async {
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
  }

  Future<void> _connectWebSocket() async {
    try {
      late String lessonUrl;
      final currentServerName = PlatformManager().currentServer.name;
      lessonUrl = currentServerName == 'yuketang'
          ? 'wss://www.yuketang.cn/wsapp/'
          : 'wss://$currentServerName.yuketang.cn/wsapp/';

      final ws = await WebSocket.connect(lessonUrl);
      _ws = ws;

      final uid = AccountManager.currentSessionId;
      final user =
          uid == null ? null : AccountManager.getAccountById(uid);
      final auth = user == null ? null : RCCourseApi(user).lessonToken;

      final helloData = {
        "op": "hello",
        "userid": AccountManager.currentSessionId,
        "role": "student",
        "auth": auth,
        "lessonid": widget.lessonId
      };

      ws.add(jsonEncode(helloData));

      ws.listen(
        (message) {
          _handleMessage(message);
        },
      );
    } catch (e) {
      logger.e('WebSocket 连接失败：$e');
    }
  }

  void _handleMessage(dynamic message) async {
    try {
      final data = jsonDecode(message);
      final op = data['op'];

      logger.d('WebSocket S2C：$message');

      final messageText = data['message'];

      switch (op) {
        case 'hello':
          if (messageText == 'lesson finished') {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('课堂已结束')),
                );
              }
            });
            return;
          }

          final presentationId = data['presentation'];
          final slideIndex = data['slideindex'];
          final timeline = data['timeline'] as List?;

          String? latestPresId;
          int? latestSlideIndex;
          if (timeline != null) {
            for (var event in timeline.reversed) {
              if (event['type'] == 'slide' && event['pres'] != null) {
                latestPresId = event['pres'];
                latestSlideIndex = event['si'];
                break;
              }
            }
          }

          final targetPresId = latestPresId ?? presentationId;
          final targetSlideIndex = latestSlideIndex ?? slideIndex;

          if (targetPresId != null) {
            await _loadPresentation(targetPresId);
            if (targetSlideIndex != null && targetSlideIndex > 0) {
              _toSlide(targetSlideIndex, animate: false);
            }
          }

          if (timeline != null) {
            _addTimelineEvents(timeline);
          }

          setState(() {
            _isInitialized = true;
          });
          break;

        case 'unlockproblem':
          final problemData = data['problem'];
          if (problemData != null) {
            final problemId = problemData['prob']?.toString();
            final limit = problemData['limit'];
            final dtRaw = problemData['dt'];
            final dt =
                dtRaw == null ? null : int.tryParse(dtRaw.toString());

            final matched = _findProblemById(problemId);

            setState(() {
              if (problemId != null &&
                  !_unlockedProblemIds.contains(problemId)) {
                _unlockedProblemIds.add(problemId);
              }

              if (matched != null) {
                _currentProblem =
                    dt != null ? matched.copyWith(dt: dt) : matched;
              } else if (_currentProblem != null && dt != null) {
                _currentProblem = _currentProblem!.copyWith(dt: dt);
              }
            });

            if (limit != null && limit > 0) {
              setState(() {
                _countdownSeconds = limit;
              });
              _startCountdown(limit);
              _startAutoAnswerTimer(limit, problemId: problemId);
            } else {
              // 无时间限制的题也触发自动答题
              _startAutoAnswerTimer(0, problemId: problemId);
            }
          }
          break;

        case 'showpresentation':
          final presentationId = data['presentation'];
          final slideIndex = data['slideindex'];
          final timeline = data['timeline'] as List?;

          if (presentationId != null &&
              presentationId != _currentPresentationId) {
            await _loadPresentation(presentationId);
          }

          if (slideIndex != null) {
            _toSlide(slideIndex);
          }

          if (timeline != null) {
            _addTimelineEvents(timeline);
          }
          break;

        case 'slide':
        case 'slidenav':
          final slideIndex =
              op == 'slide' ? data['slideindex'] : data['slide']?['si'];
          if (slideIndex != null) {
            _toSlide(slideIndex);
          }
          break;

        case 'extendtime':
          final problemData = data['problem'];
          if (problemData != null) {
            final extend = problemData['extend'];
            if (extend != null && extend > 0) {
              setState(() {
                if (_countdownSeconds != null) {
                  _countdownSeconds =
                      _countdownSeconds! + (extend as num).toInt();
                }
              });
            }
          }
          break;

        case 'callpaused':
          final eventData = data['event'];
          if (eventData != null) {
            final code = eventData['code'];
            final dt = eventData['dt'];
            if (code == 'RANDOM_PICK') {
              setState(() {
                _timeline.add(TimelineEvent(
                  type: 'randompick',
                  code: 'RANDOM_PICK',
                  title: eventData['title'],
                  timestamp: DateTime.fromMillisecondsSinceEpoch(dt),
                ));
              });
              _notifyRandomPick(data);
            }
          }
          break;

        case 'showfinished':
          final eventData = data['event'];
          if (eventData != null) {
            final code = eventData['code'];
            final title = eventData['title'];
            final dt = eventData['dt'];

            if (code == 'SHOW_FINISH') {
              setState(() {
                _timeline.add(TimelineEvent(
                  type: 'event',
                  code: code,
                  title: title,
                  timestamp: DateTime.fromMillisecondsSinceEpoch(dt),
                ));
              });
            }
          }
          break;

        case 'lessonfinished':
          final eventData = data['event'];
          if (eventData != null) {
            final code = eventData['code'];
            final title = eventData['title'];
            final dt = eventData['dt'];

            if (code == 'LESSON_FINISH') {
              setState(() {
                _timeline.add(TimelineEvent(
                  type: 'event',
                  code: code,
                  title: title,
                  timestamp: DateTime.fromMillisecondsSinceEpoch(dt),
                ));
              });
            }
          }
          break;

        case 'notification':
          final notifications = data['notifications'];
          if (notifications is List) {
            for (final n in notifications) {
              await _handleNotification(
                n['content']?.toString() ?? '',
                n['code']?.toString() ?? '',
              );
            }
          }
          break;
      }
    } catch (e) {
      logger.e('解析消息失败：$e');
    }
  }

  void _notifyRandomPick(dynamic data) {
    final uid = data['uid'].toString();
    if (!AccountManager.allAccounts.any((u) => u.uid == uid)) {
      return;
    }

    NotificationService().show(
      title: '随机点名',
      body: '你被选中了：${data['name']}',
      androidDetails: const AndroidNotificationDetails(
          'random_pick_channel', '随机点名',
          channelDescription: '雨课堂随机点名通知'),
    );
  }

  Future<void> _handleNotification(String content, String code) async {
    final event = TimelineEvent(
        type: 'notification',
        code: code,
        title: content,
        timestamp: DateTime.now());
    setState(() {
      _timeline.add(event);
    });
    _scrollTimelineToBottom();

    if (code != 'location_checkin_need_sign') return;

    final allAccounts = AccountManager.allAccounts;
    if (allAccounts.isEmpty) {
      _updateEventSubtitle(event, 0, 0);
      return;
    }

    final currentUid = AccountManager.currentSessionId;

    // 只处理当前在这堂课里的账号，防止异班账号被强行位置签到
    final accountsToSign = <User>[];
    for (final user in allAccounts) {
      if (user.uid == currentUid) {
        accountsToSign.add(user);
        continue;
      }

      try {
        final resp = await ApiService.sendRequest(
          '/api/v3/classroom/on-lesson',
          userId: user.uid,
        );
        final list =
            resp?.data?['data']?['onLessonClassrooms'] as List?;
        final inThisLesson = list?.any(
                (e) => e['lessonId']?.toString() == widget.lessonId) ??
            false;
        if (inThisLesson) {
          accountsToSign.add(user);
        }
      } catch (e) {
        logger.e('位置签到查询账号 ${user.name} 课表失败: $e');
      }
    }

    if (accountsToSign.isEmpty) {
      _updateEventSubtitle(event, 0, 0);
      return;
    }

    // 1. 先查一遍状态，看能不能白嫖老师的中心点
    final getResults = await ApiService.sendForEachUser(
      accountsToSign,
      (user) async {
        final api = RCCourseApi(user);
        return await api.getCheckIn();
      },
    );

    int signedCount = 0;
    int needLocationCount = 0;

    for (int i = 0; i < getResults.length; i++) {
      final result = getResults[i];
      final user = accountsToSign[i];

      if (result == null) continue;
      if (!result['needLocationSignIn']) {
        signedCount++;
        continue;
      }

      needLocationCount++;
      final Map<String, dynamic>? session = result['session'];

      // 如果接口返回了中心点，直接全自动提交 + 随机漂移
      if (session != null &&
          session['centerLat'] != null &&
          session['centerLng'] != null) {
        final double centerLat =
            double.tryParse(session['centerLat'].toString()) ?? 0.0;
        final double centerLng =
            double.tryParse(session['centerLng'].toString()) ?? 0.0;
        final double radius =
            double.tryParse(session['radiusM']?.toString() ?? '50') ?? 50.0;

        final randomPoint =
            _getRandomOffsetPoint(centerLat, centerLng, radius);

        final api = RCCourseApi(user);
        final submitResult = await api.submitLocationCheckIn(
            widget.lessonId,
            randomPoint['lat']!,
            randomPoint['lng']!,
            session['locationName'] ?? '中心点附近');

        if (submitResult != null && submitResult['code'] == 0) {
          signedCount++;
        }
      }
    }

    final total = accountsToSign.length;
    if (signedCount >= total || needLocationCount == 0) {
      _updateEventSubtitle(event, signedCount, total);
      return;
    }

    // 2. 没拿到中心点，弹窗兜底手动地图选点
    if (!mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('收到位置签到'),
        content: const Text('接口未返回中心点坐标，是否前往地图手动选点进行签到？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('忽略')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('前往选点')),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    MapPoint? selectedPoint;
    String? selectedAddress;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (mapContext) => Scaffold(
          appBar: AppBar(title: const Text('选择签到位置')),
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
                  Navigator.pop(fabContext, true);
                } else {
                  ScaffoldMessenger.of(fabContext).showSnackBar(
                    const SnackBar(content: Text('请先在地图上点击选择位置')),
                  );
                }
              },
              icon: const Icon(Icons.check),
              label: const Text("确认并签到"),
            ),
          ),
        ),
      ),
    );

    if (selectedPoint == null || !mounted) return;

    for (int i = 0; i < getResults.length; i++) {
      final result = getResults[i];
      final user = accountsToSign[i];
      if (result == null || !result['needLocationSignIn']) continue;

      final api = RCCourseApi(user);
      final submitResult = await api.submitLocationCheckIn(
          widget.lessonId,
          selectedPoint!.latitude,
          selectedPoint!.longitude,
          selectedAddress ?? '未知位置');
      if (submitResult != null && submitResult['code'] == 0) {
        signedCount++;
      }
    }

    _updateEventSubtitle(event, signedCount, total);
  }

  // =========================================================================
  // 在中心点半径内生成随机漂移点
  // =========================================================================
  Map<String, double> _getRandomOffsetPoint(
      double centerLat, double centerLng, double maxRadiusM) {
    const double metersPerDegreeLat = 111133.0;
    final double metersPerDegreeLng =
        metersPerDegreeLat * math.cos(centerLat * math.pi / 180.0);

    final double randomRatio =
        0.05 + (math.Random().nextDouble() * 0.25);
    final double randomDistance = maxRadiusM * randomRatio;
    final double randomAngle =
        math.Random().nextDouble() * 2 * math.pi;

    final double deltaLat =
        (randomDistance * math.sin(randomAngle)) / metersPerDegreeLat;
    final double deltaLng =
        (randomDistance * math.cos(randomAngle)) / metersPerDegreeLng;

    return {
      'lat': centerLat + deltaLat,
      'lng': centerLng + deltaLng,
    };
  }

  void _updateEventSubtitle(
      TimelineEvent event, int signedCount, int total) {
    String subtitle;
    if (total == 0) {
      subtitle = '无账号';
    } else if (signedCount >= total) {
      subtitle = '已签到 ($signedCount/$total)';
    } else if (signedCount > 0) {
      subtitle = '部分已签到 $signedCount/$total';
    } else {
      subtitle = '未签到';
    }
    if (mounted) {
      setState(() {
        event.subtitle = subtitle;
      });
    }
  }
}