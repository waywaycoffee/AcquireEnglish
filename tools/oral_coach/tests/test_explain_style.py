from app.providers.base import VideoContext
from app.providers.llm import _coach_system


def test_chinese_teacher_prompt_overrides_english_default():
    prompt = _coach_system(VideoContext(explain_style='zh_teacher'))
    assert '中文老师' in prompt
    assert '中英双语' in prompt
    assert '跟我读' in prompt
    assert '覆盖上文「默认英语台词」' in prompt


def test_foreign_teacher_prompt_stays_english_only():
    prompt = _coach_system(VideoContext(explain_style='en_teacher'))
    assert '讲解方式：外教' in prompt
    assert '不说中文' in prompt
    assert '中文老师' not in prompt
