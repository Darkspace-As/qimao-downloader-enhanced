#!/usr/bin/env python3
"""Fetch bounded pages of Qimao book reviews and hash-matched paragraph comments.

Python 3.10+, standard library only. Run from a checkout of this repository.
The signing key is read from the existing Dart client, not duplicated here.
"""
import argparse
from collections import defaultdict
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
COMMENT_HOST = 'api-cmnt.wtzw.com'
MAX_BYTES = 5 * 1024 * 1024


def sign(params, key):
    values = {name: str(value) for name, value in params.items() if name != 'sign'}
    message = ''.join(name + '=' + values[name] for name in sorted(values)) + key
    return {**values, 'sign': hashlib.md5(message.encode('utf-8')).hexdigest()}


class Client:
    def __init__(self, app_version='73720'):
        source = (ROOT / 'lib/core/api_client.dart').read_text(encoding='utf-8')
        match = re.search(r"_signKey\s*=\s*'([^']+)'", source)
        if match is None:
            raise ValueError('无法读取现有 ApiClient 签名配置')
        self.key = match[1]
        self.headers = sign({
            'AUTHORIZATION': '', 'app-version': app_version,
            'application-id': 'com.****.reader', 'channel': 'unknown',
            'net-env': '1', 'platform': 'android', 'qm-params': '', 'reg': '0',
        }, self.key)
        self.last_request = 0.0

    def request(self, host, path, params, *, post=False, signed=True, app_version=None):
        time.sleep(max(0, 0.5 - (time.monotonic() - self.last_request)))
        values = sign(params, self.key) if signed else params
        encoded = urlencode(values)
        headers = dict(self.headers) if signed else {}
        if signed and app_version is not None:
            headers = sign({**headers, 'app-version': app_version}, self.key)
        body = None
        url = 'https://' + host + path
        if post:
            headers['Content-Type'] = 'application/x-www-form-urlencoded'
            body = encoded.encode('utf-8')
        else:
            url += '?' + encoded
        try:
            with urlopen(Request(url, data=body, headers=headers), timeout=20) as response:
                payload = response.read(MAX_BYTES + 1)
        except HTTPError as error:
            raise ValueError(f'{path} 返回 HTTP {error.code}') from None
        except URLError as error:
            raise ValueError(f'{path} 连接失败：{error.reason}') from None
        finally:
            self.last_request = time.monotonic()
        if len(payload) > MAX_BYTES:
            raise ValueError('接口响应超过 5 MiB')
        root = json.loads(payload)
        if not isinstance(root, dict):
            raise ValueError('接口响应必须是 JSON 对象')
        if root.get('errors'):
            error = root['errors']
            raise ValueError(f"{path}：{error.get('code')} {error.get('details')}")
        if not isinstance(root.get('data'), dict):
            raise ValueError(f'{path} 缺少 data 对象')
        return root


def unique_rows(rows):
    seen = set()
    result = []
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get('content'), str):
            raise ValueError('评论记录缺少正文')
        comment_id = str(row.get('comment_id') or '')
        if not comment_id:
            raise ValueError('评论记录缺少 comment_id')
        if comment_id not in seen:
            seen.add(comment_id)
            result.append(row)
    return result


def next_cursor(data, seen):
    value = data.get('next_id')
    if value is None or value == '':
        return None
    if not isinstance(value, str):
        raise ValueError('next_id 必须是字符串')
    if value in seen:
        raise ValueError('接口重复返回相同 next_id，已停止翻页')
    seen.add(value)
    return value


def book_reviews(client, book_id, pages, tag, sort, short_max=None, evaluation_limit=None):
    rows, votes, seen, record_ids = [], [], set(), set()
    cursor, source = None, 'normal'
    summary = {}
    rating_only = 0
    complete = False
    source_pages = {'normal': 0, 'folded': 0}
    for page in range(pages):
        folded = source == 'folded'
        params = {'book_id': book_id, 'circle_id': book_id, 'tag_id': tag,
                  'sort': '1' if folded else sort, 'need_common': '1' if page == 0 else '0'}
        if cursor is not None:
            params['next_id'] = cursor
        path = '/api/v2/book-comment/fold-list' if folded else '/api/v2/community/book-evaluates'
        options = {'app_version': '80400'} if folded else {}
        data = client.request(COMMENT_HOST, path, params, **options)['data']
        source_pages[source] += 1
        batch = data.get('comment_list' if folded else 'list')
        if not isinstance(batch, list):
            raise ValueError('书评响应缺少评论列表')
        if page == 0:
            summary = {k: v for k, v in data.items() if k not in ('list', 'fold_data', 'next_id')}
        for row in unique_rows(batch):
            comment_id = str(row['comment_id'])
            if comment_id in record_ids:
                continue
            record_ids.add(comment_id)
            if not row['content'].strip():
                if integer(row.get('eval_rating')) not in (1, 2, 3):
                    raise ValueError('空正文记录缺少有效评价等级')
                rating_only += 1
                if evaluation_limit is not None and len(votes) < evaluation_limit:
                    votes.append(row)
                continue
            rows.append(row)
        cursor = next_cursor(data, seen)
        if cursor is None:
            fold_info = data.get('fold_data') or {}
            if not folded and str(fold_info.get('is_have')) == '1':
                source = 'folded'
                seen = set()  # Independent endpoint, independent source cursors.
            else:
                complete = True
                break
    fetched = len(rows)
    if short_max is not None:
        # Folded records have no words_num; use actual Unicode text length.
        rows = [row for row in rows if (integer(row.get('words_num'))
                if integer(row.get('words_num')) is not None else len(row['content'].strip())) <= short_max]
    written = len(rows)
    if evaluation_limit is not None:
        rows = (rows + votes)[:evaluation_limit]
    # A merged import is not a raw endpoint page. Keep routing in capture only.
    return {'data': {**summary, 'list': rows, 'next_id': ''}}, {
        'pages': page + 1, 'source_pages': source_pages, 'fetched': fetched,
        'retained': len(rows), 'written_retained': min(written, len(rows)),
        'rating_only_retained': sum(not row['content'].strip() for row in rows),
        'rating_only': rating_only, 'records': len(record_ids),
        'next_source': None if complete else source, 'next_id': cursor,
        'complete': complete, 'short_max_words': short_max,
    }


def map_bubbles(text, bubbles):
    """Only match hashes of original UTF-8 lines, before whitespace changes."""
    positions = defaultdict(list)
    lines = text.split('\n')
    for index, line in enumerate(lines):
        if line.strip():
            positions[hashlib.md5(line.encode('utf-8')).hexdigest()[:8]].append(index)
    matches, unresolved = [], []
    for bubble in bubbles:
        count = integer(bubble.get('c'))
        if not count:
            continue
        paragraph_id = str(bubble['p'])
        indices = positions.get(paragraph_id, [])
        if len(indices) != 1:
            unresolved.append(paragraph_id)
            continue
        index = indices[0]
        matches.append({'paragraphId': paragraph_id, 'index': index, 'text': lines[index],
                        'previousText': lines[index - 1] if index else None,
                        'nextText': lines[index + 1] if index + 1 < len(lines) else None,
                        'reportedCount': count})
    return matches, unresolved


def chapter_mapping(client, book_id, chapter_id, text_path=None):
    catalog = client.request('api-ks.wtzw.com', '/api/v1/chapter/chapter-list',
                             {'id': book_id, 'chapter_ver': '0'})['data']['chapter_lists']
    catalog.sort(key=lambda chapter: int(chapter['chapter_sort']))
    chapter = next((c for c in catalog if str(c['id']) == chapter_id), None)
    if chapter_id == 'first' and catalog:
        chapter = catalog[0]
    if chapter is None:
        raise ValueError('目录中找不到所选章节')
    chapter_id = str(chapter['id'])
    if text_path:
        # read_text() would normalize CRLF before the platform hash is computed.
        text = Path(text_path).read_bytes().decode('utf-8')
    else:
        shared = client.request('api-bc.wtzw.com', '/api/v1/h5/adapt-reader',
                                {'book_id': book_id, 'page': '1'}, signed=False)['data']
        source = next((c for c in shared.get('chapter_list', [])
                       if str(c['id']) == chapter_id), None)
        if source is None:
            raise ValueError('分享页没有本章原文，请用 --chapter-text 提供保留原始空白的 UTF-8 章节文件')
        text = source['chapter_content']
    data = client.request(COMMENT_HOST, '/api/v1/paragraph/bubbles', {
        'book_id': book_id, 'chapters': json.dumps([{
            'chapter_id': chapter_id, 'chapter_md5': chapter['content_md5'],
        }], separators=(',', ':')),
    }, post=True)['data']
    mapped = next((c for c in data.get('chapters', [])
                   if str(c['chapter_id']) == chapter_id), None)
    if mapped is None or not isinstance(mapped.get('bubbles'), list):
        raise ValueError('气泡响应缺少当前章节')
    matches, unresolved = map_bubbles(text, mapped['bubbles'])
    return chapter, matches, unresolved


def paragraph_reviews(client, book_id, chapter_id, paragraph_id, pages, hot):
    params = {'book_id': book_id, 'chapter_id': chapter_id, 'paragraph_id': paragraph_id,
              'hot': hot, 'check_cmt_id': '', 'exposed_ids': '', 'need_common': '0'}
    root = client.request(COMMENT_HOST, '/api/v2/paragraph/first', params, post=True)
    data = root['data']
    if 'time_zone' not in data and 'hot_zone' not in data:
        raise ValueError('段评响应缺少评论分区')
    time_zone, hot_zone = data.get('time_zone') or {}, data.get('hot_zone') or {}
    rows = list(hot_zone.get('comment_list') or []) + list(time_zone.get('comment_list') or [])
    seen = set()
    cursor = next_cursor(time_zone, seen)
    completed_pages = 1
    for _ in range(1, pages):
        if cursor is None:
            break
        more = client.request(COMMENT_HOST, '/api/v2/paragraph/more',
                              {**params, 'next_id': cursor})['data']
        if not isinstance(more.get('comment_list'), list):
            raise ValueError('段评续页缺少 comment_list')
        rows.extend(more['comment_list'])
        cursor = next_cursor(more, seen)
        completed_pages += 1
    rows = unique_rows(rows)
    result = {'data': {'time_zone': {
        'comment_list': rows, 'comment_count': time_zone.get('comment_count', hot_zone.get('comment_count')),
        'next_id': cursor or '',
    }}}
    return result, {'pages': completed_pages, 'retained': len(rows),
                    'next_id': cursor, 'complete': cursor is None}


def integer(value):
    return int(str(value)) if re.fullmatch(r'\d+', str(value)) else None


def review(row, book_id, paragraph=None):
    user = row.get('user_info') or {}
    rating = integer(row.get('eval_rating'))
    result = {'type': 'paragraph' if paragraph else 'book', 'id': str(row['comment_id']),
              'source': 'qimao-online', 'bookId': book_id, 'body': row['content'] or None,
              'nickname': row.get('nickname') or user.get('nickname'),
              'likes': integer(row.get('like_count')),
              'rating': rating if rating in (1, 2, 3) else None, 'time': None}
    if paragraph:
        result['chapterId'] = paragraph['chapterId']
        anchor = {key: paragraph[key] for key in ('index', 'text', 'previousText', 'nextText')}
        normalized = re.sub(r'[\s\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]+', ' ', anchor['text']).strip()
        anchor['hash'] = hashlib.sha256(normalized.encode('utf-8')).hexdigest()
        result['anchor'] = anchor
    return result


def write_json(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', encoding='utf-8', dir=path.parent, delete=False) as file:
        temporary = Path(file.name)
        json.dump(value, file, ensure_ascii=False, indent=2)
        file.write('\n')
    try:
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('book_id')
    parser.add_argument('--book-pages', type=int, default=1, choices=range(1, 11))
    parser.add_argument('--tag', choices=['1', '3', '4', '5', '6'], default='1')
    parser.add_argument('--sort', choices=['latest', 'hot'], default='latest')
    parser.add_argument('--short-max-words', type=int)
    parser.add_argument('--evaluation-limit', type=int, choices=range(1, 101), help='文字优先，真实无文字评分补齐至总收录上限')
    parser.add_argument('--chapter', help='章节 ID，或 first 代表目录第一章')
    parser.add_argument('--chapter-text', type=Path)
    parser.add_argument('--paragraphs', type=int, choices=range(1, 21), default=1)
    parser.add_argument('--paragraph-pages', type=int, choices=range(1, 11), default=1)
    parser.add_argument('--output', type=Path, default=Path('qimao-reviews.json'))
    parser.add_argument('--reviews-output', type=Path, help='额外输出现有 ReviewBatch 可直接导入的 version 1 JSON')
    args = parser.parse_args()
    if not re.fullmatch(r'\d{1,30}', args.book_id):
        parser.error('book_id 必须为数字')
    if args.short_max_words is not None and args.short_max_words < 1:
        parser.error('--short-max-words 必须大于 0')
    if args.chapter_text and not args.chapter:
        parser.error('--chapter-text 需要同时指定 --chapter')
    if args.reviews_output and args.output.resolve() == args.reviews_output.resolve():
        parser.error('两个输出文件必须使用不同路径')
    client = Client('73720')
    bundle = {'bookId': args.book_id, 'paragraphs': [], 'capture': {
        'fetched_at': datetime.now(timezone.utc).isoformat(),
        'book_app_version': '73720', 'folded_app_version': '80400', 'paragraph_app_version': '80400',
        'tag_id': args.tag, 'sort': args.sort, 'status': 'partial',
    }}
    reviews = []
    try:
        root, status = book_reviews(client, args.book_id, args.book_pages, args.tag,
                                    '1' if args.sort == 'latest' else '0', args.short_max_words, args.evaluation_limit)
        bundle['bookResponse'] = root
        bundle['capture']['book'] = status
        reviews.extend(review(row, args.book_id) for row in root['data']['list'])
        if args.chapter:
            client = Client('80400')
            chapter, matches, unresolved = chapter_mapping(client, args.book_id, args.chapter, args.chapter_text)
            bundle['capture']['chapter'] = {
                'id': str(chapter['id']), 'matched_paragraphs': len(matches),
                'unresolved_paragraph_ids': unresolved, 'selected_paragraphs': min(args.paragraphs, len(matches)),
            }
            if not matches:
                raise ValueError('没有能唯一匹配原文的有评论段落，已保存书评')
            for anchor in matches[:args.paragraphs]:
                root, status = paragraph_reviews(client, args.book_id, str(chapter['id']),
                    anchor['paragraphId'], args.paragraph_pages, '0' if args.sort == 'latest' else '1')
                entry = {**anchor, 'chapterId': str(chapter['id']), 'response': root, 'capture': status}
                bundle['paragraphs'].append(entry)
                reviews.extend(review(row, args.book_id, entry) for row in root['data']['time_zone']['comment_list'])
        bundle['capture']['status'] = 'requested_pages_fetched'
    except (ValueError, OSError, KeyError, TypeError) as error:
        bundle['capture']['error'] = str(error)
        print(f'获取未完成：{error}', file=sys.stderr)
    write_json(args.output, bundle)
    if args.reviews_output:
        write_json(args.reviews_output, {'version': 1, 'reviews': reviews})
    for row in reviews:
        label = row['body'] if row['body'] is not None else f"仅评分（来源等级 {row['rating']}）"
        print(f"[{row['type']}] {row.get('nickname') or '匿名'}：{label}")
    book_status = bundle['capture'].get('book', {})
    print(f"书评正文 {book_status.get('written_retained', 0)} 条；收录无文字评分 {book_status.get('rating_only_retained', 0)} 条；来源无文字评分 {book_status.get('rating_only', 0)} 条；"
          f"列表状态：{'已读完' if book_status.get('complete') else '未读完（请求页数上限或错误）'}", file=sys.stderr)
    print(f'已保存 {len(reviews)} 条评论到 {args.output}', file=sys.stderr)
    return 1 if 'error' in bundle['capture'] else 0


if __name__ == '__main__':
    sys.exit(main())
