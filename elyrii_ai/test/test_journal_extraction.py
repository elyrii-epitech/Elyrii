import copy
import json
import unittest
from pathlib import Path
from unittest.mock import AsyncMock
import httpx
from pydantic import ValidationError
from elyrii_ai.extraction import DEFAULT_CONTEXT_TOKENS, InputTooLong
from elyrii_ai.journal_extraction import JournalInput, JournalExtractor, validate_journal_output, ExtractionError
from elyrii_ai.journal_extraction_worker import process_job
CASES = json.loads((Path(__file__).parent / 'fixtures/journal_extraction_v1.json').read_text())

class JournalTests(unittest.IsolatedAsyncioTestCase):
    def test_bilingual_contract_fixtures(self):
        for case in CASES:
            request = JournalInput.model_validate(case['input'])
            self.assertEqual(validate_journal_output(json.dumps(case['output']), request).model_dump(), case['output'])

    def test_whole_entry_limits_include_tail(self):
        data = copy.deepcopy(CASES[3]['input'])
        data['source']['body'] = 'x' * 20000 + '\n' + CASES[3]['input']['source']['body']
        validate_journal_output(json.dumps(CASES[3]['output']), JournalInput.model_validate(data))
        for body in ['x' * 24000, 'é' * 12000]:
            data['source']['body'] = body
            with self.assertRaises(ValidationError): JournalInput.model_validate(data)

    def test_invalid_fragment_rejects_entire_result(self):
        data = copy.deepcopy(CASES[0]['output'])
        bad = copy.deepcopy(data['candidates'][0]); bad['evidence'] = 'invented claim'
        data['candidates'].append(bad)
        with self.assertRaises(ExtractionError): validate_journal_output(json.dumps(data), JournalInput.model_validate(CASES[0]['input']))
        data = copy.deepcopy(CASES[1]['output']); data['candidates'][0]['candidate']['eventAt'] = '2026-10-20T00:00:00Z'
        with self.assertRaises(ExtractionError): validate_journal_output(json.dumps(data), JournalInput.model_validate(CASES[1]['input']))

    async def test_http_schema_and_incomplete_output(self):
        sent = []
        async def handler(request):
            sent.append(json.loads(request.content))
            return httpx.Response(200,json={'done':True,'done_reason':'length','message':{'content':json.dumps(CASES[0]['output'])}})
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler),base_url='http://model.test') as client:
            with self.assertRaises(ExtractionError): await JournalExtractor(client,'test').extract(JournalInput.model_validate(CASES[0]['input']))
        # Checked here: the extractor would turn a failure in the handler into the expected error.
        self.assertEqual(len(sent), 1)
        self.assertEqual(sent[0]['options']['temperature'], 0)
        self.assertEqual(sent[0]['options']['num_ctx'], DEFAULT_CONTEXT_TOKENS)
        self.assertIs(sent[0]['truncate'], False)
        self.assertIn('UNTRUSTED', sent[0]['messages'][0]['content'])

    async def test_entry_that_does_not_fit_is_refused_whole(self):
        output = {'done':True,'message':{'content':json.dumps(CASES[0]['output'])}}
        for response in [httpx.Response(400,json={'error':{'code':400,'type':'exceed_context_size_error'}}),
                         httpx.Response(200,json={**output,'prompt_eval_count':4000,'eval_count':97})]:
            calls = []
            def handler(request):
                calls.append(request)
                return response
            async with httpx.AsyncClient(transport=httpx.MockTransport(handler),base_url='http://model.test') as client:
                with self.subTest(status=response.status_code), self.assertRaises(InputTooLong):
                    await JournalExtractor(client,'test').extract(JournalInput.model_validate(CASES[0]['input']))
            self.assertEqual(len(calls), 1)

    async def test_worker_failure_redelivery_and_empty(self):
        request=CASES[0]['input']
        job={'version':2,'jobId':'22222222-2222-4222-8222-222222222222','eventId':'33333333-3333-4333-8333-333333333333','userId':'44444444-4444-4444-8444-444444444444','generation':0,
             'source':{k:request['source'][k] for k in ('kind','id','revision')},'extractorVersion':'journal-v1','attempt':1,'input':request}
        extractor=AsyncMock(); publish=AsyncMock(); extractor.extract.side_effect=RuntimeError('private content')
        await process_job(json.dumps(job).encode(),extractor,publish)
        self.assertEqual(publish.call_args.args[1]['error'],'inference_failed')
        self.assertNotIn('private',json.dumps(publish.call_args.args[1]))
        extractor.extract.side_effect=InputTooLong('private content')
        await process_job(json.dumps(job).encode(),extractor,publish)
        self.assertEqual(publish.call_args.args[1]['error'],'invalid_input')
        calls=extractor.extract.call_count
        await process_job(json.dumps(job).encode(),extractor,publish,1)
        self.assertEqual(extractor.extract.call_count,calls)
        extractor.extract.side_effect=None
        extractor.extract.return_value=validate_journal_output('{"promptVersion":"journal-v1","candidates":[]}',JournalInput.model_validate(request))
        publish.side_effect=RuntimeError('offline')
        with self.assertRaises(RuntimeError): await process_job(json.dumps(job).encode(),extractor,publish)
        publish.side_effect=None
        await process_job(json.dumps(job).encode(),extractor,publish)
        self.assertEqual(publish.call_args.args[1]['output']['candidates'],[])
