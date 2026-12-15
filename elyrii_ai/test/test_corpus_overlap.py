"""CPU-only checks for the indexed corpus audit, with no training imports."""
import unittest
from elyrii_ai.training.benchmark.audit_corpus import Matcher, trigrams
from elyrii_ai.training.benchmark.overlap import normalize


def matcher(text):
    words=normalize(text).split()
    return Matcher([{'id':'fixture','split':'held_out','kind':'user','text':text,
                     'words':words,'grams':trigrams(words)}])


class CorpusOverlapTests(unittest.TestCase):
    def test_short_normalized_exact_is_flagged_as_generic(self):
        hit=matcher('How are you feeling now?').match('HOW are you feeling now!')[0]
        self.assertTrue(hit['exact'])
        self.assertTrue(hit['short_generic_candidate'])

    def test_long_containment_not_diluted_by_surrounding_text(self):
        query='I need some help preparing for a difficult conversation with my friend'
        hit=matcher(query).match('other words '*100+query+' more words'*100)[0]
        self.assertTrue(hit['contiguous_containment'])
        self.assertLess(hit['trigram_jaccard'],.75)

    def test_near_match_without_exact_match(self):
        hit=matcher('I need a little support with my difficult exam today').match('I need a little support with my difficult exam tomorrow')[0]
        self.assertFalse(hit['exact'])
        self.assertGreaterEqual(hit['trigram_jaccard'],.75)

    def test_short_substring_and_unrelated_text_are_not_reported(self):
        self.assertEqual(matcher('thank you').match('I wanted to thank you for this'),[])
        self.assertEqual(matcher('I feel worried about what might happen in my interview tomorrow').match('The cat is sleeping beside a window'),[])


if __name__=='__main__': unittest.main()
