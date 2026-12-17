import 'api_service.dart';
import '../utils/encrypt.dart';
import '../utils/logger.dart';
import '../utils/storage.dart';
import '../models/active.dart';
import '../models/course.dart';

class CXCourseApi extends Api {
  CXCourseApi([super.user]);

  /// 获取课程列表
  static Future<Map<String, dynamic>?> getCourses() async {
    final url = 'https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&getTchClazzType=1&mcode=';

    final response = await ApiService.sendRequest(url);
    return response?.data;
  }

  /// 获取处理后的课程列表
  static Future<List<Course>?> getCoursesList() async {
    final coursesData = await getCourses();

    if (coursesData == null || coursesData['result'] != 1) {
      return null;
    }

    List<Course> courses = [];
    List<dynamic> channelList = coursesData['channelList'];

    for (var channel in channelList) {
      if (channel['content']['course'] != null) {
        courses.add(Course.fromCXJson(channel));
      }
    }

    return courses.where((course) => course.state).toList();
  }

  /// 获取加入课程时间作为参数
  Future<String?> getJoinClassTime(String courseId, String classId, String cpi) async {
    final url = 'https://mooc1-api.chaoxing.com/gas/clazzperson';
    final params = {
      'courseid': courseId,
      'clazzid': classId,
      'userid': user!.uid,
      'personid': cpi,
      'view': 'json',
      'fields': 'clazzid,popupagreement,personid,clazzname,createtime'
    };

    final response = await ApiService.sendRequest(url, params: params);
    if (response == null) return null;

    return response.data['data'][0]['createtime'];
  }

  /// 获取任务活动列表
  Future<Map<String, dynamic>?> getTaskActivityList(String courseId, String classId, String cpi, String joinClassTime) async {
    final url = 'https://mobilelearn.chaoxing.com/ppt/activeAPI/taskactivelist';

    final params = {
      'courseId': courseId,
      'classId': classId,
      'uid': user!.uid,
      'cpi': cpi,
      'joinclasstime': joinClassTime
    };
    params.addAll(EncryptionUtil.getEncParams(params));

    final response = await ApiService.sendRequest(url, method: 'GET', params: params);
    return response?.data;
  }

  /// 获取任务活动列表（Web）
  static Future<Map<String, dynamic>?> getTaskActivityListWeb(String courseId, String classId) async {
    final url = 'https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist';

    final timeStampMS = DateTime.now().millisecondsSinceEpoch.toString();
    final params = {
      'fid': '0',
      'courseId': courseId,
      'classId': classId,
      'showNotStartedActive': '0',
      '_': timeStampMS
    };

    final response = await ApiService.sendRequest(url, method: 'GET', params: params);
    return response?.data;
  }

  /// 获取合并处理后的活动列表
  Future<List<Active>?> getActiveList(String courseId, String classId, String cpi) async {
    final joinClassTime = await getJoinClassTime(courseId, classId, cpi) ?? '';

    final results = await Future.wait([
      getTaskActivityList(courseId, classId, cpi, joinClassTime),
      getTaskActivityListWeb(courseId, classId),
    ]);

    final taskData = results[0];
    final webTaskData = results[1];

    if (taskData == null || webTaskData == null) {
      return null;
    }

    List<Active> contentList = [];
    List<dynamic> activeList = taskData['activeList'];
    List<dynamic> webActiveList = webTaskData['data']['activeList'];

    Map<String, dynamic> activeMap = {
      for (var activeItem in webActiveList) activeItem['id'].toString(): activeItem
    };

    for (var activeData in activeList) {
      Active active = Active.fromJson(activeData);
      String activeId = activeData['id'].toString();

      if (activeMap.containsKey(activeId)) {
        var activeItem = activeMap[activeId];
        if (active.status) {
          if (active.description.isEmpty) {
            active.description = activeItem['nameFour'];
          }
        }

        if (active.activeType == ActiveType.signIn ||
            active.activeType == ActiveType.signOut) {
          final otherId = activeItem['otherId'];
          if (otherId != null) {
            try {
              active.signType = getSignTypeFromIndex(int.parse(otherId));
            } catch (e) {
              logger.e('解析 otherId 失败：$otherId, 错误：$e');
            }
          }
        }
      }
      contentList.add(active);
    }

    return contentList;
  }
}

class RCCourseApi extends Api {
  RCCourseApi([super.user]);

  // userId -> [bearerToken, lessonToken]
  static final Map<String, List<String>> _tokens = {};

  // userId -> lessonId，记录当前 token 属于哪堂课，防止跨课堂复用旧 token
  static final Map<String, String> _tokenLessonIds = {};

  /// 当前一键直签默认 source：
  /// 开关 use_source_91=true → 91（免 ticket 兼容）
  /// 开关 false → 21（需要 ticket，动态码请走扫码）
  static int get preferredSource {
    final use91 = StorageManager.prefs.getBool('use_source_91') ?? true;
    return use91 ? 91 : 21;
  }

  /// 获取当前用户的 bearerToken
  String? get bearerToken => _tokens[user!.uid]?[0];

  /// 获取当前用户的 lessonToken
  String? get lessonToken => _tokens[user!.uid]?[1];

  /// 当前 token 对应哪堂课
  String? get currentLessonId => _tokenLessonIds[user!.uid];

  void _setToken(String bearerToken, String lessonToken, [String? lessonId]) {
    _tokens[user!.uid] = [bearerToken, lessonToken];
    if (lessonId != null && lessonId.isNotEmpty) {
      _tokenLessonIds[user!.uid] = lessonId;
    }
  }

  /// 清空该用户的 token 缓存
  void clearToken() {
    _tokens.remove(user?.uid);
    _tokenLessonIds.remove(user?.uid);
  }

  static Future<Map<String, dynamic>?> getCourses() async {
    final url = '/v/course_meta/learning_list/';
    final response = await ApiService.sendRequest(url);
    return response?.data;
  }

  /// 获取正在上课的课程
  static Future<List<dynamic>?> getOnLesson() async {
    final url = '/api/v3/classroom/on-lesson';
    final response = await ApiService.sendRequest(url);
    if (response?.data['code'] == 0) {
      return response?.data['data']['onLessonClassrooms'];
    }
    return null;
  }

  /// 获取处理后的课程列表
  static Future<List<Course>?> getCoursesList([List<dynamic>? onLessonCourses]) async {
    late Map<String, dynamic>? courses;
    if (onLessonCourses == null) {
      final results = await Future.wait([getCourses(), getOnLesson()]);
      courses = results[0] as Map<String, dynamic>?;
      onLessonCourses = results[1] as List<dynamic>?;
    } else {
      courses = await getCourses();
    }

    if (courses == null || onLessonCourses == null) {
      return null;
    }
    if (courses['data'].isEmpty || courses['data'].isEmpty) {
      return null;
    }

    Map<String, dynamic> coursesMap = {
      for (var courseItem in courses['data']) courseItem['course_id'].toString(): courseItem
    };

    List<Course> contentList = [];

    for (var onLessonCourseItem in onLessonCourses) {
      final String courseId = onLessonCourseItem['courseId'];
      if (coursesMap.containsKey(courseId)) {
        var courseItem = coursesMap[courseId];
        courseItem['lesson_id'] = onLessonCourseItem['lessonId'];
        final courseObject = Course.fromRCJson(courseItem);
        contentList.add(courseObject);
      }
    }

    return contentList;
  }

  /// 签到
  /// - 动态二维码：source=21，必须带 ticket
  /// - 一键直签：默认 source=preferredSource（91/21）
  /// - 位置签到：不走这里，走 submitLocationCheckIn 的 source=27
  Future<int?> checkIn(
    String lessonId, {
    String? ticket,
    bool joinIfNotIn = false,
    int? source,
  }) async {
    final url = '/api/v3/lesson/checkin';
    final actualSource = source ?? preferredSource;

    final jsonData = <String, dynamic>{
      'source': actualSource,
      'lessonId': lessonId,
      'joinIfNotIn': joinIfNotIn,
    };

    if (ticket != null && ticket.isNotEmpty) {
      jsonData['ticket'] = ticket;
    }

    final response = await ApiService.sendRequest(
      url,
      method: 'POST',
      body: jsonData,
      userId: user?.uid,
    );
    if (response == null) return null;

    final data = response.data;
    final int code = data['code'];
    if (code == 0) {
      final bearer = response.headers.value('set-auth') ?? bearerToken ?? '';
      final lessonToken = data['data']?['lessonToken']?.toString() ?? '';
      if (bearer.isNotEmpty) {
        _setToken(bearer, lessonToken, lessonId);
      } else {
        // 即使没拿到新 bearer，也至少绑定一次 lessonToken 和 lessonId
        _setToken(bearerToken ?? '', lessonToken, lessonId);
      }
      return 0;
    } else {
      return code;
    }
  }

  /// 新版扫码流程：
  /// /app/scan → 判断 dynamic_checkin → /qr-code/verify → ticket → /lesson/checkin(source:21)
  Future<int?> scan(String qrCodeUrl) async {
    // 官方字段是 scan_url；旧版/兼容字段是 url
    var scanResp = await ApiService.sendRequest(
      '/api/v3/app/scan',
      method: 'POST',
      body: {'scan_url': qrCodeUrl},
      userId: user?.uid,
    );

    if (scanResp == null || scanResp.data['code'] != 0) {
      scanResp = await ApiService.sendRequest(
        '/api/v3/app/scan',
        method: 'POST',
        body: {'url': qrCodeUrl},
        userId: user?.uid,
      );
    }

    if (scanResp == null) return null;

    final scanJson = scanResp.data;
    final int scanCode = scanJson['code'];
    if (scanCode != 0) return scanCode;

    final scanData = (scanJson['data'] is Map)
        ? Map<String, dynamic>.from(scanJson['data'])
        : <String, dynamic>{};

    final type = scanData['type']?.toString();
    final lessonIdFromScan =
        (scanData['value'] ?? scanData['lessonId'])?.toString();

    // 非动态码：兼容旧逻辑，直接签到
    if (type != 'dynamic_checkin' &&
        lessonIdFromScan != null &&
        lessonIdFromScan.isNotEmpty) {
      return await checkIn(
        lessonIdFromScan,
        source: 21,
        joinIfNotIn: true,
      );
    }

    // 动态码：先 verify 拿 ticket
    final verifyResp = await ApiService.sendRequest(
      '/api/v3/app/qr-code/verify',
      method: 'POST',
      headers: {'X-App-Flow': 'v3'},
      body: {
        'qrContent': qrCodeUrl,
        'qrTime': DateTime.now().millisecondsSinceEpoch,
      },
      userId: user?.uid,
    );

    if (verifyResp == null) return null;

    final verifyJson = verifyResp.data;
    final int verifyCode = verifyJson['code'];
    if (verifyCode != 0) return verifyCode;

    final vdata = (verifyJson['data'] is Map)
        ? Map<String, dynamic>.from(verifyJson['data'])
        : <String, dynamic>{};

    final ticket = vdata['ticket']?.toString();
    final lessonId =
        (vdata['lessonId'] ?? vdata['value'] ?? lessonIdFromScan)?.toString();

    if (lessonId == null || lessonId.isEmpty) {
      return -1;
    }

    return await checkIn(
      lessonId,
      ticket: ticket,
      source: 21,
      joinIfNotIn: true,
    );
  }

  /// 获取签到状态
  Future<Map<String, dynamic>?> getCheckIn() async {
    final url = '/api/v3/lesson/location-checkin/eligibility';
    final headers = {'authorization': 'Bearer $bearerToken'};
    final response = await ApiService.sendRequest(
      url,
      headers: headers,
      userId: user?.uid,
    );
    if (response == null) return null;

    return response.data['data'];
  }

  Future<Map<String, dynamic>?> submitLocationCheckIn(
    String lessonId,
    double latitude,
    double longitude,
    String address,
  ) async {
    final url = '/api/v3/lesson/location-checkin/submit';
    final headers = {'authorization': 'Bearer $bearerToken'};
    final jsonData = {
      "lat": latitude.toString(),
      "lng": longitude.toString(),
      "lessonId": lessonId,
      "source": 27,
      "address": address
    };
    final response = await ApiService.sendRequest(
      url,
      method: 'POST',
      headers: headers,
      body: jsonData,
      userId: user?.uid,
    );
    if (response == null) return null;

    return response.data;
  }

  Future<Map<String, dynamic>?> getPresentation(String presentationId) async {
    final url = '/api/v3/lesson/presentation/fetch?presentation_id=$presentationId';
    if (bearerToken == null) {
      return null;
    }
    final headers = {'authorization': 'Bearer $bearerToken'};
    final response = await ApiService.sendRequest(
      url,
      headers: headers,
      userId: user?.uid,
    );
    return response?.data['data'];
  }

  /// 提交答案
  Future<Map<String, dynamic>?> answer(
    String problemId,
    int problemType, {
    bool retry = false,
    int? time,
    List<String>? options,
    String? content,
    List<String>? imageUrls,
  }) async {
    final url = retry
        ? '/api/v3/lesson/problem/retry'
        : '/api/v3/lesson/problem/answer';
    if (bearerToken == null) {
      return null;
    }
    final headers = {'authorization': 'Bearer $bearerToken'};
    final timeStampMS = time ?? DateTime.now().millisecondsSinceEpoch;
    late dynamic result;
    if (problemType == 5) {
      var pics = [];
      if (imageUrls != null) {
        for (var imageUrl in imageUrls) {
          pics.add({
            'pic': imageUrl,
            'thumb': '$imageUrl?imageView2/2/w/568'
          });
        }
      } else {
        pics = [
          {'pic': '', 'thumb': ''}
        ];
      }
      result = {'content': content ?? '', 'pics': pics, 'videos': []};
    } else {
      result = options;
    }
    var jsonData = {
      'problemId': problemId,
      'dt': timeStampMS,
      'problemType': problemType,
      'result': result
    };
    if (retry) {
      jsonData['retry_times'] = null;
      jsonData = {
        'problems': [jsonData]
      };
    }
    final response = await ApiService.sendRequest(
      url,
      method: 'POST',
      headers: headers,
      body: jsonData,
      userId: user?.uid,
    );
    return response?.data;
  }
}