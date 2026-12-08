/// 授权频道（Bob / Volka）视频的封面地址规则。
///
/// 这些片子托管在 OSS，封面由服务端从 mp4 抽帧并缓存到 OSS；直接用
/// YouTube 缩略图（i.ytimg.com）在大陆网络必然加载失败，因此客户端一律
/// 生成本地抽帧接口地址，不再回退 ytimg。
String authorizedFrameCoverPath({required String channel, required String youtubeId}) {
  final String ch = channel.trim().toLowerCase();
  final String key = ch == 'bob' || ch == 'volka' ? ch : 'authorized';
  final String id = youtubeId.trim();
  if (id.isEmpty) return '';
  final String rel = 'misc/word_clips/samples/$key/$id.mp4';
  // w=320：卡片解码宽度只有 160，源图 320 足够清晰，字节数约为 640 版的一半，
  // 首屏封面能更快铺满（每个宽度在服务端各自缓存一次）。
  return '/api/content/media/frame-cover?rel=${Uri.encodeQueryComponent(rel)}&w=320';
}

/// true 表示这个地址是旧的 YouTube 缩略图，需要按新规则替换。
bool isLegacyYoutubeCover(String url) {
  final String low = url.trim().toLowerCase();
  return low.contains('ytimg.com') || low.contains('youtube.com/vi/');
}

/// 已落盘的抽帧封面可能是早期 640px 版本，补上 w=320 让老数据也走小图。
String _normalizeFrameCoverWidth(String url) {
  if (url.isEmpty || !url.contains('/api/content/media/frame-cover')) return url;
  if (url.contains('w=')) return url;
  return '$url${url.contains('?') ? '&' : '?'}w=320';
}

/// 授权片封面判定：能用的原封面优先，旧 YouTube 图或空值则按 id
/// （authorized-<channel>-<youtubeId>）还原抽帧接口地址。
String authorizedFeedCover({required String id, required String coverUrl}) {
  final String raw = _normalizeFrameCoverWidth(coverUrl.trim());
  if (raw.isNotEmpty && !isLegacyYoutubeCover(raw)) return raw;
  if (!id.startsWith('authorized-')) return raw;
  final String rest = id.substring('authorized-'.length);
  final int dash = rest.indexOf('-');
  if (dash <= 0) return raw;
  final String cover = authorizedFrameCoverPath(
    channel: rest.substring(0, dash),
    youtubeId: rest.substring(dash + 1),
  );
  return cover.isEmpty ? raw : cover;
}
