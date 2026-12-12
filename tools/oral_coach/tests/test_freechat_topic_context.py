from app.providers.base import VideoContext


def test_selected_topic_survives_freechat_branch_and_reaches_model_context():
    context = VideoContext(
        scenario_task_id='freechat', scenario_title='旅行与城市',
        scenario_prompt='Talk about the next trip; ask where the learner wants to go.',
        talk_topics=['Where would you like to go?', 'Who would you travel with?'],
        scene_description='A map on the desk',
    )
    blurb = context.topic_blurb()
    assert '旅行与城市' in blurb
    assert 'next trip' in blurb
    assert 'Who would you travel with?' in blurb
    assert 'A map on the desk' in blurb
    assert context.as_public_dict()['scenario_task_id'] == 'freechat'


def test_general_freechat_and_tutor_qa_keep_separate_roles():
    freechat = VideoContext(scenario_task_id='freechat').topic_blurb()
    qa = VideoContext(scenario_task_id='tutor_qa').topic_blurb()
    assert 'Free casual English chat' in freechat
    assert 'Ask one concrete question' in freechat
    assert 'voice Q&A' in qa
    assert 'Selected topic:' not in qa
