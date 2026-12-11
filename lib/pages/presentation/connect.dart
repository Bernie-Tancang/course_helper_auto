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
    final bool isBatteryOptimizationDisabled = pref.getBool('isBatteryOptimizationDisabled') ?? false;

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
          channelDescription: 'Keep WebSocket connection alive'
      ),
      iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.repeat(5000),
          allowWifiLock: true
      ),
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
      lessonUrl = currentServerName == 'yuketang'?
      'wss://www.yuketang.cn/wsapp/' : 'wss://$currentServerName.yuketang.cn/wsapp/';

      final ws = await WebSocket.connect(lessonUrl);
      _ws = ws;

      final helloData = {
        "op": "hello",
        "userid": AccountManager.currentSessionId,
        "role": "student",
        "auth": RCCourseApi().lessonToken,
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
            // WebSocket 消息中使用 'prob' 或 'sid' 作为题目ID
            final problemId = problemData['prob'];
            final limit = problemData['limit'];
            final dt = problemData['dt'];
            if (limit != null && limit > 0) {
              setState(() {
                _countdownSeconds = limit;
                if (problemId != null && !_unlockedProblemIds.contains(problemId)) {
                  _unlockedProblemIds.add(problemId);
                }
                if (_currentProblem != null && dt != null) {
                  _currentProblem = _currentProblem!.copyWith(dt: dt);
                }
              });
              _startCountdown(limit);
              
              // 👇 核心：收到题目限时后，触发延时答题定时器
              _startAutoAnswerTimer(limit);
            }
          }
          break;

        case 'showpresentation':
          final presentationId = data['presentation'];
          final slideIndex = data['slideindex'];
          final timeline = data['timeline'] as List?;
          // final shownow = data['shownow'] ?? false;

          if (presentationId != null && presentationId != _currentPresentationId) {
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
          final slideIndex = op == 'slide' ?
          data['slideindex'] : data['slide']?['si'];
          if (slideIndex != null) {
            _toSlide(slideIndex);
          }
          break;

        case 'extendtime':
          // 延时
          final problemData = data['problem'];
          if (problemData != null) {
            final extend = problemData['extend'];
            if (extend != null && extend > 0) {
              setState(() {
                if (_countdownSeconds != null) {
                  // 修复了类型报错
                  _countdownSeconds = _countdownSeconds! + (extend as num).toInt();
                }
              });
            }
          }
          break;

        case 'callpaused':
          // 随机点名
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
                  timestamp: DateTime.fromMillisecondsSinceEpoch(dt)
                ));
              });
              _notifyRandomPick(data);
            }
          }
          break;

        case 'showfinished':
          // 幻灯片结束放映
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
          // 下课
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
                  timestamp: DateTime.fromMillisecondsSinceEpoch(dt)
                ));
              });
            }
          }
          break;
        case 'notification':
          for (final notification in data['notifications']) {
            _handleNotification(notification['content'], notification['code']);
          }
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
        'random_pick_channel',
        '随机点名',
        channelDescription: '雨课堂随机点名通知'
      )
    );
  }

  Future<void> _handleNotification(String content, String code) async {
    final event = TimelineEvent(
        type: 'notification',
        code: code,
        title: content,
        timestamp: DateTime.now()
    );
    setState(() {
      _timeline.add(event);
    });
    _scrollTimelineToBottom();

    if (code != 'location_checkin_need_sign') return;

    // 1. 先查一遍状态，看能不能白嫖老师的中心点
    final allAccounts = AccountManager.allAccounts;
    final getResults = await ApiService.sendForEachUser(
      allAccounts,
          (user) async {
        final api = RCCourseApi(user);
        return await api.getCheckIn();
      },
    );

    int signedCount = 0;
    int needLocationCount = 0;

    for (int i = 0; i < getResults.length; i++) {
      final result = getResults[i];
      final user = allAccounts[i];

      if (result == null) continue;
      if (!result['needLocationSignIn']) {
        signedCount++; // 不需要位置签到（可能已经签了，或者不是位置签到）
        continue;
      }

      needLocationCount++;
      final Map<String, dynamic>? session = result['session'];

      // 🌟 核心：如果接口返回了中心点，直接全自动提交！
      if (session != null && session['centerLat'] != null && session['centerLng'] != null) {
        final double centerLat = double.tryParse(session['centerLat'].toString()) ?? 0.0;
        final double centerLng = double.tryParse(session['centerLng'].toString()) ?? 0.0;
        final double radius = double.tryParse(session['radiusM']?.toString() ?? '50') ?? 50.0;
        
        // 🌟 加入随机漂移：在中心点附近随机一个点
        final randomPoint = _getRandomOffsetPoint(centerLat, centerLng, radius);

        final api = RCCourseApi(user);
        final submitResult = await api.submitLocationCheckIn(
            widget.lessonId, 
            randomPoint['lat']!, 
            randomPoint['lng']!, 
            session['locationName'] ?? '中心点附近'
        );
        
        if (submitResult != null && submitResult['code'] == 0) {
          signedCount++;
        }
      }
    }

    // 如果大家都签完了，就直接更新时间线，结束。
    final total = allAccounts.length;
    if (signedCount >= total || needLocationCount == 0) {
      _updateEventSubtitle(event, signedCount, total);
      return;
    }

    // 2. 如果没拿到中心点（兜底方案），弹窗问你要不要去地图选点
    if (!mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('收到位置签到'),
        content: const Text('接口未返回中心点坐标，是否前往地图手动选点进行签到？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('忽略')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('前往选点')),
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

    // 使用手动选的点再次提交
    for (int i = 0; i < getResults.length; i++) {
       final result = getResults[i];
       final user = allAccounts[i];
       if (result == null || !result['needLocationSignIn']) continue;

       final api = RCCourseApi(user);
       final submitResult = await api.submitLocationCheckIn(
          widget.lessonId, selectedPoint!.latitude, selectedPoint!.longitude, selectedAddress ?? '未知位置'
       );
       if (submitResult != null && submitResult['code'] == 0) {
         signedCount++;
       }
    }

    _updateEventSubtitle(event, signedCount, total);
  }

  // =========================================================================
  // 🌟 高级算法：在中心点半径内生成一个随机漂移点（模拟真人在教室里的位置）
  // =========================================================================
  Map<String, double> _getRandomOffsetPoint(double centerLat, double centerLng, double maxRadiusM) {
    // 地球子午线周长约 40008000 米，1 度纬度约 111133 米
    const double metersPerDegreeLat = 111133.0;
    // 经度对应的米数随纬度变化
    final double metersPerDegreeLng = metersPerDegreeLat * math.cos(centerLat * math.pi / 180.0);

    // 随机距离：取最大半径的 5% 到 30% 之间，保证绝对在圈内，又不会太离谱
    final double randomRatio = 0.05 + (math.Random().nextDouble() * 0.25);
    final double randomDistance = maxRadiusM * randomRatio;

    // 随机角度 (0 到 2π)
    final double randomAngle = math.Random().nextDouble() * 2 * math.pi;

    // 计算经纬度偏移量
    final double deltaLat = (randomDistance * math.sin(randomAngle)) / metersPerDegreeLat;
    final double deltaLng = (randomDistance * math.cos(randomAngle)) / metersPerDegreeLng;

    return {
      'lat': centerLat + deltaLat,
      'lng': centerLng + deltaLng,
    };
  }

  // 抽离出来更新状态的方法
  void _updateEventSubtitle(TimelineEvent event, int signedCount, int total) {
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