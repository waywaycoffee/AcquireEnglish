import 'dart:async';
import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:dio_smart_retry/dio_smart_retry.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../constants/endpoints.dart';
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
      ); // dio_cache_interceptor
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
