import 'dart:async';
import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:dio_smart_retry/dio_smart_retry.dart';
import 'package:hive_ce/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../constants/endpoints.dart';
import '../../diagnostics.dart';
import '../../features/authentication/data/device_identity.dart';
import '../../features/authentication/presentation/auth_session.dart';
import '../../utils/cachefor_extension.dart';

part 'network_repository.g.dart';

/// A repository class that extends _$NetworkRepository to handle network-related operations.
/// This class serves as an abstraction layer for managing network requests and responses,
/// providing a clean interface for the rest of the application to interact with network data.
@Riverpod(keepAlive: true)
class NetworkRepository extends _$NetworkRepository {
  @override
  Dio build() {
    final Dio dio = Dio(
      BaseOptions(
        baseUrl: Endpoints.baseUrl,
        // Defaults were unlimited — hung HTTPS left 绘本 etc. spinning forever.
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
      ),
    );
    // Accept: application/json"
    dio.options.headers['Accept'] = 'application/json';

    // Content-Type: application/json
    dio.options.headers['Content-Type'] = 'application/json';

    if (Endpoints.apiKey.isNotEmpty) {
      dio.options.headers['x-api-key'] = Endpoints.apiKey;
    }

    /// Add Logger for debugging
    dio.interceptors
      ..add(
        LogInterceptor(
          // Never stringify full tapbook / catalog JSON on the UI isolate.
          responseBody: false,
          requestBody: false,
          logPrint: (Object object) {
            /// Prefer using developer.log for better logging in Flutter
            /// and secure logging practices. Truncate so a 1000-book catalog
            /// body is not copied onto the UI isolate during a tab open.
            final String text = object.toString();
            developer.log(
              text.length > 1500 ? '${text.substring(0, 1500)}…' : text,
            );
          },
        ),
      )
      ..add(
        // One-time auth codes (WeChat OAuth / SMS) must never be retried:
        // a 502 + smart-retry burns the code and looks like "can't register".
        RetryInterceptor(
          dio: dio,
          retryEvaluator: (DioException error, int attempt) {
            final String path = error.requestOptions.path;
            if (_isOneShotAuthPath(path)) {
              return false;
            }
            return DefaultRetryEvaluator(
              defaultRetryableStatuses,
            ).evaluate(error, attempt);
          },
        ),
      )
      ..add(
        DioCacheInterceptor(options: CacheOptions(store: MemCacheStore())),
      ) // dio_cache_interceptor
      ..add(_AuthRecoveryInterceptor(dio, ref));
    dio.interceptors.add(diagnostics.interceptor);
    return dio;
  }

  static bool _isOneShotAuthPath(String path) {
    final String p = path.toLowerCase();
    return p.contains('auth/wechat') ||
        p.contains('auth/sms') ||
        p.contains('auth/email') ||
        (p.contains('/auth/') && p.endsWith('/login'));
  }

  void setBaseUrl(String baseUrl) {
    state.options.baseUrl = baseUrl;
  }

  void setApiKey(String apiKey) {
    state.options.headers['x-api-key'] = apiKey;
  }

  void setToken(String token) {
    state.options.headers['Authorization'] = 'Bearer $token';

    /// Cache the token for 1 day
    ref.cacheFor(const Duration(days: 1));
  }

  void clearToken() {
    state.options.headers.remove('Authorization');
  }

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    String? baseUrl,
  }) async {
    if (baseUrl != null) {
      state.options.baseUrl = baseUrl;
    }
    return state.get(path, queryParameters: queryParameters);
  }

  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    String? baseUrl,
  }) async {
    if (baseUrl != null) {
      state.options.baseUrl = baseUrl;
    }
    return state.post(path, data: data, queryParameters: queryParameters);
  }
}

const String _kAuthAccessTokenKey = 'authAccessToken';

/// Attaches the saved account token, and renews it once when the server
/// still says 401. Reading aloud was showing「请先登录」after the device-cap
/// or the 7-day token dropped a session the phone still considered logged in.
class _AuthRecoveryInterceptor extends Interceptor {
  _AuthRecoveryInterceptor(this._dio, this._ref);

  final Dio _dio;
  final Ref _ref;
  Future<String?>? _refreshing;

  String? _storedToken() {
    if (!Hive.isBoxOpen('prefs')) return null;
    final String token =
        (Hive.box<String>('prefs').get(_kAuthAccessTokenKey) ?? '').trim();
    return token.isEmpty ? null : token;
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.extra['skip_auth_stamp'] == true) {
      handler.next(options);
      return;
    }
    final String? token = _storedToken();
    if (token != null) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  bool _shouldRecover(DioException error) {
    if (error.response?.statusCode != 401) return false;
    if (error.requestOptions.extra['auth_retried'] == true) return false;
    final String path = error.requestOptions.path.toLowerCase();
    if (path.contains('auth/refresh') ||
        path.contains('auth/login') ||
        path.contains('auth/register') ||
        path.contains('auth/sms') ||
        path.contains('auth/wechat') ||
        path.contains('auth/email')) {
      return false;
    }
    return _storedToken() != null;
  }

  Future<String?> _refresh() {
    final Future<String?>? pending = _refreshing;
    if (pending != null) return pending;
    final Future<String?> work = _refreshOnce();
    _refreshing = work;
    return work.whenComplete(() {
      if (identical(_refreshing, work)) _refreshing = null;
    });
  }

  Future<String?> _refreshOnce() async {
    final String? token = _storedToken();
    if (token == null) return null;
    final Dio bare = Dio(
      BaseOptions(
        baseUrl: _dio.options.baseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
        headers: <String, dynamic>{
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          if ('${_dio.options.headers['x-api-key'] ?? ''}'.isNotEmpty)
            'x-api-key': _dio.options.headers['x-api-key'],
        },
      ),
    );
    try {
      final String deviceId = await resolveAcquireDeviceId();
      final Response<dynamic> response = await bare.post<dynamic>(
        'api/auth/refresh',
        data: <String, dynamic>{
          'device_id': deviceId,
          'device_label': acquireDeviceLabel(),
        },
      );
      final Object? data = response.data;
      if (data is! Map) return null;
      final Map<String, dynamic> json = data is Map<String, dynamic>
          ? data
          : Map<String, dynamic>.from(data);
      final String next = '${json['access_token'] ?? ''}'.trim();
      if (next.isEmpty) return null;
      final Object? user = json['user'];
      final Map<String, dynamic> profile = user is Map<String, dynamic>
          ? user
          : (user is Map
                ? Map<String, dynamic>.from(user)
                : <String, dynamic>{});
      final String email = '${profile['email'] ?? ''}'.trim();
      if (email.isNotEmpty) {
        await _ref.read(authSessionProvider.notifier).signIn(
          accessToken: next,
          email: email,
          displayName: profile['display_name'] as String?,
          memberNo: profile['member_no'] as String?,
        );
      } else if (Hive.isBoxOpen('prefs')) {
        await Hive.box<String>('prefs').put(_kAuthAccessTokenKey, next);
        _dio.options.headers['Authorization'] = 'Bearer $next';
      }
      return next;
    } on DioException {
      return null;
    } finally {
      bare.close(force: true);
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (!_shouldRecover(err)) {
      handler.next(err);
      return;
    }
    final String? next = await _refresh();
    if (next == null || next.isEmpty) {
      handler.next(err);
      return;
    }
    final RequestOptions req = err.requestOptions;
    req.headers['Authorization'] = 'Bearer $next';
    req.extra['auth_retried'] = true;
    try {
      final Response<dynamic> response = await _dio.fetch<dynamic>(req);
      handler.resolve(response);
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }
}
