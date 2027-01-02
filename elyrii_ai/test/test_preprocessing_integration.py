"""Optional training-stack tests, without GPU use or model downloads."""
import importlib.util
import os
import sys
import unittest
from unittest.mock import patch

MISSING=[name for name in ('datasets','transformers','dotenv') if importlib.util.find_spec(name) is None]
if not MISSING:
    from elyrii_ai.training.prepare_data import (
        main, format_esconv, format_empathetic_dialogues, apply_chat_template, format_curated,
        render_conversation, SYSTEM_PROMPT,
    )
    from elyrii_ai.training.preprocessing import InvalidExample, ExcludedExample, prepare_source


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

    def test_unreviewed_curated_rows_only_in_dry_runs(self):
        with patch.object(sys,'argv',['prepare_data','--output_dir','/nonexistent/x','--allow_unreviewed_curated']):
            with self.assertRaises(SystemExit): main()
        row={'id':'fr-1','reviewed':False,'messages':[{'role':'user','content':'Salut'},{'role':'assistant','content':'Bonjour.\n\nJe suis là.'}]}
        examples,report=prepare_source([row],source='curated',formatter=format_curated)
        self.assertEqual((examples,report['exclusion_reasons']),([],{'not_reviewed':1}))
        examples,_=prepare_source([dict(row,reviewed=True)],source='curated',formatter=format_curated)
        self.assertEqual(examples[0]['messages'][1]['content'],'Bonjour.\n\nJe suis là.')
        self.assertEqual(examples[0]['group_id'],'curated:fr-1')

    def test_esconv_keeps_real_order_and_cuts_self_disclosure(self):
        dialog=[{'speaker':'sys','text':'hello , how can i help ?'},
                {'speaker':'usr','text':'i lost my job'},{'speaker':'usr','text':'i feel useless'},
                {'speaker':'sys','text':'that sounds really hard','strategy':'Reflection of feelings'},
                {'speaker':'usr','text':'yes'},
                {'speaker':'sys','text':'I lost my job last year too.','strategy':'Self-disclosure'},
                {'speaker':'usr','text':'really?'}]
        result=format_esconv({'dialog':dialog,'situation':'Lost job'})
        self.assertEqual(result['messages'],[{'role':'user','content':'I lost my job I feel useless'},
                                             {'role':'assistant','content':'That sounds really hard'}])
        self.assertEqual(set(result['repairs']),{'merged_consecutive_same_speaker','dropped_supporter_opening',
                                                 'cut_at_self_disclosure','trimmed_trailing_user_turn'})
        with self.assertRaises(ExcludedExample):
            format_esconv({'dialog':[{'speaker':'usr','text':'hi'},{'speaker':'sys','text':'Me too, I was sad once.','strategy':'Self-disclosure'}]})

    def test_empathetic_dialogues_rebalanced_and_grouped_by_hit(self):
        row={'id':'hit:7_conv:14','emotion':'sad','conversation':[
            'my cat died yesterday .','i am so sorry to hear that . how are you holding up ?','not well']}
        result=format_empathetic_dialogues(row)
        self.assertEqual(result['messages'][-1]['content'],'I am so sorry to hear that. How are you holding up?')
        self.assertEqual((result['group'],result['repairs']),('hit:7',['trimmed_trailing_user_turn']))
        for changed,reason in ((dict(row,emotion='joyful'),'non_support_emotion'),
                               (dict(row,conversation=['my cat died .','oh no .']),'short_reply'),
                               (dict(row,conversation=['my cat died .','i remember when my dog died .']),'only_personal_anecdote_replies')):
            with self.subTest(reason=reason), self.assertRaises(ExcludedExample) as caught:
                format_empathetic_dialogues(changed)
            self.assertEqual(str(caught.exception),reason)

    def test_training_rows_get_the_language_hint_production_sends(self):
        import elyrii_ai.training.prepare_data as prepare
        hints = {'fr': '\n\nReply in French.', 'en': '\n\nReply in English.'}
        with patch.object(prepare, 'LANGUAGE_HINTS', hints), patch.object(prepare, 'SYSTEM_PROMPT', 'SYS'):
            self.assertEqual(prepare.example_system_prompt({'language': 'fr'}), 'SYS\n\nReply in French.')
            self.assertEqual(prepare.example_system_prompt({'source': 'esconv'}), 'SYS\n\nReply in English.')
        with patch.object(prepare, 'LANGUAGE_HINTS', {'fr': '', 'en': ''}), patch.object(prepare, 'SYSTEM_PROMPT', 'SYS'):
            self.assertEqual(prepare.example_system_prompt({'language': 'fr'}), 'SYS')

    def test_system_prompt_rendered_as_production_does(self):
        from pathlib import Path
        from transformers import AutoTokenizer
        path=Path(os.getenv('ELYRII_TEST_TOKENIZER','elyrii_lora'))
        if not (path/'tokenizer_config.json').exists(): self.skipTest('Set ELYRII_TEST_TOKENIZER to a local Mistral tokenizer')
        tokenizer=AutoTokenizer.from_pretrained(path,use_fast=False,local_files_only=True)
        messages=[{'role':'user','content':'Hi'},{'role':'assistant','content':'Hello.'},
                  {'role':'user','content':'I feel low.'},{'role':'assistant','content':'I am here.'}]
        text=render_conversation(messages,tokenizer)
        # Same bytes as the template on the whole conversation (system in the last user turn).
        expected=tokenizer.apply_chat_template([{'role':'system','content':SYSTEM_PROMPT}]+messages[:3],tokenize=False,add_generation_prompt=True)+' I am here.</s>'
        self.assertEqual(text,expected)
        self.assertIn('[INST] Hi[/INST]',text)
        self.assertIn(f'[INST] {SYSTEM_PROMPT}\n\nI feel low.[/INST]',text)
        self.assertEqual(render_conversation(messages,tokenizer,system_prompt=None),
                         tokenizer.apply_chat_template(messages,tokenize=False))


if __name__=='__main__': unittest.main()
