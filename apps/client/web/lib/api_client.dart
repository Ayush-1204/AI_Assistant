import 'dart:typed_data';

import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:dio/dio.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'ui/feedback.dart';

class ApiClient {
  static const String baseUrl = 'http://localhost:8000';
  final Dio _dio;
  String? _authToken;
  double? _lat;
  double? _lon;
  bool _isLocalOnly = false;
  http.Client? _activeStreamClient;

  /// Called when an authenticated request comes back 401 (expired or invalid session).
  void Function()? onUnauthorized;

  ApiClient() : _dio = Dio(BaseOptions(baseUrl: baseUrl)) {
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        if (_authToken != null) {
          options.headers['Authorization'] = 'Bearer $_authToken';
        }
        if (_lat != null && _lon != null) {
          options.headers['X-User-Lat'] = _lat.toString();
          options.headers['X-User-Lon'] = _lon.toString();
        }
        if (_isLocalOnly) {
          options.headers['X-Local-Only'] = 'True';
        }
        return handler.next(options);
      },
      onError: (e, handler) {
        final status = e.response?.statusCode;
        if (e.response == null &&
            (e.type == DioExceptionType.connectionError ||
                e.type == DioExceptionType.connectionTimeout ||
                e.type == DioExceptionType.unknown)) {
          showConnectionErrorOnce();
        } else if (status == 401 && _authToken != null && !e.requestOptions.path.startsWith('/auth/')) {
          onUnauthorized?.call();
        } else if (status != null && status >= 500) {
          showErrorToast('Server error ($status). Please try again.');
        }
        return handler.next(e);
      },
    ));
  }

  void setToken(String? token) {
    _authToken = token;
  }

  String? get token => _authToken;

  void setLocation(double lat, double lon) {
    _lat = lat;
    _lon = lon;
  }

  void setLocalOnly(bool value) {
    _isLocalOnly = value;
  }

  bool get isLocalOnly => _isLocalOnly;
  bool get isAuthenticated => _authToken != null;

  /// POST /auth/login — uses OAuth2PasswordRequestForm (x-www-form-urlencoded)
  /// Backend uses `username` field to accept email
  Future<String?> loginWithEmail(String email, String password) async {
    try {
      final response = await _dio.post(
        '/auth/login',
        data: 'username=${Uri.encodeComponent(email)}&password=${Uri.encodeComponent(password)}',
        options: Options(
          contentType: 'application/x-www-form-urlencoded',
        ),
      );
      return response.data['access_token'];
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Login failed');
    }
  }

  /// POST /auth/register — JSON body: {email, full_name, password}
  Future<void> registerUser(String email, String fullName, String password) async {
    try {
      await _dio.post('/auth/register', data: {
        'email': email,
        'full_name': fullName,
        'password': password,
      });
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Registration failed');
    }
  }

  /// GET /auth/google/init — PUBLIC, no JWT required. Returns Google consent URL.
  Future<String?> getGoogleInitUrl([String? frontendUrl]) async {
    try {
      final queryStr = frontendUrl != null ? '?frontend_url=${Uri.encodeComponent(frontendUrl)}' : '';
      final response = await _dio.get('/auth/google/init$queryStr');
      return response.data['authorization_url'];
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to get Google auth URL');
    }
  }

  /// GET /auth/google/login — JWT required. Used by Settings to link Google to existing account.
  Future<String?> getGoogleLinkUrl() async {
    try {
      final response = await _dio.get('/auth/google/login');
      return response.data['authorization_url'];
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to get Google link URL');
    }
  }

  Future<List<dynamic>> fetchNotes() async {
    try {
      final response = await _dio.get('/notes');
      return response.data['data'] ?? [];
    } catch (_) {
      return [];
    }
  }



  Future<void> uploadDocument(String title, List<int> bytes, String filename) async {
    try {
      final formData = FormData.fromMap({
        'title': title,
        'file': MultipartFile.fromBytes(bytes, filename: filename),
      });
      await _dio.post(
        '/documents/upload',
        data: formData,
      );
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Document upload failed');
    }
  }

  Future<List<dynamic>> fetchDocuments({bool isDeleted = false}) async {
    try {
      final response = await _dio.get('/documents', queryParameters: {'is_deleted': isDeleted});
      return response.data as List<dynamic>;
    } catch (_) {
      return [];
    }
  }

  Future<void> deleteDocument(int documentId, {bool hard = false}) async {
    try {
      await _dio.delete('/documents/$documentId', queryParameters: {'hard': hard});
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Document delete failed');
    }
  }

  Future<void> bulkDeleteDocuments(List<int> documentIds, {bool hard = false}) async {
    try {
      await _dio.post('/documents/bulk-delete', data: {
        'document_ids': documentIds,
        'hard': hard,
      });
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Bulk delete failed');
    }
  }



  Future<List<dynamic>> fetchMemories() async {
    try {
      final response = await _dio.get('/memory');
      return response.data as List<dynamic>;
    } catch (_) {
      return [];
    }
  }

  Future<List<dynamic>> fetchTasks() async {
    try {
      final response = await _dio.get('/tasks');
      return response.data as List<dynamic>;
    } catch (_) {
      return [];
    }
  }

  Future<dynamic> createTask(Map<String, dynamic> data) async {
    try {
      final response = await _dio.post('/tasks', data: data);
      return response.data;
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Create task failed');
    }
  }

  Future<void> updateTaskStatus(String taskId, String status) async {
    try {
      await _dio.put('/tasks/$taskId', data: {'status': status});
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Update task failed');
    }
  }

  Future<void> deleteTask(String taskId) async {
    try {
      await _dio.delete('/tasks/$taskId');
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Delete task failed');
    }
  }

  Future<Map<String, dynamic>> fetchConversation(int conversationId) async {
    try {
      final response = await _dio.get('/conversations/$conversationId');
      return response.data as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  Future<List<dynamic>> fetchConversations() async {
    try {
      final response = await _dio.get('/conversations');
      return response.data as List<dynamic>;
    } catch (_) {
      return [];
    }
  }



  Future<Map<String, dynamic>> fetchWeatherWidget() async {
    try {
      final response = await _dio.get('/dashboard/widgets/weather');
      return response.data as Map<String, dynamic>;
    } catch (_) {
      return {'id': 'weather', 'title': 'Error loading weather'};
    }
  }

  Future<Map<String, dynamic>> fetchCalendarWidget() async {
    try {
      final response = await _dio.get('/dashboard/widgets/calendar');
      return response.data as Map<String, dynamic>;
    } catch (_) {
      return {'id': 'calendar', 'title': 'Error loading calendar'};
    }
  }

  Future<Map<String, dynamic>> fetchNewsWidget() async {
    try {
      final response = await _dio.get('/dashboard/widgets/news');
      return response.data as Map<String, dynamic>;
    } catch (_) {
      return {'id': 'news', 'title': 'Error loading news'};
    }
  }

  Future<List<dynamic>> fetchCalendarEvents({int? year, int? month}) async {
    try {
      String path = '/dashboard/calendar/events';
      if (year != null && month != null) {
        path += '?year=$year&month=$month';
      }
      final response = await _dio.get(path);
      return response.data['events'] ?? [];
    } catch (_) {
      return [];
    }
  }

  Future<void> createCalendarEvent(String summary, String description, String startTime, String endTime) async {
    try {
      await _dio.post('/dashboard/calendar/events', data: {
        'summary': summary,
        'description': description,
        'start_time': startTime,
        'end_time': endTime,
      });
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to create event');
    }
  }

  Future<void> deleteCalendarEvent(String eventId) async {
    try {
      await _dio.delete('/dashboard/calendar/events/$eventId');
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to delete event');
    }
  }

  Future<void> updateCalendarEvent(String eventId, Map<String, dynamic> updates) async {
    try {
      await _dio.patch('/dashboard/calendar/events/$eventId', data: updates);
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to update event');
    }
  }

  Future<int> createConversation(String title) async {
    try {
      final response = await _dio.post('/conversations', data: {'title': title});
      return response.data['id'] as int;
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to create conversation');
    }
  }

  Future<void> updateConversationTitle(int id, String newTitle) async {
    try {
      await _dio.patch('/conversations/$id', data: {'title': newTitle});
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to update conversation title');
    }
  }

  Future<String?> generateConversationTitle(int id, String aiResponse) async {
    try {
      final response = await _dio.post('/conversations/$id/generate-title', data: {'ai_response': aiResponse});
      return response.data['title'] as String?;
    } on DioException {
      // Non-fatal, just return null if it fails
      return null;
    }
  }

  Future<void> truncateConversation(int conversationId, int fromIndex) async {
    try {
      await _dio.post('/conversations/$conversationId/truncate', data: {'from_index': fromIndex});
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to truncate conversation');
    }
  }


  Future<void> updateConversationPin(int conversationId, bool isPinned) async {
    try {
      await _dio.patch('/conversations/$conversationId', data: {'is_pinned': isPinned});
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to update conversation pin');
    }
  }

  Future<void> deleteConversation(int conversationId) async {
    try {
      await _dio.delete('/conversations/$conversationId');
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to delete conversation');
    }
  }

  WebSocketChannel connectToVoiceStream(String conversationId) {
    final tokenParam = _authToken != null ? '?token=${Uri.encodeComponent(_authToken!)}' : '';
    final wsUrl = Uri.parse('ws://localhost:8000/voice/$conversationId$tokenParam');
    return WebSocketChannel.connect(wsUrl);
  }

  WebSocketChannel connectToDictationStream() {
    final tokenParam = _authToken != null ? '?token=${Uri.encodeComponent(_authToken!)}' : '';
    final wsUrl = Uri.parse('ws://localhost:8000/voice/dictate$tokenParam');
    return WebSocketChannel.connect(wsUrl);
  }

  Future<Uint8List> textToSpeech(String text) async {
    try {
      final response = await _dio.post(
        '/voice/tts',
        data: {'text': text},
        options: Options(responseType: ResponseType.bytes),
      );
      // Backend returns a fully-buffered MP3 response
      final data = response.data;
      if (data is Uint8List) return data;
      if (data is List<int>) return Uint8List.fromList(data);
      throw Exception('Unexpected TTS response type: ${data.runtimeType}');
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'TTS request failed');
    }
  }

  Future<String> transcribeAudio(List<int> bytes) async {
    try {
      final formData = FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: 'audio.webm'),
      });
      final response = await _dio.post(
        '/voice/transcribe',
        data: formData,
      );
      return response.data['text'] ?? '';
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'STT request failed');
    }
  }

  Future<Map<String, dynamic>> sendChatMessage(String conversationId, String message, {bool isRegenerate = false, List<String>? images}) async {
    try {
      final intId = int.tryParse(conversationId) ?? (throw Exception("Invalid Conversation ID"));
      
      final Map<String, dynamic> data = {
        'conversation_id': intId, 
        'message': message,
        'is_regenerate': isRegenerate,
      };
      
      if (images != null && images.isNotEmpty) {
         data['images'] = images;
      }
      
      final response = await _dio.post(
        '/chat',
        data: data,
      );
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Chat request failed');
    }
  }

  Stream<String> sendChatMessageStream(String conversationId, String message, {bool isRegenerate = false, List<String>? images}) async* {
    final intId = int.tryParse(conversationId) ?? (throw Exception("Invalid Conversation ID"));
    
    final Map<String, dynamic> payload = {
      'conversation_id': intId, 
      'message': message,
      'is_regenerate': isRegenerate,
    };
    
    if (images != null && images.isNotEmpty) {
       payload['images'] = images;
    }
    
    final request = http.Request('POST', Uri.parse('$baseUrl/chat/stream'));
    if (_authToken != null) {
       request.headers['Authorization'] = 'Bearer $_authToken';
    }
    if (_lat != null) request.headers['X-User-Lat'] = _lat.toString();
    if (_lon != null) request.headers['X-User-Lon'] = _lon.toString();
    request.headers['Content-Type'] = 'application/json';
    request.headers['Accept'] = 'text/event-stream';
    request.headers['Cache-Control'] = 'no-cache';
    request.body = jsonEncode(payload);

    yield* _sse(request, 'Stream failed');
  }

  /// Sends an SSE request and yields each `data:` payload.
  /// Bytes are decoded as one continuous UTF-8 stream so emoji / Hindi characters
  /// split across network chunks are not turned into "�".
  Stream<String> _sse(http.Request request, String failureLabel) async* {
    _activeStreamClient?.close();
    final client = http.Client();
    _activeStreamClient = client;
    try {
      final response = await client.send(request);
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        if (response.statusCode == 401 && _authToken != null) onUnauthorized?.call();
        String detail = body;
        try {
          final decoded = jsonDecode(body);
          if (decoded is Map && decoded['detail'] != null) detail = decoded['detail'].toString();
        } catch (_) {}
        throw Exception('$failureLabel (${response.statusCode}): $detail');
      }
      final lines = response.stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());
      await for (var line in lines) {
        line = line.trim();
        if (line.startsWith('data: ')) {
          yield line.substring(6);
        }
      }
    } finally {
      client.close();
      // Only clear the handle if a newer stream hasn't replaced it.
      if (identical(_activeStreamClient, client)) _activeStreamClient = null;
    }
  }

  void abortChatStream() {
    _activeStreamClient?.close();
    _activeStreamClient = null;
  }

  /// POST /chat/approve-plan — executes approved tool steps and streams back the final response
  Stream<String> approvePlanStream(int conversationId, List<Map<String, dynamic>> approvedSteps) async* {
    final payload = {
      'conversation_id': conversationId,
      'approved_steps': approvedSteps,
    };

    final request = http.Request('POST', Uri.parse('$baseUrl/chat/approve-plan'));
    if (_authToken != null) request.headers['Authorization'] = 'Bearer $_authToken';
    request.headers['Content-Type'] = 'application/json';
    request.headers['Accept'] = 'text/event-stream';
    request.body = jsonEncode(payload);

    yield* _sse(request, 'approve-plan failed');
  }

  /// GET /media/image-search — image URLs for a short query (step-by-step widget illustrations).
  Future<List<String>> searchImages(String query, {int count = 1}) async {
    try {
      final response = await _dio.get('/media/image-search', queryParameters: {'q': query, 'count': count});
      final images = response.data['images'];
      return images is List ? images.map((e) => e.toString()).toList() : const [];
    } catch (_) {
      return const [];
    }
  }

  /// GET /market/stock — a year of daily prices + fundamentals for the stock widget.
  Future<Map<String, dynamic>> fetchStock(String symbol) async {
    try {
      final response = await _dio.get('/market/stock', queryParameters: {'symbol': symbol});
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Market data unavailable');
    }
  }

  /// PATCH a widget's saved state (checklist ticks) inside an assistant message.
  Future<void> updateWidgetState(int conversationId, int messageIndex, String widgetId, List<String> checkedIds) async {
    try {
      await _dio.patch(
        '/conversations/$conversationId/messages/$messageIndex/widgets/${Uri.encodeComponent(widgetId)}',
        data: {'checked': checkedIds},
      );
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to save');
    }
  }

  // ── Scheduled Tasks ──────────────────────────────────────────────────────
  Future<List<dynamic>> fetchScheduledTasks() async {
    try {
      final response = await _dio.get('/scheduled-tasks');
      return response.data as List<dynamic>;
    } catch (_) {
      return [];
    }
  }

  Future<dynamic> createScheduledTask({
    required String label,
    required String directive,
    String? cronExpression,
    DateTime? runAt,
    DateTime? endRepeatAt,
  }) async {
    final body = {
      'label': label,
      'directive': directive,
      if (cronExpression != null) 'cron_expression': cronExpression,
      if (runAt != null) 'run_at': runAt.toUtc().toIso8601String(),
      if (endRepeatAt != null) 'end_repeat_at': endRepeatAt.toUtc().toIso8601String(),
      'timezone_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
    };
    try {
      final response = await _dio.post('/scheduled-tasks', data: body);
      return response.data;
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to create scheduled job');
    }
  }

  Future<dynamic> updateScheduledTask({
    required int id,
    String? label,
    String? directive,
    String? cronExpression,
    DateTime? runAt,
    DateTime? endRepeatAt,
  }) async {
    final body = {
      if (label != null) 'label': label,
      if (directive != null) 'directive': directive,
      if (cronExpression != null) 'cron_expression': cronExpression,
      if (runAt != null) 'run_at': runAt.toUtc().toIso8601String(),
      if (endRepeatAt != null) 'end_repeat_at': endRepeatAt.toUtc().toIso8601String(),
      'timezone_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
    };
    try {
      final response = await _dio.patch('/scheduled-tasks/$id', data: body);
      return response.data;
    } on DioException catch (e) {
      throw Exception(e.response?.data?['detail'] ?? 'Failed to update scheduled job');
    }
  }

  Future<void> deleteScheduledTask(int id) async {
    await _dio.delete('/scheduled-tasks/$id');
  }

  Future<dynamic> toggleScheduledTask(int id) async {
    final response = await _dio.patch('/scheduled-tasks/$id/toggle');
    return response.data;
  }

  Future<dynamic> registerCalendarWatch() async {
    try {
      final response = await _dio.post('/dashboard/calendar/watch');
      return response.data;
    } catch (e) {
      print('Failed to register calendar watch: $e');
      return null;
    }
  }
}


