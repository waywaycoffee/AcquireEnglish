import '../../words/domain/syllabus_book.dart';

/// Local helper so scene titles work without importing scene dart in every file.
class VocabSceneTitle {
  static String fromId(String id) {
    const Map<String, String> map = <String, String>{
      'school': '校园学习',
      'travel': '出行交通',
      'food': '饮食购物',
      'home': '家庭起居',
      'social': '社交沟通',
      'emotion': '情绪态度',
      'work': '工作职场',
      'health': '健康医疗',
      'nature': '自然天气',
      'tech': '科技媒体',
      'money': '金钱消费',
      'time': '时间计划',
      'request': '请求礼貌',
      'opinion': '观点看法',
      'other': '其他常用',
    };
    return map[id] ?? id;
  }
}

Map<String, List<SyllabusWord>> guessScenesForSyllabus(SyllabusBook book) {
  final Map<String, List<SyllabusWord>> out = <String, List<SyllabusWord>>{};
  for (final SyllabusWord w in book.words) {
    final String scene = guessSceneId('${w.word} ${w.gloss}');
    (out[scene] ??= <SyllabusWord>[]).add(w);
  }
  const List<String> order = <String>[
    'school',
    'travel',
    'food',
    'home',
    'social',
    'emotion',
    'work',
    'health',
    'nature',
    'tech',
    'money',
    'time',
    'request',
    'opinion',
    'other',
  ];
  final Map<String, List<SyllabusWord>> ordered = <String, List<SyllabusWord>>{};
  for (final String id in order) {
    final List<SyllabusWord>? list = out[id];
    if (list != null && list.isNotEmpty) ordered[id] = list;
  }
  return ordered;
}

String guessSceneId(String hay) {
  final String t = hay.toLowerCase();
  bool has(RegExp r) => r.hasMatch(t);
  if (has(RegExp(
    r'school|class|homework|teacher|student|exam|study|learn|学校|作业|老师|考试|学习',
  ))) {
    return 'school';
  }
  if (has(RegExp(
    r'train|bus|flight|airport|travel|hotel|taxi|火车|飞机|机场|旅行|酒店|交通',
  ))) {
    return 'travel';
  }
  if (has(RegExp(r'eat|food|drink|coffee|restaurant|hungry|吃|喝|咖啡|餐厅|饿'))) {
    return 'food';
  }
  if (has(RegExp(r'home|house|room|sleep|family|家|房间|睡觉|家庭'))) {
    return 'home';
  }
  if (has(RegExp(r'friend|party|meet|hello|朋友|见面|聚会|你好'))) {
    return 'social';
  }
  if (has(RegExp(
    r'happy|sad|worry|afraid|love|feel|sorry|高兴|难过|担心|喜欢|抱歉',
  ))) {
    return 'emotion';
  }
  if (has(RegExp(r'work|job|office|meeting|工作|办公室|会议'))) {
    return 'work';
  }
  if (has(RegExp(r'doctor|hospital|sick|medicine|医生|医院|生病|药'))) {
    return 'health';
  }
  if (has(RegExp(r'weather|rain|sun|park|animal|天气|下雨|公园|动物'))) {
    return 'nature';
  }
  if (has(RegExp(r'phone|computer|internet|video|手机|电脑|网络|视频'))) {
    return 'tech';
  }
  if (has(RegExp(r'money|buy|pay|price|cheap|钱|买|付|价格|便宜'))) {
    return 'money';
  }
  if (has(RegExp(r'time|today|tomorrow|week|plan|时间|今天|明天|计划'))) {
    return 'time';
  }
  if (has(RegExp(r'please|could you|would you|can you|请|能不能|可以吗'))) {
    return 'request';
  }
  if (has(RegExp(r'think|believe|agree|opinion|觉得|认为|同意'))) {
    return 'opinion';
  }
  return 'other';
}
