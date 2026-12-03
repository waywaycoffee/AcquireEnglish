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
