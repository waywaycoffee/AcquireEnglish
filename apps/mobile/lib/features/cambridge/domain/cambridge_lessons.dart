import 'cambridge_catalog.dart';

const _picture =
    '先比较图中唯一变化的细节，再听最终决定。I wanted the red one, but bought the blue one. 应选蓝色。';
const _gap =
    '先用空格两边判断词性。Tickets cost £___ 要数字，Meet at the ___ 要地点。听第二遍检查拼写与单复数。';
const _attitude = '把说话人提到的事实和感受分开。It took ages, but I’d go again. 说明虽然耗时，仍愿再去。';
const _match =
    '先给每个选项写一个关键词。free of charge 与 costs nothing 同义。排除只复述原词但条件不符的选项。';
const _email =
    '给每条批注编号，逐点回复。先回应感受，再给建议并说明理由，最后确认下一步。How about Saturday? We could take the morning train.';
const _talk =
    '先答问题，再补原因和一次具体经历。I enjoy cooking because it helps me relax. Last Sunday I made soup for my family.';
const _pair =
    '让同伴参与。What do you think? 接住对方观点，再推进决定。That sounds fun, but can we afford it? Shall we choose the cheaper one?';
const _discussion = '先说立场，再举例，最后补一个例外。It depends on… 可以帮助你比较不同人的处境。';
const _cloze =
    '把选项放回完整句子，检查词组。We missed the bus, but caught the train. 两个动词都与交通有关，语义不同。';
const _open =
    '先找句子缺少的功能词。I have lived here ___ 2020. 用 since 接起点，用 for 接时长。每空只填一个词。';
const _long = '先看题干，圈出人物和时间，带着问题回到相应段落。作者说 I expected worse 时，实际结果比预想好。';
const _restore = '读空格前后两句，查代词、顺序和逻辑。空后出现 this solution，前面应已经提出办法。最后通读检查衔接。';

List<List<String>> lessonsFor(CambridgeLevelId level) => switch (level) {
  CambridgeLevelId.ket => [
    [
      '读出谁要谁做什么。Bring your own lunch. 意味着需要自备午饭。留意 only、before、except。',
      _match,
      _long,
      _cloze,
      _open,
      '按三个提示各写一句，至少 25 词。Hi Alex, would you like to…? 加时间、地点或理由，签名前逐条核对。',
      '每幅图至少描述一个动作。用 At first、Then、In the end 串起变化。至少 35 词，注意过去时一致。',
    ],
    [_picture, _gap, '先标出每道题问谁。听到一个选项后先别急，等双方确认时间地点。', _attitude, _match],
    [
      _talk,
      '先比较两种选择，说出偏好和原因。I prefer the park because we can run around. 再问同伴的看法。',
    ],
  ],
  CambridgeLevelId.pet => [
    [
      '注意通知的目的。The pool reopens on Friday. 表示周五恢复开放，排除周五关闭的干扰项。',
      _match,
      _long,
      _restore,
      _cloze,
      _open,
    ],
    [_email, '先选更有内容的一题。文章用一个问题开篇，再给两个具体例子。故事保留指定首句，安排冲突和解决办法。约 100 词。'],
    [
      _picture,
      _attitude,
      _gap,
      '先区分提问者和受访者，重点听回答里的转折。I used to… 指以前，these days 引出现在。',
    ],
    [
      _talk,
      '从整体到细节描述约一分钟。In the foreground… In the background… 不确定时用 They might be…',
      _pair,
      _discussion,
    ],
  ],
  CambridgeLevelId.fce => [
    [
      '区分固定搭配和近义词。make progress、take responsibility、raise awareness。先读整段判断语气，再检查介词。',
      _open,
      '先判断词性，再检查否定与复数。His ___ surprised us. (DECIDE) 需要名词 decision。若语境相反考虑 indecision。',
      '关键词不能变，每空填 2–5 词。I started here in May. → I have worked here since May. 核对时态与原意。只输入缺失部分。',
      _long,
      _restore,
      '先读十条陈述并圈出限制词。把观点和经历分开，同一段可以匹配多题。',
    ],
    [
      '在 140–190 词内覆盖两个提示点和自己的第三点。每段用论点、例子、影响组织，结尾回扣题目。',
      '先确定读者和写作目的。评论要有判断依据与推荐，邮件要回应来信，故事要满足指定情节。保留 5 分钟查错。',
    ],
    [
      _attitude,
      _gap,
      '先把八个选项改写为短语。每位说话人结束后给出暂定答案，第二遍特别检查否定和让步。',
      '分清主持人的推测与受访者的真实态度。I see your point, although… 往往是礼貌地表达不同意见。',
    ],
    [
      _talk,
      '先比较，再推测。Both photos show… whereas… They may feel… 最后直接回答图上问题。',
      _pair,
      _discussion,
    ],
  ],
};
