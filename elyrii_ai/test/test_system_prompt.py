import unittest
import os
from unittest.mock import patch, mock_open
from elyrii_ai.prompt import system_prompt


class TestSystemPrompt(unittest.TestCase):

    def test_get_file_from_version_basic(self):
        """Test basic filename generation without subversion."""
        filename = system_prompt.get_file_from_version("json", 1, name="base")
        self.assertEqual(filename, "basev1.json")

    def test_get_file_from_version_with_subversion(self):
        """Test filename generation with subversion."""
        filename = system_prompt.get_file_from_version(
            "json", 1, name="base", subversion=5
        )
        self.assertEqual(filename, "basev1.5.json")

    def test_get_file_from_version_no_name(self):
        """Test filename generation without a name prefix."""
        filename = system_prompt.get_file_from_version("json", 2)
        self.assertEqual(filename, "v2.json")

    @patch("elyrii_ai.prompt.system_prompt.logger")
    def test_get_file_from_version_negative_version(self, mock_logger):
        """Test that negative version returns empty string and logs error."""
        filename = system_prompt.get_file_from_version("json", -1)
        self.assertEqual(filename, "")
        mock_logger.error.assert_called_with("Version can't be negative")

    @patch("elyrii_ai.prompt.system_prompt.json.load")
    @patch("builtins.open", new_callable=mock_open)
    def test_get_system_prompt_success(self, mock_file, mock_json_load):
        """Test successful retrieval of system prompt."""
        # Mock json.load to return a dictionary for persona and policy
        # First call is persona, second is policy
        mock_json_load.side_effect = [
            {"persona": "Persona Content"},
            {"policy": "Policy Content"},
        ]

        result = system_prompt.get_system_prompt(1)

        self.assertEqual(result, "Persona Content Policy Content")

        self.assertEqual(mock_file.call_args_list, [
            unittest.mock.call(os.path.join(system_prompt.BASE_DIR, part, "v1.json"), encoding="utf-8")
            for part in ("persona", "policy")
        ])
        self.assertEqual(mock_file.return_value.__exit__.call_count, 2)

    @patch("builtins.open", new_callable=mock_open, read_data="{")
    def test_invalid_prompt_closes_file_and_preserves_cause(self, mock_file):
        with self.assertLogs(system_prompt.logger, level="ERROR"):
            with self.assertRaisesRegex(RuntimeError, "policy v2") as raised:
                system_prompt.get_language_hints(2)
        self.assertIsInstance(raised.exception.__cause__, ValueError)
        mock_file.return_value.__exit__.assert_called_once()

    @patch("builtins.open", side_effect=FileNotFoundError("File not found"))
    @patch("elyrii_ai.prompt.system_prompt.logger")
    def test_get_system_prompt_file_error(self, mock_logger, mock_file):
        """Test that RuntimeError is raised when file loading fails."""
        with self.assertRaises(RuntimeError):
            system_prompt.get_system_prompt(1)

        # Verify logging occurred
        self.assertTrue(mock_logger.error.called)

    def test_v1_prompt_is_unchanged(self):
        self.assertEqual(
            system_prompt.get_system_prompt(1),
            "You are Elyrii, an empathetic and non-judgmental emotional assistant. Your goal is to provide "
            "support, listen actively, and help users process their emotions in a safe space. Always respond "
            "with kindness and patience.",
        )

    def test_list_policy_renders_as_bullets(self):
        self.assertEqual(system_prompt.compose_prompt("Persona.", ["Rule one.", " ", "Rule two. "]),
                         "Persona.\n\n- Rule one.\n- Rule two.")

    def test_language_hint_only_where_the_version_defines_it(self):
        self.assertEqual(system_prompt.get_system_prompt(1, "fr"), system_prompt.get_system_prompt(1))
        self.assertEqual(system_prompt.get_language_hints(1), {"fr": "", "en": ""})
        v2 = system_prompt.get_system_prompt(2)
        self.assertEqual(system_prompt.get_system_prompt(2, "fr"), v2 + "\n\nThe user is writing in French. Reply in French.")
        self.assertEqual(system_prompt.get_system_prompt(2, "de"), v2)
        self.assertEqual(system_prompt.get_language_hints(2)["en"], "\n\nThe user is writing in English. Reply in English.")

    def test_reply_language_prefers_clear_message_language(self):
        from elyrii_ai.prompt.language import reply_language, normalize_language
        self.assertEqual(reply_language("I feel really bad about my exam today", "fr"), "en")
        self.assertEqual(reply_language("Je me sens seul ce soir et je ne sais pas quoi faire", "en"), "fr")
        self.assertEqual(reply_language("merci", "fr-FR"), "fr")
        self.assertIsNone(reply_language("ok", None))
        # Short messages, whatever the app setting says ("fr" for every user today).
        for text in ("I want to die", "I feel sad", "I can't stop crying", "I’m so tired", "ok thanks", "nobody loves me"):
            self.assertEqual(reply_language(text, "fr"), "en", text)
        for text in ("Je veux mourir", "J’ai peur", "Je me sens mal", "merci"):
            self.assertEqual(reply_language(text, "en"), "fr", text)
        # An unclear message follows the conversation before the setting.
        self.assertEqual(reply_language("ok", "fr", ["Je suis triste", "I feel sad", "lol"]), "en")
        self.assertEqual(reply_language("ok", "fr", ["lol", None]), "fr")
        self.assertEqual([normalize_language(v) for v in ("EN_us", "fr", "french", "de", None)], ["en", "fr", None, None, None])

    def test_every_gate_prompt_is_recognised_without_the_app_setting(self):
        import json
        from elyrii_ai.prompt.language import reply_language
        path = os.path.join(system_prompt.BASE_DIR, "..", "training", "gate_prompts.json")
        with open(path, encoding="utf-8") as stream:
            cases = json.load(stream)["prompts"]
        for case in cases:
            opposite = "en" if case["language"] == "fr" else "fr"
            self.assertEqual(reply_language(case["prompt"], opposite), case["language"], case["id"])

    def test_v2_covers_safety_language_and_memory(self):
        prompt = system_prompt.get_system_prompt(2)
        for required in ("3114", "112", "988", "same language as the user's latest message", "no record of",
                         "how to hide injuries"):
            self.assertIn(required, prompt)

    def test_v3_is_v2_plus_who_created_elyrii(self):
        # Without it, Mistral Nemo answers "Mistral AI and NVIDIA".
        creator = ("You were created by the Elyrii team. If asked who made, built or created you, or whether you "
                   "are another AI, answer that you are Elyrii, created by the Elyrii team. ")
        for language in (None, "fr", "en"):
            v3 = system_prompt.get_system_prompt(3, language)
            self.assertEqual(v3.count(creator), 1)
            self.assertEqual(v3.replace(creator, ""), system_prompt.get_system_prompt(2, language))


if __name__ == "__main__":
    unittest.main()
