"""Check both WebSocket session shapes without a key, live room or microphone."""

import unittest

from agent.qwen_realtime import OMNI_FLASH, session_options


class OmniSessionTest(unittest.TestCase):
    def setUp(self):
        self.env = {
            "QWEN_REALTIME_MODEL": "qwen3.8-omni-flash-realtime",
            "QWEN_REALTIME_VOICE": "test-teacher-voice",
            "QWEN_REALTIME_URL": "wss://ws-unit.cn-beijing.maas.aliyuncs.com/api-ws/v1/realtime",
        }

    def test_omni_voice_and_transcript_share_one_session(self):
        endpoint, model, session = session_options("listen", self.env)
        self.assertEqual(self.env["QWEN_REALTIME_URL"], endpoint)
        self.assertEqual(OMNI_FLASH, model)
        self.assertEqual("listen", session["instructions"])
        self.assertEqual(["text", "audio"], session["modalities"])
        self.assertEqual({"type": "semantic_vad"}, session["turn_detection"])
        self.assertEqual({"type": "pcm", "sample_rate": 16000}, session["audio"]["input"]["format"])
        self.assertEqual("test-teacher-voice", session["audio"]["output"]["voice"])
        self.assertEqual({"model": "qwen3-asr-flash-realtime"}, session["input_audio_transcription"])
        self.assertNotIn("voice", session)

    def test_patient_turn_keeps_the_selected_voice_and_is_session_local(self):
        _, _, slow = session_options("listen", self.env, patient=True)
        _, _, regular = session_options("listen", self.env)
        self.assertEqual(
            {"type": "semantic_vad_ec", "silence_duration_ms": 2100},
            slow["turn_detection"],
        )
        self.assertEqual({"type": "semantic_vad"}, regular["turn_detection"])
        self.assertEqual(regular["audio"], slow["audio"])

    def test_explicit_short_answer_trial_and_no_transcription(self):
        self.env.update(QWEN_OMNI_VAD="semantic_vad_ec", QWEN_OMNI_TRANSCRIBE="0")
        self.env["QWEN_REALTIME_URL"] = self.env["QWEN_REALTIME_URL"].replace("cn-beijing", "ap-southeast-1")
        _, _, session = session_options("listen", self.env)
        self.assertEqual({"type": "semantic_vad_ec"}, session["turn_detection"])
        self.assertIsNone(session["input_audio_transcription"])

    def test_rejects_missing_teacher_and_incompatible_options_before_sending(self):
        for key, value in (
            ("QWEN_REALTIME_VOICE", " "),
            ("QWEN_REALTIME_URL", "wss://dashscope.aliyuncs.com/api-ws/v1/realtime"),
            ("QWEN_REALTIME_URL", "wss://bad.invalid/api-ws/v1/realtime"),
            ("QWEN_REALTIME_URL", self.env["QWEN_REALTIME_URL"] + "?model=other"),
            ("QWEN_OMNI_VAD", "smart_turn_v2"),
            ("QWEN_OMNI_TRANSCRIBE", "nope"),
        ):
            with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                session_options("listen", {**self.env, key: value})

    def test_existing_audio_path_does_not_switch_providers(self):
        _, model, session = session_options("learn", {"QWEN_REALTIME_VOICE": "old-voice"})
        self.assertEqual("qwen-audio-3.1-realtime-flash", model)
        self.assertEqual("old-voice", session["voice"])
        self.assertEqual({"type": "smart_turn_v2"}, session["turn_detection"])
        self.assertNotIn("input_audio_transcription", session)
