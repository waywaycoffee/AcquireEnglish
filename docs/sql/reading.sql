-- 阅读伴读增量 SQL（对齐现有 reading_generator/schema.sql 的 ik_reading_* 表名）
-- 口径见 docs/product/reading-companion-prd.md

-- 1. 既有文章表补离线预生成字段
ALTER TABLE ik_reading_article
  ADD COLUMN cefr_level VARCHAR(8) NULL COMMENT 'A1/A2/B1/B2' AFTER level,
  ADD COLUMN exams JSON NULL COMMENT '["KET","中考","雅思"]' AFTER cefr_level,
  ADD COLUMN audio_oss_url VARCHAR(512) NULL COMMENT '全文伴读音频',
  ADD COLUMN sentence_anchor_json JSON NULL COMMENT '句级时间轴：起止秒、绑定 word_id、point_id',
  ADD COLUMN avatar_gif_url VARCHAR(512) NULL COMMENT '复用全局动图导师',
  ADD COLUMN read_mode_support VARCHAR(64) NOT NULL DEFAULT 'both' COMMENT 'sentence/full/both',
  ADD COLUMN pregen_status ENUM('pending','running','done','failed') NOT NULL DEFAULT 'pending';

-- 2. 分块表：分析/预取粒度 4~5 句一块
CREATE TABLE IF NOT EXISTS ik_reading_chunk (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  article_id BIGINT UNSIGNED NOT NULL,
  chunk_index INT NOT NULL,
  sentence_count TINYINT NOT NULL DEFAULT 4 COMMENT '块内句数，目标 4~5',
  sentence_anchors JSON NULL COMMENT '块内每句起止秒，用于逐句停顿',
  text TEXT NOT NULL,
  audio_start_sec DECIMAL(10,2) NULL,
  audio_end_sec DECIMAL(10,2) NULL,
  base_tags JSON NULL COMMENT '离线预打标签：word_ids/point_ids/glue_ids',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_article_chunk (article_id, chunk_index),
  KEY idx_article (article_id),
  CONSTRAINT fk_chunk_article FOREIGN KEY (article_id)
    REFERENCES ik_reading_article(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='阅读分块（4~5 句）';

-- 3. 文章讲解与读完后剧情讨论课（提问为文章级，不打断阅读）
CREATE TABLE IF NOT EXISTS ik_reading_course (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  article_id BIGINT UNSIGNED NOT NULL,
  outline JSON NULL COMMENT '章节大纲',
  script TEXT NULL COMMENT '讲解脚本',
  tts_status ENUM('pending','running','done','failed') NOT NULL DEFAULT 'pending',
  tts_audio_url VARCHAR(512) NULL,
  subtitle_json JSON NULL,
  discussion_questions JSON NULL COMMENT '读完后剧情讨论题：按难度分层、全员共用',
  discussion_audio_url VARCHAR(512) NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_article (article_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='阅读讲解与讨论课';

-- 4. 用户阅读进度（个性化，不进共享层）
CREATE TABLE IF NOT EXISTS ik_reading_progress (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  article_id BIGINT UNSIGNED NOT NULL,
  chunk_index INT NOT NULL DEFAULT 0,
  mode VARCHAR(16) NOT NULL DEFAULT 'sentence' COMMENT 'sentence/full',
  finished_at DATETIME NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_user_article (user_id, article_id),
  KEY idx_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='阅读进度';

-- 5. 作品静态记忆：人物/事件/伏笔台账，全员共享
CREATE TABLE IF NOT EXISTS ik_reading_entity (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  book_id BIGINT UNSIGNED NOT NULL,
  entity_type ENUM('character','place','item','event') NOT NULL,
  name VARCHAR(255) NOT NULL,
  state_json JSON NULL COMMENT '位置/关系/目标/当前状态',
  first_chapter INT NULL,
  last_chapter INT NULL,
  notes TEXT NULL,
  PRIMARY KEY (id),
  KEY idx_book (book_id, entity_type)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='作品静态实体台账';

-- 6. 用户私有记忆：跨章节剧情记忆
CREATE TABLE IF NOT EXISTS ik_reading_memory (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  book_id BIGINT UNSIGNED NOT NULL,
  chapter_no INT NOT NULL,
  summary TEXT NOT NULL COMMENT '本章用户视角摘要',
  user_views JSON NULL COMMENT '用户观点、标记的好句、疑点',
  recalled_count INT NOT NULL DEFAULT 0 COMMENT '被对话召回次数',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_user_book_chapter (user_id, book_id, chapter_no),
  KEY idx_user_book (user_id, book_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='用户私有阅读记忆';

-- 7. 剧情开口记录（读完后讨论课）
CREATE TABLE IF NOT EXISTS ik_reading_speech (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  article_id BIGINT UNSIGNED NOT NULL,
  question_no INT NULL COMMENT '对应 discussion_questions 下标',
  spoken_text TEXT NULL COMMENT 'ASR 转写',
  feedback TEXT NULL COMMENT '导师反馈',
  score TINYINT NULL COMMENT '1~100',
  glue_hits JSON NULL,
  new_words JSON NULL,
  save_to_memory TINYINT(1) NOT NULL DEFAULT 1,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_user_article (user_id, article_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='剧情开口记录';

-- 8. 本篇命中知识点快照，供题型库抽题
CREATE TABLE IF NOT EXISTS ik_read_hit_knowledge (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  article_id BIGINT UNSIGNED NOT NULL,
  word_ids JSON NULL,
  point_ids JSON NULL,
  exam_tags JSON NULL,
  pick_log JSON NULL COMMENT '历次抽题记录，防同批重复',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_user_article (user_id, article_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='阅读命中知识点快照';

-- 9. 受控伴读会话（块级问答闭环；ORM 表 reading_companion_sessions）
-- 与读后集中讨论（ik_reading_speech）并存：本表记录块级当场问答的会话与块状态。
CREATE TABLE IF NOT EXISTS reading_companion_sessions (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  session_id VARCHAR(64) NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  material_type VARCHAR(24) NOT NULL DEFAULT 'reading',
  material_id VARCHAR(120) NOT NULL DEFAULT '',
  current_chunk VARCHAR(80) NOT NULL DEFAULT '',
  block_state VARCHAR(16) NOT NULL DEFAULT 'pending' COMMENT 'pending/active/passed/reteach/skipped',
  passed_count INT NOT NULL DEFAULT 0,
  reteach_count INT NOT NULL DEFAULT 0,
  total_turns INT NOT NULL DEFAULT 0,
  upstream_session_id VARCHAR(64) NULL,
  meta_json TEXT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uk_companion_session (session_id),
  UNIQUE KEY uk_companion_material (user_id, material_type, material_id),
  KEY idx_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='受控伴读会话';

-- 10. 伴读轮次：双维判定 + 规范句 + 跟读记录（ORM 表 reading_companion_turns）
CREATE TABLE IF NOT EXISTS reading_companion_turns (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  turn_id VARCHAR(64) NOT NULL,
  session_id VARCHAR(64) NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  chunk_ref VARCHAR(80) NOT NULL DEFAULT '',
  turn_no INT NOT NULL DEFAULT 1,
  prompt_text TEXT NULL,
  spoken_text TEXT NULL,
  meaning_status VARCHAR(16) NOT NULL DEFAULT '' COMMENT 'correct/partial/wrong',
  form_status VARCHAR(16) NOT NULL DEFAULT '' COMMENT 'ok/minor_error/heavy_error',
  error_tags JSON NULL COMMENT 'tense/article/preposition/word_order/chunk/grammar/pronunciation/other',
  model_sentence TEXT NULL,
  hint_used JSON NULL,
  readback_score INT NULL COMMENT 'ASR 相似度 0~100，复用既有打分链路',
  readback_attempts INT NOT NULL DEFAULT 0,
  outcome VARCHAR(16) NOT NULL DEFAULT '' COMMENT 'praise/model_readback/hint_retry/reteach/skipped',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uk_companion_turn (turn_id),
  KEY idx_session (session_id),
  KEY idx_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='伴读轮次记录';
