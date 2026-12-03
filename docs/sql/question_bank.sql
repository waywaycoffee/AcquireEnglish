-- 题型库（ik_exam_paper / ik_question / ik_user_wrong_question）建表 SQL
-- 口径见 docs/product/question-bank-prd.md

-- 试卷主表
CREATE TABLE IF NOT EXISTS ik_exam_paper (
  paper_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  paper_name VARCHAR(255) NOT NULL,
  exam_type VARCHAR(64) NOT NULL COMMENT '中考/高考/KET/PET/FCE/雅思/托福',
  cefr_level VARCHAR(8) NULL,
  year VARCHAR(32) NULL,
  source_info VARCHAR(512) NULL COMMENT '版权来源登记',
  copyright_status ENUM('original','rewritten','authorized') NOT NULL DEFAULT 'rewritten'
    COMMENT '对外商用只允许 rewritten / authorized',
  oss_original_file_url VARCHAR(512) NULL COMMENT '原始 PDF 归档，仅内部复核用',
  section_json JSON NULL COMMENT '大题结构：阅读/完形/单选/改错/简答',
  status ENUM('importing','reviewing','published','blocked') NOT NULL DEFAULT 'importing',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (paper_id),
  KEY idx_exam (exam_type, cefr_level),
  KEY idx_status (status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='试卷元数据';

-- 题目主表
CREATE TABLE IF NOT EXISTS ik_question (
  q_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  paper_id BIGINT UNSIGNED NULL COMMENT '整套试卷模式用；碎片题可为空',
  section_no TINYINT NULL COMMENT '大题号',
  q_no INT NULL COMMENT '小题号',
  stem_group VARCHAR(64) NULL COMMENT '共享题干分组键，阅读理解一篇多小题共用',
  passage TEXT NULL COMMENT '共享原文（阅读/完形），碎片抽题时展示',
  point_id VARCHAR(64) NULL COMMENT '语法知识点 ID，对应 ik_grammar_point',
  sub_point VARCHAR(128) NULL COMMENT '细分考点',
  word_ids JSON NULL COMMENT '关联 ik_corpus_word.id',
  exam_tags JSON NULL COMMENT '["KET","中考"]',
  cefr_level VARCHAR(8) NULL,
  difficulty TINYINT NOT NULL DEFAULT 2 COMMENT '1简单 2中等 3难',
  q_type ENUM('single','cloze','correction','reading','fill','writing') NOT NULL,
  stem TEXT NOT NULL COMMENT '对外题干（已改写）',
  original_stem TEXT NULL COMMENT '原始题干，仅内部复核留存',
  options JSON NULL COMMENT '[{"key":"A","text":"..."}]',
  answer VARCHAR(255) NOT NULL,
  analysis TEXT NULL,
  quality_score TINYINT NULL COMMENT '人工抽检评分',
  review_status ENUM('pending','passed','rejected') NOT NULL DEFAULT 'pending',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (q_id),
  KEY idx_point (point_id),
  KEY idx_exam_cefr (cefr_level),
  KEY idx_type (q_type),
  KEY idx_paper (paper_id, section_no, q_no),
  KEY idx_stem_group (stem_group)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='题型库题目';

-- 用户错题
CREATE TABLE IF NOT EXISTS ik_user_wrong_question (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  q_id BIGINT UNSIGNED NOT NULL,
  point_id VARCHAR(64) NULL,
  wrong_reason_tag ENUM('vocab','grammar','careless','comprehension') NOT NULL DEFAULT 'vocab',
  wrong_count INT NOT NULL DEFAULT 1,
  is_master TINYINT(1) NOT NULL DEFAULT 0,
  last_practice_at DATETIME NULL,
  next_review_at DATETIME NULL COMMENT '同类题间隔复现时间',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uniq_user_q (user_id, q_id),
  KEY idx_user_point (user_id, point_id),
  KEY idx_next_review (user_id, next_review_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='用户错题集';

-- 抽题记录：用于「再多出几道」和同批次去重
CREATE TABLE IF NOT EXISTS ik_question_pick_log (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  source ENUM('reading','video','paper','manual') NOT NULL DEFAULT 'reading',
  article_id BIGINT UNSIGNED NULL,
  exam_tags JSON NULL,
  point_ids JSON NULL,
  q_ids JSON NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_user_article (user_id, article_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='抽题批次记录';
