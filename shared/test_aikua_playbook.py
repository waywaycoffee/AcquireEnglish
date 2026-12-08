"""Tests for language-learning playbook loader."""

from __future__ import annotations

from shared.aikua_playbook import (
    clear_pack_cache,
    get_template,
    list_templates,
    load_pack,
    module_policy_block,
    policy,
    render_template,
)


def setup_function() -> None:
    clear_pack_cache()


def test_pack_loads_eighteen_templates() -> None:
    pack = load_pack()
    templates = pack.get('templates') or {}
    assert len(templates) >= 18
    assert policy('master_tutor')
    assert '纠错' in policy('correction') or '错误' in policy('correction')


def test_module_bindings_inject() -> None:
    block = module_policy_block('tutor_persona')
    assert '手册教学策略' in block
    assert '一次' in block or '纠错' in block


def test_render_template_fills_defaults() -> None:
    text = render_template('01_master_tutor')
    assert '专属' in text or '导师' in text
    assert '[目标语言]' not in text
    assert get_template('04_speaking_free') is not None
    ids = {row['id'] for row in list_templates()}
    assert '18_authentic_material' in ids
