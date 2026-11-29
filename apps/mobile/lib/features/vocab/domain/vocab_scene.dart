/// Fixed scene ontology for words/chunks without (or beside) roots.
class VocabScene {
  const VocabScene({required this.id, required this.titleZh});

  final String id;
  final String titleZh;

  static const List<VocabScene> catalog = <VocabScene>[
    VocabScene(id: 'school', titleZh: '校园学习'),
    VocabScene(id: 'travel', titleZh: '出行交通'),
    VocabScene(id: 'food', titleZh: '饮食购物'),
    VocabScene(id: 'home', titleZh: '家庭起居'),
    VocabScene(id: 'social', titleZh: '社交沟通'),
    VocabScene(id: 'emotion', titleZh: '情绪态度'),
    VocabScene(id: 'work', titleZh: '工作职场'),
    VocabScene(id: 'health', titleZh: '健康医疗'),
    VocabScene(id: 'nature', titleZh: '自然天气'),
    VocabScene(id: 'tech', titleZh: '科技媒体'),
    VocabScene(id: 'money', titleZh: '金钱消费'),
    VocabScene(id: 'time', titleZh: '时间计划'),
    VocabScene(id: 'request', titleZh: '请求礼貌'),
    VocabScene(id: 'opinion', titleZh: '观点看法'),
    VocabScene(id: 'other', titleZh: '其他常用'),
  ];

  static VocabScene? byId(String id) {
    for (final VocabScene s in catalog) {
      if (s.id == id) return s;
    }
    return null;
  }
}
