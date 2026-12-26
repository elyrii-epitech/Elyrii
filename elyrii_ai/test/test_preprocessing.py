"""CPU-only EA/EU schema and split regressions; no model dependencies."""
import copy
import unittest
from elyrii_ai.training.preprocessing import (
    InvalidExample, ExcludedExample, filter_english, format_emobench, prepare_source,
    validate_training_messages, grouped_split_indices, clean_dialogue_text, trim_to_assistant_end,
    merge_consecutive_turns, drop_leading_assistant_turns, deduplicate, merge_split_groups,
    stratified_subset, is_personal_anecdote,
)

EA = {'qid':'1','language':'en','scenario':'Sam failed an exam.',
      'choices':['Listen to Sam','Mock Sam'], 'label':'Listen to Sam'}
EU = {'qid':'2','language':'en','scenario':'Sam received unexpected praise.', 'subject':'Sam',
      'emotion_choices':['Joy','Fear'], 'emotion_label':'Joy',
      'cause_choices':['The praise was welcome','Sam was threatened'], 'cause_label':'The praise was welcome'}


class PreprocessingTests(unittest.TestCase):
    def test_ea_preserves_existing_question_and_label(self):
        result=format_emobench(EA,task='ea_action')['messages']
        self.assertEqual(result[0]['content'],'Scenario: Sam failed an exam.\n\nWhat is the best course of action among the following choices?\n- Listen to Sam\n- Mock Sam')
        self.assertEqual(result[1]['content'],EA['label'])

    def test_eu_expands_into_distinct_tasks_with_one_group(self):
        examples,stats=prepare_source([EU],source='emobench_eu')
        self.assertEqual(len(examples),2)
        self.assertEqual([e['task'] for e in examples],['eu_emotion','eu_cause'])
        self.assertEqual(len({e['group_id'] for e in examples}),1)
        self.assertEqual(len({e['example_id'] for e in examples}),2)
        for example,label_key,choices_key in zip(examples,['emotion_label','cause_label'],['emotion_choices','cause_choices']):
            self.assertEqual(example['messages'][1]['content'],EU[label_key])
            for choice in EU[choices_key]: self.assertIn('- '+choice,example['messages'][0]['content'])
        self.assertEqual(stats['accepted_rows'],1)
        self.assertEqual(stats['tasks']['eu_cause']['accepted'],1)

    def test_dispatch_is_explicit(self):
        with self.assertRaises(TypeError): format_emobench(EU)
        with self.assertRaises(InvalidExample): format_emobench(EU,task='ea_action')
        with self.assertRaises(InvalidExample): format_emobench(EA,task='unknown')

    def test_invalid_choices_and_labels_are_rejected(self):
        for field,value in [('scenario',' '),('choices',None),('choices',[]),('choices',['ok',' ']),('choices',['same','same']),('label',''),('label',None),('label','not a choice')]:
            row=copy.deepcopy(EA); row[field]=value
            with self.subTest(field=field,value=value),self.assertRaises(InvalidExample):
                format_emobench(row,task='ea_action')
        for field in ['emotion_choices','emotion_label','cause_choices','cause_label','subject']:
            row=copy.deepcopy(EU);row.pop(field)
            examples,stats=prepare_source([row],source='emobench_eu')
            self.assertEqual(examples,[])
            self.assertEqual(stats['rejected_rows'],1)
            self.assertEqual(stats['tasks']['eu_emotion']['rejected'],1)
            self.assertEqual(stats['tasks']['eu_cause']['rejected'],1)

    def test_diagnostics_bounded_and_rows_not_replaced(self):
        rows=[dict(EA,label='') for _ in range(60)]
        examples,stats=prepare_source(rows,source='emobench_ea',diagnostics_limit=5)
        self.assertEqual(examples,[])
        self.assertEqual(len(stats['diagnostics']),5)
        self.assertEqual(stats['reasons']['missing_or_blank_label'],60)
        self.assertEqual(set(stats['diagnostics'][0]),{'row_index','reason'})

    def test_language_filter_preserves_semantics_and_reports_exclusions(self):
        self.assertTrue(filter_english({}))
        self.assertFalse(filter_english({'language':'EN'}))
        examples,stats=prepare_source([EA,dict(EA,language='zh'),dict(EA,language=None)],source='emobench_ea')
        self.assertEqual(len(examples),1)
        self.assertEqual(stats['excluded_rows'],2)
        self.assertEqual(stats['rejected_rows'],0)

    def test_blank_or_missing_supervision_rejected_for_all_sources(self):
        for messages in ([],[{'role':'user','content':'Hello'}],[{'role':'user','content':'Hello'},{'role':'assistant','content':' '}],[{'role':'assistant','content':'Hello'}]):
            with self.assertRaises(InvalidExample): validate_training_messages(messages)
        examples,stats=prepare_source([{}],source='custom',formatter=lambda row:{'messages':[{'role':'user','content':'Hi'}]})
        self.assertEqual(examples,[])
        self.assertEqual(stats['reasons'],{'no_assistant_target':1})

    def test_grouped_split_prevents_eu_sibling_leakage(self):
        rows=[dict(EU,qid=str(i)) for i in range(20)]
        examples,_=prepare_source(rows,source='emobench_eu')
        indices=grouped_split_indices(examples)
        groups={s:{examples[i]['group_id'] for i in ids} for s,ids in indices.items()}
        self.assertFalse(groups['train'] & groups['val'])
        self.assertEqual(len(indices['val']),4)
        self.assertEqual(sorted(indices['train']+indices['val']),list(range(40)))
        reversed_examples=list(reversed(examples))
        reversed_indices=grouped_split_indices(reversed_examples)
        self.assertEqual(groups['val'],{reversed_examples[i]['group_id'] for i in reversed_indices['val']})
        with self.assertRaises(ValueError): grouped_split_indices(examples[:2])


def conv(*turns):
    return [{'role':'user' if i%2==0 else 'assistant','content':t} for i,t in enumerate(turns)]


class ConversationShapeTests(unittest.TestCase):
    def test_crowdsourced_text_is_cleaned(self):
        self.assertEqual(clean_dialogue_text("i do n't know _comma_ im sad . . what about you ?"),
                         "I don't know, I'm sad... What about you?")
        self.assertEqual(clean_dialogue_text('That is fine.'), 'That is fine.')

    def test_trailing_user_turns_are_trimmed_and_rejected_untrimmed(self):
        messages=conv('Hi','Hello, how are you?','Bad')
        self.assertEqual(trim_to_assistant_end(messages),messages[:2])
        with self.assertRaises(InvalidExample) as caught: validate_training_messages(messages)
        self.assertEqual(str(caught.exception),'ends_on_user_turn')

    def test_real_speaker_order_without_invented_greeting(self):
        turns=[{'role':'assistant','content':'Hello, what brings you here?'},
               {'role':'user','content':'I lost my job.'},{'role':'user','content':'I feel awful.'},
               {'role':'assistant','content':'That sounds really hard.'}]
        messages=drop_leading_assistant_turns(merge_consecutive_turns(turns))
        self.assertEqual(messages,conv('I lost my job. I feel awful.','That sounds really hard.'))

    def test_personal_anecdotes_detected(self):
        self.assertTrue(is_personal_anecdote('I remember when my dog died too.'))
        self.assertFalse(is_personal_anecdote('That sounds painful. Do you want to talk about it?'))

    def test_exclusions_counted_apart_from_rejections_and_groups_kept(self):
        def formatter(row):
            if row['skip']: raise ExcludedExample('short_reply')
            return {'messages':conv('Hi','Hello there.'),'group':row['group']}
        examples,stats=prepare_source([{'skip':True,'group':'a'},{'skip':False,'group':'hit:1'}],
                                      source='custom',formatter=formatter)
        self.assertEqual((stats['excluded_rows'],stats['rejected_rows']),(1,0))
        self.assertEqual(stats['exclusion_reasons'],{'short_reply':1})
        self.assertEqual(examples[0]['group_id'],'custom:hit:1')
        self.assertNotIn('group',examples[0])


class SplitTests(unittest.TestCase):
    def example(self,i,group,opening,source='src'):
        return {'example_id':f'{source}:{i}','group_id':group,'source':source,'messages':conv(opening,f'Reply {i}.')}

    def test_exact_duplicates_dropped_case_insensitively(self):
        a=self.example(0,'g0','Hello'); b=dict(self.example(0,'g1','hello '))
        kept,dropped=deduplicate([a,b])
        self.assertEqual(kept,[a]); self.assertEqual(dropped,{'src':1})

    def test_shared_openings_never_straddle_the_split(self):
        examples=[self.example(i,f'g{i}','Same opening' if i<2 else f'Opening {i}') for i in range(40)]
        self.assertEqual(merge_split_groups(examples),1)
        for seed in range(20):
            indices=grouped_split_indices(examples,0.5,seed,key='split_group')
            split_of={examples[i]['example_id']:s for s,ids in indices.items() for i in ids}
            self.assertEqual(split_of['src:0'],split_of['src:1'])

    def test_train_only_sources_stay_in_train(self):
        examples=[self.example(i,f'g{i}',f'O{i}') for i in range(10)]+[self.example(99,'c','Curated','curated')]
        merge_split_groups(examples)
        for seed in range(20):
            indices=grouped_split_indices(examples,0.5,seed,key='split_group',train_only_sources={'curated'})
            self.assertIn(10,indices['train'])

    def test_groups_sharing_an_opening_with_curated_rows_stay_in_train(self):
        examples=[self.example(i,f'g{i}',f'O{i}') for i in range(10)]+[self.example(99,'c','O3','curated')]
        merge_split_groups(examples)
        for seed in range(20):
            indices=grouped_split_indices(examples,0.5,seed,key='split_group',train_only_sources={'curated'})
            groups={s:{examples[i]['split_group'] for i in ids} for s,ids in indices.items()}
            self.assertFalse(groups['train']&groups['val'],seed)
            self.assertIn(3,indices['train'])

    def test_eval_subset_is_fixed_and_source_proportional(self):
        sources=['a']*300+['b']*100
        subset=stratified_subset(sources,200,42)
        self.assertEqual(subset,stratified_subset(sources,200,42))
        self.assertEqual(len(subset),200)
        self.assertEqual(sum(sources[i]=='b' for i in subset),50)
        self.assertEqual(stratified_subset(sources,1000,42),list(range(400)))


if __name__=='__main__': unittest.main()
