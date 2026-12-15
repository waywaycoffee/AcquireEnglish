import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:common_learn_english/features/reading/data/tap_page_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final Directory root;
  @override
  Future<String> getApplicationSupportPath() async => root.path;
}

class _Client extends Fake implements HttpClient {
  int requests = 0;
  int closed = 0;
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests++;
    return _Request(url.path);
  }

  @override
  void close({bool force = false}) {
    if (force) closed++;
  }
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.path);
  final String path;

  @override
  Future<HttpClientResponse> close() async => _Response(path);
}

class _Response extends Fake implements HttpClientResponse {
  _Response(this.path);
  final String path;
  @override
  int get statusCode => 200;
  @override
  int get contentLength => -1;

  Stream<List<int>> _body() async* {
    if (path == '/error') {
      yield '<html>Missing</html>'.codeUnits;
      return;
    }
    yield <int>[0xff, 0xd8, 0xff];
    if (path == '/large') {
      yield Uint8List(4 << 20);
      throw StateError('Oversize response was not stopped');
    }
    yield <int>[0xd9];
  }

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _body().listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

void main() {
  test(
    'rejects error pages and overflows, publishes only finished images',
    () async {
      final Directory root = await Directory.systemTemp.createTemp(
        'tap-image-',
      );
      final PathProviderPlatform previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(root);
      addTearDown(() async {
        PathProviderPlatform.instance = previous;
        await root.delete(recursive: true);
      });
      final _Client client = _Client();
      await HttpOverrides.runZoned(() async {
        for (final String path in <String>['error', 'large']) {
          final String url = 'https://reader.test/$path';
          expect(await TapPageImageCache.fileFor(url), isNull);
          expect(await TapPageImageCache.cached(url), isNull);
        }
        const String url = 'https://reader.test/good';
        final Future<File?> download = TapPageImageCache.fileFor(url);
        expect(TapPageImageCache.fileFor(url), same(download));
        final File file = (await download)!;
        expect(await file.readAsBytes(), <int>[0xff, 0xd8, 0xff, 0xd9]);
        expect((await TapPageImageCache.fileFor(url))?.path, file.path);
        expect(file.parent.listSync(), hasLength(1));
        expect(client.requests, 3);
        expect(client.closed, 3);
      }, createHttpClient: (_) => client);
    },
  );
}
