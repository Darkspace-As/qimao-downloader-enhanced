import hashlib
import unittest

from fetch_qimao_reviews import book_reviews, map_bubbles, paragraph_reviews, review


class RecordedClient:
    def __init__(self, responses):
        self.responses = iter(responses)
        self.requests = []

    def request(self, host, path, params, **options):
        self.requests.append((host, path, params, options))
        return {'data': next(self.responses)}


class ReviewTests(unittest.TestCase):
    def test_cursor_round_trip_and_short_filter_do_not_change_pagination(self):
        client = RecordedClient([
            {'evaluates_info': {'score': '9.5'}, 'next_id': '10@01/+==', 'list': [
                {'comment_id': '1', 'content': '原创长书评', 'words_num': 99},
            ]},
            {'next_id': '', 'list': [
                {'comment_id': '2', 'content': '原创短评', 'words_num': 4},
                {'comment_id': '2', 'content': '原创短评', 'words_num': 4},
            ]},
        ])
        result, status = book_reviews(client, '123', 2, '1', '1', 30)
        self.assertEqual(client.requests[1][2]['next_id'], '10@01/+==')
        self.assertEqual(client.requests[0][2]['need_common'], '1')
        self.assertEqual(client.requests[1][2]['need_common'], '0')
        self.assertEqual(result['data']['evaluates_info']['score'], '9.5')
        self.assertEqual([r['comment_id'] for r in result['data']['list']], ['2'])
        self.assertTrue(status['complete'])
        self.assertEqual(status['fetched'], 2)

    def test_rating_only_fills_remaining_evaluation_slots(self):
        client = RecordedClient([
            {'list': [{'comment_id': '1', 'content': '原创正文'}], 'fold_data': {'is_have': '1'}},
            {'comment_list': [{'comment_id': str(i), 'content': '', 'eval_rating': 1} for i in range(2, 8)]},
        ])
        root, status = book_reviews(client, '123', 2, '1', '1', evaluation_limit=4)
        self.assertEqual(len(root['data']['list']), 4)
        self.assertEqual(status['written_retained'], 1)
        self.assertEqual(status['rating_only_retained'], 3)

    def test_folded_pages_find_text_after_rating_only_page(self):
        client = RecordedClient([
            {'list': [{'comment_id': '1', 'content': '原创普通书评'}],
             'evaluates_info': {'eval_comment_count': '3'}, 'fold_data': {'is_have': '1'}},
            {'comment_list': [{'comment_id': '2', 'content': '', 'eval_rating': '1'}],
             'next_id': '1796_2655/+=='},
            {'comment_list': [{'comment_id': '3', 'content': '原创折叠短评', 'eval_rating': '2'},
                              {'comment_id': '3', 'content': '原创折叠短评', 'eval_rating': '2'}]},
        ])
        root, status = book_reviews(client, '123', 3, '1', '1', 30)
        self.assertEqual([r['comment_id'] for r in root['data']['list']], ['1', '3'])
        self.assertTrue(status['complete'])
        self.assertEqual(status['rating_only'], 1)
        self.assertEqual(status['records'], 3)
        self.assertEqual(status['source_pages'], {'normal': 1, 'folded': 2})
        self.assertEqual(client.requests[1][1], '/api/v2/book-comment/fold-list')
        self.assertNotIn('next_id', client.requests[1][2])
        self.assertEqual(client.requests[2][2]['next_id'], '1796_2655/+==')
        self.assertEqual(client.requests[2][2]['tag_id'], '1')
        self.assertEqual(client.requests[2][2]['sort'], '1')
        self.assertEqual(client.requests[1][3]['app_version'], '80400')

    def test_first_normal_request_initializes_source_before_sort(self):
        for sort in ('0', '1'):
            with self.subTest(sort=sort):
                client = RecordedClient([{'list': []}])
                _, status = book_reviews(client, '123', 1, '1', sort)
                self.assertEqual(len(client.requests), 1)
                self.assertEqual(client.requests[0][2]['sort'], sort)
                self.assertTrue(status['complete'])

    def test_hot_normal_sort_does_not_leak_into_folded_request(self):
        client = RecordedClient([
            {'list': [], 'fold_data': {'is_have': '1'}},
            {'comment_list': [], 'next_id': 'fold-cursor'},
            {'comment_list': []},
        ])
        book_reviews(client, '123', 3, '1', '0')
        self.assertEqual([r[2]['sort'] for r in client.requests], ['0', '1', '1'])
        self.assertEqual(client.requests[2][2]['next_id'], 'fold-cursor')

    def test_folded_hint_is_not_source_exhaustion(self):
        client = RecordedClient([{'list': [], 'fold_data': {'is_have': '1'}}])
        _, status = book_reviews(client, '123', 1, '1', '1')
        self.assertFalse(status['complete'])
        self.assertEqual(status['next_source'], 'folded')
        self.assertIsNone(status['next_id'])

    def test_empty_page_with_cursor_is_not_completion(self):
        client = RecordedClient([{'list': [], 'next_id': 'next'}])
        _, status = book_reviews(client, '123', 1, '1', '1')
        self.assertFalse(status['complete'])
        self.assertEqual(status['next_id'], 'next')

    def test_repeated_cursor_fails(self):
        client = RecordedClient([{'list': [], 'next_id': 'same'}] * 2)
        with self.assertRaisesRegex(ValueError, '重复'):
            book_reviews(client, '123', 2, '1', '1')

    def test_raw_whitespace_hash_and_ambiguous_lines(self):
        line = '\u3000原创段落 \r'
        pid = hashlib.md5(line.encode()).hexdigest()[:8]
        repeated = hashlib.md5('重复'.encode()).hexdigest()[:8]
        matches, unresolved = map_bubbles(line + '\n重复\n重复', [
            {'p': pid, 'c': '2'}, {'p': repeated, 'c': '5'},
        ])
        self.assertEqual(matches[0]['text'], line)
        self.assertEqual(matches[0]['index'], 0)
        self.assertEqual(unresolved, [repeated])
        self.assertNotEqual(hashlib.md5(line.strip().encode()).hexdigest()[:8], pid)

    def test_paragraph_zones_deduplicate_and_more_uses_get(self):
        row = {'comment_id': 'a', 'content': '原创段评'}
        client = RecordedClient([
            {'hot_zone': {'comment_count': '1', 'comment_list': [row]},
             'time_zone': {'comment_count': '3', 'comment_list': [row], 'next_id': 'cursor'}},
            {'comment_count': '3', 'comment_list': [row, {'comment_id': 'b', 'content': '第二条'}],
             'next_id': ''},
        ])
        result, status = paragraph_reviews(client, '123', '456', 'abcdef01', 2, '0')
        self.assertTrue(client.requests[0][3]['post'])
        self.assertFalse(client.requests[1][3].get('post', False))
        self.assertEqual(client.requests[1][2]['next_id'], 'cursor')
        self.assertEqual(result['data']['time_zone']['comment_count'], '3')
        self.assertEqual(status['retained'], 2)
        self.assertTrue(status['complete'])

    def test_source_display_time_is_not_parsed_as_creation_time(self):
        result = review({'comment_id': '5', 'content': '原创短评', 'nickname': '测试',
                         'eval_rating': '2', 'like_count': '0', 'comment_time': '05-30 广东',
                         'last_reply_time': '1770000000'}, '123')
        self.assertIsNone(result['time'])
        self.assertEqual(result['likes'], 0)
        self.assertEqual(result['rating'], 2)
        self.assertEqual(result['nickname'], '测试')


if __name__ == '__main__':
    unittest.main()
