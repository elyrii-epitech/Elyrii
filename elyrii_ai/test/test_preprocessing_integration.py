"""Optional training-stack tests, without GPU use or model downloads."""
import importlib.util
import sys
import unittest
from unittest.mock import patch

MISSING=[name for name in ('datasets','transformers','dotenv') if importlib.util.find_spec(name) is None]
if not MISSING:
    from elyrii_ai.training.prepare_data import (
        main, format_esconv, format_empathetic_dialogues, apply_chat_template,
    )
    from elyrii_ai.training.preprocessing import InvalidExample, prepare_source


@unittest.skipIf(MISSING, 'Optional training dependencies missing: '+', '.join(MISSING))
class PreprocessingIntegrationTests(unittest.TestCase):
    def test_no_esconv_fallback_or_invented_user_greeting(self):
        for row in ({'dialog':[]},{'dialog':'invalid json'}, {'dialog':[{'speaker':'other','text':'hi'}]}, {'dialog':[{'speaker':'sys','text':'Hello'}]}):
            examples,report=prepare_source([row],source='esconv',formatter=format_esconv)
            self.assertEqual(examples,[])
            self.assertEqual(report['rejected_rows'],1)

    def test_invalid_empathethic_turn_not_coerced_to_text(self):
        examples,report=prepare_source([{'conversation':['Hello',None]}],source='empathetic_dialogues',formatter=format_empathetic_dialogues)
        self.assertEqual(examples,[])
        self.assertEqual(report['reasons'],{'invalid_conversation_turn':1})

    def test_template_boundary_rejects_empty_target_before_tokenizer(self):
        with self.assertRaises(InvalidExample):
            apply_chat_template({'messages':[{'role':'user','content':'Hello'},{'role':'assistant','content':' '}]},None)

    def test_existing_output_directory_is_never_overwritten(self):
        with patch.object(sys,'argv',['prepare_data','--output_dir','.']):
            with self.assertRaises(FileExistsError): main()


if __name__=='__main__': unittest.main()
