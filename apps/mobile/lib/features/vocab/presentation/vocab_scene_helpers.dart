import '../domain/vocab_scene.dart';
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
      // Word Atlas topics (galaxy / illustrated books).
      'daily': '日常',
      'society': '社会',
      'thinking': '思维',
      'education': '教育',
      'science': '科学',
      'economy': '经济',
      'arts': '艺术',
      'technology': '科技',
      'government': '政治',
      'city': '城市',
      'environment': '环境',
      'history': '历史',
      'sport': '体育',
      'media': '媒体',
    };
    return map[id] ?? id;
  }
}

const List<String> kVocabSceneOrder = <String>[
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

bool isKnownVocabSceneId(String id) {
  final String t = id.trim().toLowerCase();
  if (t.isEmpty) return false;
  return VocabScene.byId(t) != null;
}

/// Prefer syllabus `topic` when it is a VocabScene id; else heuristic guess.
String sceneIdForSyllabusWord(SyllabusWord w) {
  final String topic = w.topic.trim().toLowerCase();
  if (isKnownVocabSceneId(topic)) return topic;
  return guessSceneId('${w.word} ${w.gloss}');
}

Map<String, List<SyllabusWord>> guessScenesForSyllabus(SyllabusBook book) {
  final Map<String, List<SyllabusWord>> out = <String, List<SyllabusWord>>{};
  for (final SyllabusWord w in book.words) {
    final String scene = sceneIdForSyllabusWord(w);
    (out[scene] ??= <SyllabusWord>[]).add(w);
  }
  final Map<String, List<SyllabusWord>> ordered = <String, List<SyllabusWord>>{};
  for (final String id in kVocabSceneOrder) {
    final List<SyllabusWord>? list = out[id];
    if (list != null && list.isNotEmpty) ordered[id] = list;
  }
  // Keep any unexpected topic ids (e.g. atlas-only) after canonical scenes.
  for (final MapEntry<String, List<SyllabusWord>> e in out.entries) {
    if (!ordered.containsKey(e.key) && e.value.isNotEmpty) {
      ordered[e.key] = e.value;
    }
  }
  return ordered;
}

String guessSceneId(String hay) {
  final String t = hay.toLowerCase();
  bool has(RegExp r) => r.hasMatch(t);
  if (has(RegExp(
    r'school|class|homework|teacher|student|exam|study|learn|university|college|lesson|education|knowledge|dictionary|grammar|vocabulary|textbook|campus|教授|学校|作业|老师|考试|学习|教育|知识|课本|大学|词典|语法|词汇|课堂|成绩|分数|作文|阅读|写作|听写',
  ))) {
    return 'school';
  }
  if (has(RegExp(
    r'train|bus|flight|airport|travel|hotel|taxi|ticket|passport|journey|traffic|vehicle|highway|railway|subway|metro|station|voyage|cruise|drive|driving|火车|飞机|机场|旅行|酒店|交通|车票|护照|地铁|车站|公路|街道|驾驶|驾车|开车|旅游|出行|路途',
  ))) {
    return 'travel';
  }
  if (has(RegExp(
    r'eat|food|drink|coffee|restaurant|hungry|thirsty|meal|breakfast|lunch|dinner|kitchen|cook|taste|menu|fruit|vegetable|meat|bread|rice|soup|wine|beer|juice|snack|餐厅|吃饭|喝|咖啡|饿|食物|早餐|午餐|晚餐|厨房|烹饪|味道|水果|蔬菜|肉|面包|米饭|汤|饮料|菜单|美食|零食',
  ))) {
    return 'food';
  }
  if (has(RegExp(
    r'home|house|room|sleep|family|father|mother|parent|brother|sister|daughter|son|baby|door|window|bed|furniture|clothes|wash|clean|apartment|邻居|家|房间|睡觉|家庭|父亲|母亲|父母|兄弟|姐妹|儿子|女儿|婴儿|门|窗|床|家具|衣服|洗涤|打扫|住宅|地板',
  ))) {
    return 'home';
  }
  if (has(RegExp(
    r'friend|party|meet|hello|goodbye|invite|guest|chat|talk|speak|conversation|dance|song|music|movie|film|hobby|club|neighbor|neighbour|introduce|礼貌|朋友|见面|聚会|你好|再见|邀请|客人|聊天|谈话|演讲|舞蹈|歌曲|音乐|电影|爱好|俱乐部|邻居|介绍|社交|交际',
  ))) {
    return 'social';
  }
  if (has(RegExp(
    r'happy|sad|worry|afraid|love|feel|sorry|angry|fear|hate|glad|excited|nervous|lonely|proud|shame|hope|wish|dream|surprise|amazing|wonderful|terrible|mad|calm|cry|laugh|smile|brave|kind|cruel|emotion|mood|高兴|难过|担心|喜欢|抱歉|害怕|生气|爱|恨|感觉|兴奋|紧张|孤独|骄傲|希望|愿望|梦想|惊讶|精彩|可怕|平静|哭|笑|勇敢|善良|情绪|心情|快乐|悲伤|焦虑|失望|满意|幸运|运气',
  ))) {
    return 'emotion';
  }
  if (has(RegExp(
    r'work|job|office|meeting|boss|company|business|career|employee|manager|factory|worker|profession|interview|project|duty|police|soldier|army|law|court|judge|president|government|工作|办公室|会议|老板|公司|职业|员工|经理|工厂|工人|面试|项目|职责|警察|士兵|军队|法律|法院|法官|总统|政府|职场|事业',
  ))) {
    return 'work';
  }
  if (has(RegExp(
    r'doctor|hospital|sick|ill|medicine|health|pain|hurt|disease|fever|cough|headache|dentist|nurse|patient|exercise|sport|swim|football|strong|weak|tired|body|blood|健身|医生|医院|生病|药|健康|疼痛|疾病|发烧|咳嗽|头痛|牙医|护士|病人|运动|体育|游泳|足球|强壮|虚弱|疲劳|身体|血液|医疗|治疗|康复',
  ))) {
    return 'health';
  }
  if (has(RegExp(
    r'weather|rain|sun|wind|snow|cloud|sky|star|moon|tree|flower|grass|river|lake|sea|ocean|mountain|forest|animal|dog|cat|bird|horse|farm|earth|nature|environment|pollution|season|spring|summer|autumn|winter|plant|天气|下雨|太阳|风|雪|云|天空|星星|月亮|树|花|草|河|湖|海|山|森林|动物|狗|猫|鸟|马|农场|地球|自然|环境|污染|季节|春天|夏天|秋天|冬天|植物|公园',
  ))) {
    return 'nature';
  }
  if (has(RegExp(
    r'phone|computer|internet|email|website|online|digital|software|app|video|camera|photo|television|radio|machine|engine|electric|science|technology|robot|data|screen|network|手机|电脑|网络|视频|相机|照片|电视|广播|机器|引擎|电|科学|技术|机器人|数据|屏幕|互联网|软件|媒体|信息',
  ))) {
    return 'tech';
  }
  if (has(RegExp(
    r'money|buy|sell|pay|price|cheap|expensive|cost|shop|store|market|bank|cash|coin|dollar|rich|poor|wealth|bill|credit|debt|tax|trade|economy|salary|工资|钱|买|卖|付|价格|便宜|贵|花费|商店|市场|银行|现金|硬币|美元|富|穷|财富|账单|信用|债务|税|贸易|经济|消费|购物',
  ))) {
    return 'money';
  }
  if (has(RegExp(
    r'time|today|tomorrow|yesterday|week|month|year|hour|minute|second|morning|afternoon|evening|night|clock|watch|early|late|soon|always|never|often|sometimes|plan|schedule|future|past|present|age|时间|今天|明天|昨天|周|月|年|小时|分钟|秒|早上|下午|晚上|夜|钟|表|早|晚|计划|日程|未来|过去|现在|年龄|时刻|终于|永远',
  ))) {
    return 'time';
  }
  if (has(RegExp(
    r'please|thank|thanks|welcome|excuse|pardon|help|allow|permit|could you|would you|can you|请|谢谢|欢迎|原谅|帮忙|允许|能不能|可以吗|麻烦|拜托|请求|礼貌',
  ))) {
    return 'request';
  }
  if (has(RegExp(
    r'think|believe|agree|disagree|opinion|idea|view|suggest|advice|decide|choice|prefer|maybe|perhaps|probably|sure|certain|true|false|reason|seem|appear|mean|understand|know|guess|imagine|consider|explain|prove|fact|truth|觉得|认为|同意|不同意|观点|想法|看法|建议|决定|选择|更喜欢|也许|可能|确定|真实|错误|理由|似乎|意味|理解|知道|猜测|想象|考虑|解释|证明|事实|真理|意见',
  ))) {
    return 'opinion';
  }
  return 'other';
}
