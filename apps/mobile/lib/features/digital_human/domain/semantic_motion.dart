import 'face_grid_expression.dart';

enum StageAction {
  lift,
  drive,
  search,
  listen,
  read,
  sleep,
  welcome,
  explain,
  cheer,
  support,
  drink,
  walk,
  point,
  shiver,
  time,
  open,
  eat,
  photo,
  wash,
  think,
}

typedef MotionCue = ({int offset, StageAction action});

/// Compile once. English tokens use boundaries, Chinese matches substrings.
/// A specific multiword phrase wins over a noun inside it.
RegExp _pattern(String zh, String en) =>
    RegExp('(?:$zh)|\\b(?:$en)\\b', caseSensitive: false);
final _rules = <(StageAction, RegExp)>[
  // A classroom phrase owns its whole span, including any matching noun.
  (
    StageAction.welcome,
    _pattern(
      '早上好|下午好|晚上好|下次见|明天见',
      r'good (?:morning|afternoon|evening)|see you (?:soon|next time|tomorrow)',
    ),
  ),
  (
    StageAction.point,
    _pattern(
      '看这里|看这儿|看这幅图|看这张图|指给我看',
      r'look (?:here|at (?:the|this) (?:picture|page|illustration|word))',
    ),
  ),
  (
    StageAction.cheer,
    _pattern(
      '给你点赞|做得真棒|答得好',
      r'thumbs up|nice work|good job|you got it|great work',
    ),
  ),
  (
    StageAction.listen,
    _pattern(
      '你来说|该你了|你来试试|跟我说',
      r'over to you|say it (?:with|after) me|repeat after me',
    ),
  ),
  (
    StageAction.wash,
    _pattern(
      '洗手|洗脸|洗餐具|洗碗|待洗的餐具|洗衣机|洗澡|淋浴|温水澡|擦干|洗衣服|刷牙|擦桌子|整理床铺|打扫',
      r'wash(?:es|ed|ing)?|brush (?:my|your|his|her) teeth|showers?|do the dishes|clean up|make (?:my|the|your) bed',
    ),
  ),
  (
    StageAction.think,
    _pattern(
      '提出建议|度假计划|过去常常|逐渐习惯|值得|几乎不能|在家办公',
      r'used to|worth|make a plan|how about',
    ),
  ),
  (
    StageAction.listen,
    _pattern('委婉请求|能否请你|轮到谁|请保持', r'would you mind|could you please'),
  ),
  (
    StageAction.support,
    _pattern('造成严重破坏|请不要|没赶上|沾满泥', r'damage|missed the bus'),
  ),
  (
    StageAction.explain,
    _pattern(
      '为了|一……就|准备好|最终|经过数周|少量添加',
      r'as soon as|in order to|end up|get ready',
    ),
  ),
  (
    StageAction.lift,
    _pattern(
      '戴头盔|给所有人|浇水|堆沙堡',
      r'wear a helmet|water (?:my|the) plants|give everyone',
    ),
  ),
  (StageAction.point, _pattern('备用房间|待在室内', r'spare room|stay inside')),
  (
    StageAction.open,
    _pattern(
      '新鲜空气|深呼吸|伸展|张开|展开',
      r'fresh air|breathe in|stretch(?:es|ed|ing)?|spread out',
    ),
  ),
  (
    StageAction.drink,
    _pattern('干净的水|矿泉水|一瓶水', r'(?:clean|drinking|mineral) water'),
  ),
  (StageAction.eat, _pattern('香草|调味|调料|食材', r'herbs|seasoning|ingredients')),
  (
    StageAction.point,
    _pattern(
      '到处都是|四周|周围',
      r'all over (?:my|your|the|our|his|her|their)|everywhere',
    ),
  ),
  (
    StageAction.search,
    _pattern('查阅|查找|查明|翻看', r'look(?:s|ed|ing)? (?:it|them|the word) up'),
  ),
  (
    StageAction.think,
    _pattern(
      '考虑|想起|想到|想出|想想|回想|猜测|疑惑|思索|理解|明白|弄懂|忘记|记住',
      r'(?:figure|work) it out|understand|remember|forgot|forget|consider(?:s|ed|ing)?',
    ),
  ),
  (
    StageAction.welcome,
    _pattern(
      '来访|来家里|来串门|过来|聚会|聚到一起|参加|邀请|打招呼|拜访',
      r'come over|get together|join us|come along|visit(?:ed|s|ing)?',
    ),
  ),
  (
    StageAction.support,
    _pattern(
      '摆脱|失望|摆平|难受|生病|不适|失去|生气|争吵|对不起|抱歉|出故障|出问题|出错|担心|担忧|困难|难关|挺过',
      r'let (?:me|you|him|her|them) down|sorry|upset|sick|angry|broke down|go wrong|went wrong',
    ),
  ),
  (
    StageAction.lift,
    _pattern(
      '取回|拿走|带走|扔掉|穿戴|交给|送回|放回|交出|归还|放置|带回|放在|提起|背包|行李',
      r'(?:take|took|give|gave|bring|brought) (?:it |them )?back|throw (?:it |them )?(?:away|out)|luggage|backpack',
    ),
  ),
  (
    StageAction.walk,
    _pattern(
      '回去|离开|跟上|靠近|前进|退后|撤退|出门|进去|上车|下车|上楼|下楼|路上|跑开|逃走|搬入|搬出|搬走|经过|绕行|返回|折返|转身',
      r'(?:go|went|get|got|come|came) (?:away|out|in|back|upstairs|downstairs)|turn around|stay away|on the way',
    ),
  ),
  (
    StageAction.time,
    _pattern(
      '时间|小时|分钟|一会儿|一整天|临时|推迟|延期|提前|立刻|马上|不久|及时|定期|偶尔|有时|一周|逐渐|终于|迟早|直到现在|到目前为止|暂时',
      r'right away|at once|in time|so far|later on|in advance|ahead of time|for a while|from time to time|at first|at last',
    ),
  ),
  (
    StageAction.explain,
    _pattern(
      '结果是|导致|因为|总之|比如|也就是说|总而言之|事实上|总的来说|换句话说|总体而言|总共|加起来|归纳|总结|提及|指出|意思|代表|取决于|需要|关于|有关|比较|相反|相同|不同',
      r'in other words|in fact|all in all|for instance|that is to say|as a result|depend(?:s|ed|ing)? on|stand(?:s)? for',
    ),
  ),
  (
    StageAction.photo,
    _pattern(
      '拍照|拍摄|照相|合影',
      r'(?:take|takes|taking|took|snap) (?:a |some )?(?:photos?|pictures?|selfies?)|camera',
    ),
  ),
  (
    StageAction.eat,
    _pattern(
      '吃饭|吃了|用餐|餐桌|晚餐|晚饭|早餐|午餐|午饭|蛋糕|水果|蔬菜|饮食|食物|做饭|烹饪|面包|野餐|饥饿|饿了',
      r'eat(?:s|ing|en)?|ate|breakfast|lunch|dinner|meals?|picnic|cook(?:ing|s|ed)?|fruits?|vegetables?|cake|hungry',
    ),
  ),
  (
    StageAction.think,
    _pattern(
      '思考|想一想|想知道|感兴趣|看起来似乎|似乎|犯错|错误|想要|决定|选择|猜猜|尝试|多少钱|足够的钱|过量|少放|容易得多',
      r'think(?:s|ing)?|thought|wonder(?:s|ed|ing)?|interested in|mistakes?|decid(?:e|es|ed|ing)|decision|choose|guess|seem(?:s|ed)?|too much|how much|enough money|feel like',
    ),
  ),
  (
    StageAction.point,
    _pattern(
      '沙滩|村庄|水槽|靠窗|正门|小路|山坡|木桥|阴凉处|架子|阳台|种番茄|浇水|在户外|厨房|鲜黄色',
      r'by the window|doorway|beach|village|hills?|bridge|kitchen|shade|flowers?|garden|plants?|bright yellow',
    ),
  ),
  (
    StageAction.walk,
    _pattern(
      '乘火车|火车票|火车旅程|乘船|坐了下来|坐下|进行到一半',
      r'by train|train tickets?|sit down|sat down|halfway through',
    ),
  ),
  (
    StageAction.lift,
    _pattern(
      '给我|给我们|送给|发送|备用钥匙|落下了|鲜花|野餐毯',
      r'give (?:me|us)|gave (?:me|us)|send|keys?|blankets?',
    ),
  ),
  (
    StageAction.welcome,
    _pattern(
      '妹妹|姐姐|哥哥|弟弟|彼此|相互|期待|盼望',
      r'sisters?|brothers?|each other|look(?:s|ing|ed)? forward to',
    ),
  ),
  (
    StageAction.cheer,
    _pattern('吃惊|擅长|做得好|惊讶', r'good at|surpris(?:e|es|ed|ing)'),
  ),
  (StageAction.shiver, _pattern('微风|凉风', r'cool breeze')),
  (
    StageAction.listen,
    _pattern(
      '自然学会|学会了?',
      r'pick(?:s|ed|ing)? up (?:some |a little )?(?:english|italian|french|spanish|chinese|words|a language)',
    ),
  ),
  (
    StageAction.drive,
    _pattern(
      '开车|接人|驾车|司机|驾驶员|驾照|乘车|坐车|公交|巴士|堵车|拥堵',
      r'pick(?:s|ed|ing)? (?:me|him|her|them|us|you) up|pick(?:s|ed|ing)? up (?:my |the )?(?:kids|children|son|daughter|passenger)|driv(?:e|es|ing|en|ers?)|drove|buses|bus|cars?|traffic|taxi',
    ),
  ),
  (
    StageAction.support,
    _pattern(
      '照顾|照料|安慰|帮忙|帮助|害怕|紧张|小心|冷静|别担心|加油|放弃|受伤|难过|没关系|再试',
      r'look(?:s|ed|ing)? after|tak(?:e|es|ing) care of|give up|gave up|worried|afraid|scared|help(?:s|ed|ing)?|careful|try again|nervous|sad|hurt|stay calm',
    ),
  ),
  (
    StageAction.search,
    _pattern(
      '寻找|找到|搜|观察|查看|检查|看见|看一看|观看|遗失|丢失|弄清|确认|显微镜|照片',
      r'look(?:s|ed|ing)? (?:for|at|into|up|around|out)|search(?:es|ed|ing)?|find(?:s|ing)?|found|lost|missing|check(?:s|ed|ing)?|watch(?:es|ed|ing)?|notice[ds]?|figure out',
    ),
  ),
  (
    StageAction.lift,
    _pattern(
      '捡|拿起|取出|举起|抬起|放下|带上|带来|递给|送给|沉重|太重|礼物|购物袋|搬起',
      r'pick(?:s|ed|ing)? (?:up|(?:it|(?:the |my |her |a )?[a-z]+) up)|lift(?:s|ed|ing)?|rais(?:e|es|ed|ing)|carri(?:es|ed)|carry(?:ing)?|bring(?:s|ing)?|brought|take out|heavy|gifts?',
    ),
  ),
  (
    StageAction.sleep,
    _pattern(
      '睡|休息|困倦|小憩|上床|小睡|蜷成',
      r'sleep(?:s|ing|y)?|slept|bedtime|go to bed|asleep|naps?|take a break|tired',
    ),
  ),
  (
    StageAction.open,
    _pattern(
      '打开|关上|关掉|开门|开窗|关门|关窗|开关|开灯|穿上|脱下',
      r'open(?:s|ed|ing)?|clos(?:e|es|ed|ing)|shut(?:s|ting)?|turn(?:s|ed|ing)? (?:[a-z ]{1,16} )?(?:on|off)|put on|take off',
    ),
  ),
  (
    StageAction.cheer,
    _pattern(
      '骄傲|高兴|成功|开心|庆祝|赢得|欢呼|回报|答对|真棒|笑了|都笑|好多了|惊喜|太好了',
      r'proud of|well done|great job|excellent|perfect|win(?:s|ning)?|won|happy|cheer(?:s|ed|ing)?|laugh(?:s|ed|ing)?|celebrat(?:e|es|ed|ing)',
    ),
  ),
  (
    StageAction.listen,
    _pattern(
      '仔细听|倾听|听到|听见|注意|电话|询问|问我|轮到|介意|讨论|谈论',
      r'listen(?:s|ed|ing)?|hear(?:s|ing)?|heard|phone|call(?:s|ed|ing)?|pay attention|ask(?:s|ed|ing)?|your turn|do you mind',
    ),
  ),
  (
    StageAction.read,
    _pattern(
      '学习|读|书|作业|写|练习|故事|协议|清单|学到|教会|课程|画一|考试|预订',
      r'read(?:s|ing)?|books?|homework|writ(?:e|es|ing|ten)|wrote|study(?:ing)?|studied|learn(?:s|ed|ing|t)?|stor(?:y|ies)|lessons?|library',
    ),
  ),
  (
    StageAction.welcome,
    _pattern(
      '招呼|见面|挥手|再见|欢迎|到达|邀请|邻居|朋友|回到家|家人|到家|你好',
      r'hello|hi|goodbye|bye|welcome|greet(?:s|ed|ing)?|meet(?:s|ing)?|met|wave[ds]?|friends?|invite[ds]?|arrive[ds]?',
    ),
  ),
  (
    StageAction.shiver,
    _pattern(
      '寒冷|变冷|感到冷|保暖|下雪|大雪|大雨|下雨|雨中|淋湿|暴风|寒风|躲雨|乌云|浓雾|太烫',
      r'cold|freezing|snow(?:s|ed|ing|y)?|rain(?:s|ed|ing|y)?|storms?|windy|wet|thunder|foggy',
    ),
  ),
  (
    StageAction.drink,
    _pattern(
      '喝|一杯|果汁|橙汁|柠檬汁|饮用水|咖啡|牛奶|汤|口渴|一口',
      r'drink(?:s|ing)?|drank|thirsty|juice|coffee|tea|milk|soup|(?:cup|glass|bottle) of water',
    ),
  ),
  (
    StageAction.walk,
    _pattern(
      '步行|散步|穿过|沿着|跑步|游泳|骑车|骑自行车|爬上|远足|走路|出发|旅行|回家|上学|外出|运动|足球',
      r'walk(?:s|ed|ing)?|go(?:es|ing)? home|went home|swim(?:s|ming)?|swam|run(?:s|ning)?|ran|climb(?:s|ed|ing)?|hike[ds]?|ride|rode|bike|across|trip',
    ),
  ),
  (
    StageAction.time,
    _pattern(
      '早上|一早|上午|下午|晚上|昨晚|今天|明天|周末|每天|日出|日落|去年|下周|之前|以后|时间|点钟|迟到|准时|等候|等待|整夜|黎明|下个月|周六|星期|同时|放学后',
      r'morning|evening|afternoon|tonight|yesterday|today|tomorrow|weekends?|before|after|early|late|on time|wait(?:s|ed|ing)?|every day|next week',
    ),
  ),
  (
    StageAction.point,
    _pattern(
      r'指向|展示|对面|前面|旁边|附近|后面|之间|左边|右边|隔壁|沿着|多远|在.{0,7}(?:上|下|里|外|旁|边|前台|车站|学校|公园|家|花园|厨房|博物馆)$',
      r'show(?:s|ed|n|ing)?|point(?:s|ed|ing)?|over there|between|behind|next to|near|in front of|on the left|on the right',
    ),
  ),
  (
    StageAction.explain,
    _pattern(
      '解释|说明|如何|为什么|意思是|例如|比如|要是|以防|以便|尽管|只要|另一方面|无论|确保|顺便说',
      r'explain(?:s|ed|ing)?|for example|because|how to|what if|in case|by the way|although|on the other hand',
    ),
  ),
];

final _negative = RegExp(
  r"(?:do not|don['’]t|never|must not|should not|不要|别|禁止)\s*$",
  caseSensitive: false,
);
List<MotionCue> motionCues(String text) {
  final hits = <({int start, int end, StageAction action})>[];
  for (final (action, pattern) in _rules) {
    for (final m in pattern.allMatches(text)) {
      final prefix = text.substring(m.start > 16 ? m.start - 16 : 0, m.start);
      final blocked =
          _negative.hasMatch(prefix) && action != StageAction.support;
      hits.add((
        start: m.start,
        end: m.end,
        action: blocked ? StageAction.support : action,
      ));
    }
  }
  hits.sort(
    (a, b) => a.start == b.start
        ? b.end.compareTo(a.end)
        : a.start.compareTo(b.start),
  );
  final out = <MotionCue>[];
  int end = 0;
  for (final hit in hits) {
    if (hit.start < end) continue;
    final adjacent = hit.start == end;
    end = hit.end;
    if (adjacent && out.isNotEmpty && out.last.action == hit.action) continue;
    out.add((offset: hit.start, action: hit.action));
  }
  return out;
}

FaceExpression motionExpression(StageAction action) => switch (action) {
  StageAction.cheer || StageAction.welcome => FaceExpression.praise,
  StageAction.support ||
  StageAction.shiver ||
  StageAction.sleep => FaceExpression.empathy,
  StageAction.wash ||
  StageAction.think ||
  StageAction.photo ||
  StageAction.search ||
  StageAction.read ||
  StageAction.time => FaceExpression.think,
  StageAction.listen => FaceExpression.expect,
  StageAction.lift ||
  StageAction.open ||
  StageAction.point => FaceExpression.aha,
  _ => FaceExpression.demo,
};
