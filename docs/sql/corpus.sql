-- 语料库（ik_corpus_*）建表 SQL
-- 设计口径见 docs/product/corpus-prd.md
-- 底层只维护一套 CEFR 结构化语料，多考试靠 exam 标签过滤。

-- 单词唯一事实源：同一单词的词性、等级、考试归属只看这张表
CREATE TABLE IF NOT EXISTS ik_corpus_word (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  word VARCHAR(128) NOT NULL COMMENT '单词，小写',
  pos ENUM('noun','verb','adj','adv','prep','conj','pron','det','other') NOT NULL DEFAULT 'other' COMMENT '词性，只做标签',
  cefr VARCHAR(8) NOT NULL DEFAULT 'A2' COMMENT 'A1/A2/B1/B2/C1',
  exams JSON NULL COMMENT '["KET","PET","中考","高考","雅思","托福","kids"]',
  scene_tags JSON NULL COMMENT '["kitchen","supermarket"]',
  is_glue TINYINT(1) NOT NULL DEFAULT 0 COMMENT '1=胶水词（功能词）',
  phonetic VARCHAR(128) NULL,
  gloss VARCHAR(255) NULL COMMENT '简短中文释义',
  frequency INT NOT NULL DEFAULT 0 COMMENT '使用频次，越高越优先推荐',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_word_pos (word, pos),
  KEY idx_glue (is_glue, frequency),
  KEY idx_cefr (cefr)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='语料库单词唯一事实源';

-- 句型语料：一行一句，句子是容器，名词/动词/形容词/副词在句内自然带出
CREATE TABLE IF NOT EXISTS ik_corpus_sentence (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  sentence_en TEXT NOT NULL,
  sentence_cn TEXT NULL,
  pattern VARCHAR(255) NULL COMMENT '句型骨架，如 You [verb] [adj] [NP] [adv].',
  pattern_desc VARCHAR(255) NULL,
  scene_tags JSON NULL,
  cefr_level VARCHAR(8) NOT NULL DEFAULT 'A2',
  exams JSON NULL,
  core_words JSON NULL COMMENT '[{"word":"pour","pos":"verb","cefr":"B1","exams":["PET"]}]',
  variants JSON NULL COMMENT '同义变体句数组',
  sentence_type ENUM('noun','action') NOT NULL DEFAULT 'noun' COMMENT '名词描述句 / 动作描述句',
  bind_object VARCHAR(128) NULL COMMENT '核心锚定名词，和拍照识别结果对齐',
  source_id BIGINT UNSIGNED NULL COMMENT '关联 ik_corpus_text_source，未登记来源不进推荐池',
  quality_status ENUM('draft','reviewed','blocked') NOT NULL DEFAULT 'draft',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_scene (cefr_level),
  KEY idx_bind_object (bind_object, sentence_type),
  KEY idx_source (source_id),
  KEY idx_type (sentence_type)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='结构化句型语料';

-- 版权登记：未登记的句子不进推荐池
CREATE TABLE IF NOT EXISTS ik_corpus_text_source (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  title VARCHAR(255) NOT NULL,
  source_type ENUM('ai_original','authorized','adapted') NOT NULL DEFAULT 'ai_original',
  license_note VARCHAR(512) NULL COMMENT '授权说明 / 改写说明',
  license_url VARCHAR(512) NULL,
  risk_level ENUM('low','medium','high') NOT NULL DEFAULT 'low',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='语料版权登记';

-- 名词 → 场景 → 高频动词映射：静态照片拿不到动词，用查表补
CREATE TABLE IF NOT EXISTS object_verb_map (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  scene VARCHAR(64) NOT NULL,
  object_noun VARCHAR(128) NOT NULL,
  related_verbs JSON NOT NULL COMMENT '2~3 个本场景高频动词',
  cefr_level VARCHAR(8) NULL,
  status ENUM('draft','reviewed') NOT NULL DEFAULT 'draft',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_scene_object (scene, object_noun),
  KEY idx_object (object_noun)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='名词-场景-动词映射';

-- 胶水词（功能词）分类
CREATE TABLE IF NOT EXISTS ik_glue_word (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  word_id BIGINT UNSIGNED NOT NULL COMMENT '本体挂在 ik_corpus_word',
  category ENUM('aux','power_verb','prep','conj','determiner') NOT NULL,
  gloss_function VARCHAR(255) NULL COMMENT '功能说明，如「表示是」',
  frequency INT NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_word (word_id),
  KEY idx_category (category, frequency)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='胶水词分类';

-- 胶水词句型模板，{noun} 由拍照识别结果填充
CREATE TABLE IF NOT EXISTS ik_glue_template (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  template_text VARCHAR(512) NOT NULL COMMENT 'This is a {noun}.',
  glue_word_ids JSON NOT NULL,
  scene_tag VARCHAR(64) NULL,
  cefr_level VARCHAR(8) NULL,
  exams JSON NULL,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_scene (scene_tag, is_active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='胶水词句型模板';

-- 简单句升级：同义词分级表
CREATE TABLE IF NOT EXISTS synonym_map (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  base_word VARCHAR(128) NOT NULL,
  pos ENUM('noun','verb','adj','adv') NOT NULL,
  base_cefr VARCHAR(8) NULL,
  base_exams JSON NULL,
  advanced_word VARCHAR(128) NOT NULL,
  target_cefr VARCHAR(8) NULL,
  target_exams JSON NULL,
  scene VARCHAR(64) NULL DEFAULT 'general',
  remark VARCHAR(255) NULL,
  PRIMARY KEY (id),
  KEY idx_base (base_word, pos),
  KEY idx_target_cefr (target_cefr)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='同义词等级映射';

-- 简单句升级：句型转换模板
CREATE TABLE IF NOT EXISTS sentence_transform_template (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  base_pattern VARCHAR(255) NOT NULL COMMENT 'I [verb] [NP].',
  advanced_pattern VARCHAR(512) NOT NULL COMMENT 'When I am in [scene], I [verb] [NP] [adv].',
  target_cefr VARCHAR(8) NOT NULL DEFAULT 'B1',
  exams JSON NULL,
  explain VARCHAR(512) NULL COMMENT '改写说明，给用户看',
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  PRIMARY KEY (id),
  KEY idx_base_pattern (base_pattern),
  KEY idx_target_cefr (target_cefr)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='句型升级模板';

-- 视频素材登记：BBC / Bob in Canadian / Volka / B 站等视频本体、字幕、封面在此挂资源编号。
-- 语料条目只存 resource_id + start 时间点，不重复存视频文件路径。
CREATE TABLE IF NOT EXISTS ik_media_video_source (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  title VARCHAR(255) NOT NULL COMMENT '剧集 / 集标题，如 BBC Life · S01E01',
  episode VARCHAR(64) NULL COMMENT '集号，可空',
  channel ENUM('bbc','bob','volka','bilibili','other') NOT NULL DEFAULT 'other' COMMENT '来源渠道',
  duration_sec INT NULL COMMENT '片长（秒）',
  file_path VARCHAR(512) NULL COMMENT '视频文件路径 / OSS key',
  subtitle_path VARCHAR(512) NULL COMMENT '字幕文件路径（SRT/VTT/JSON）',
  thumbnail_path VARCHAR(512) NULL COMMENT '封面图路径',
  scene_tags JSON NULL COMMENT '["outdoor","animal","home"]，粗生活场景分类',
  license_note VARCHAR(512) NULL COMMENT '授权 / 改写说明',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_channel (channel),
  KEY idx_scene (scene_tags)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='视频素材资源登记';

-- 拍照 / 视频例句落地行：与 shared/data/photo_learning_corpus.seed.jsonl 字段对齐。
-- resource_id 关联 ik_media_video_source；未登记来源不进推荐池（对齐版权口径）。
CREATE TABLE IF NOT EXISTS ik_photo_corpus_item (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  item_tag VARCHAR(128) NOT NULL COMMENT '锚点具体名词，归一后小写',
  aliases JSON NULL COMMENT '别名 / 复数 / 昵称，["cats","kitten"]',
  source_channel ENUM('bbc','bob','volka','other') NOT NULL DEFAULT 'other',
  level VARCHAR(8) NOT NULL DEFAULT 'a2' COMMENT 'a1/a2/b1/b2',
  topic VARCHAR(64) NULL COMMENT '话题：nature/home/school/play/street...',
  scene_tags JSON NULL COMMENT '标签：outdoor/animal/plant/food...',
  en TEXT NOT NULL COMMENT '原剧 / 例句英文',
  zh TEXT NULL COMMENT '简短中文释义',
  ask VARCHAR(255) NULL COMMENT '引导问句',
  resource_id BIGINT UNSIGNED NULL COMMENT '关联 ik_media_video_source.id',
  start_sec DOUBLE NULL DEFAULT 0 COMMENT '在原片的回跳时间点（秒）',
  media_label VARCHAR(255) NULL COMMENT '文本出处，资源编号落地前的临时展示字段',
  quality_status ENUM('draft','reviewed','blocked') NOT NULL DEFAULT 'draft',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_tag_source_en (item_tag, source_channel, en(191)),
  KEY idx_tag (item_tag),
  KEY idx_resource (resource_id),
  KEY idx_scene (scene_tags),
  CONSTRAINT fk_photo_item_resource
    FOREIGN KEY (resource_id) REFERENCES ik_media_video_source (id)
    ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='拍照识物 / 视频例句语料';

-- 固定搭配 / 语块：按锚点词检索，遇词带出词组与释义，不作出题判题。
CREATE TABLE IF NOT EXISTS ik_phrase (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  base_word VARCHAR(128) NOT NULL COMMENT '锚点词，归一后小写',
  phrase VARCHAR(255) NOT NULL COMMENT '语块 / 固定搭配',
  cn VARCHAR(255) NULL COMMENT '中文释义',
  pos ENUM('noun','verb','adj','adv','prep','conj','pron','det','other') NOT NULL DEFAULT 'noun',
  cefr VARCHAR(8) NULL,
  scene_tags JSON NULL COMMENT '["kitchen","daily"]',
  example VARCHAR(512) NULL COMMENT '短例句，便于跟读',
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  PRIMARY KEY (id),
  KEY idx_base_word (base_word, pos),
  KEY idx_scene (scene_tags)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='固定搭配 / 语块种子';

-- 句型 → 语法点关联：按命中句 pattern 挂接对应语法点旁挂卡片。
CREATE TABLE IF NOT EXISTS grammar_link_map (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  base_pattern VARCHAR(255) NOT NULL COMMENT '对齐 sentence / transform 的 pattern',
  point_id VARCHAR(128) NOT NULL COMMENT '语法点 id，对齐 grammar_points.point_id',
  note VARCHAR(255) NULL COMMENT '挂接说明，给用户看',
  PRIMARY KEY (id),
  KEY idx_pattern (base_pattern),
  KEY idx_point (point_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='句型到语法点的关联映射';
