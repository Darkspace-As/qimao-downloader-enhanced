"""Offline reference capacity experiment, not Dart or EPUBCheck. Synthetic text only."""
import argparse
import hashlib
import json
import pathlib
import resource
import sqlite3
import tempfile
import time
import zipfile
import xml.sax.saxutils as xml


def run(root):
    dbpath = root / 'reviews.sqlite'
    c = sqlite3.connect(dbpath)
    c.executescript('''PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;
    CREATE TABLE anchors(key TEXT PRIMARY KEY,book TEXT,payload TEXT,bytes INTEGER);
    CREATE TABLE records(seq INTEGER PRIMARY KEY AUTOINCREMENT,key TEXT UNIQUE NOT NULL,book TEXT NOT NULL,chapter TEXT NOT NULL,anchor TEXT,payload TEXT NOT NULL,bytes INTEGER NOT NULL);
    CREATE INDEX records_book_seq ON records(book,seq);
    CREATE INDEX records_chapter_seq ON records(book,chapter,seq);
    CREATE INDEX records_anchor_seq ON records(book,chapter,anchor,seq);''')
    book = 'synthetic'
    prev = 0
    try:
        for target in (10000, 100000, 400000, 4000000):
            start = time.monotonic()
            for lo in range(prev, target, 10000):
                rows, anchors = [], {}
                for i in range(lo, min(lo + 10000, target)):
                    ch = f'c{i//1000:04d}'
                    a = f'{ch}:{(i%1000)//20}'
                    body = f'原创离线压力样本 {i}'
                    payload = json.dumps({'type':'paragraph','id':str(i),'source':'synthetic','bookId':book,
                                          'chapterId':ch,'body':body,'nickname':'原创测试'},
                                         ensure_ascii=False,separators=(',',':'))
                    key = hashlib.sha256(f'{book}:{ch}:{i}'.encode()).hexdigest()
                    aj = json.dumps({'text':'原创段落 '+a},ensure_ascii=False)
                    anchors[a] = (a,book,aj,len(aj.encode()))
                    rows.append((key,book,ch,a,payload,len(payload.encode())))
                c.executemany('INSERT OR IGNORE INTO anchors VALUES(?,?,?,?)',anchors.values())
                c.executemany('INSERT INTO records(key,book,chapter,anchor,payload,bytes) VALUES(?,?,?,?,?,?)',rows)
                c.commit()
            insert_time = time.monotonic()-start
            c.execute('PRAGMA wal_checkpoint(TRUNCATE)')
            c.close()
            c = sqlite3.connect(dbpath)
            assert c.execute('SELECT count(*) FROM records').fetchone()[0] == target
            start = time.monotonic()
            last = seen = 0
            digest = hashlib.sha256()
            dest = root / 'stream.jsonl'
            with dest.open('wb') as out:
                while True:
                    rows = c.execute('SELECT seq,payload FROM records WHERE book=? AND seq>? ORDER BY seq LIMIT 250',(book,last)).fetchall()
                    if not rows:
                        break
                    for last,payload in rows:
                        data = payload.encode()+b'\n'
                        out.write(data)
                        digest.update(data)
                        seen += 1
            assert seen == target
            stream_time = time.monotonic()-start
            file_hash = hashlib.sha256()
            with dest.open('rb') as source:
                for chunk in iter(lambda:source.read(1024*1024),b''):
                    file_hash.update(chunk)
            assert file_hash.digest() == digest.digest()
            print(json.dumps({'rows':target,'insert_increment_s':round(insert_time,2),
                'jsonl_stream_s':round(stream_time,2),'database_mib':round(dbpath.stat().st_size/1048576,2),
                'jsonl_mib':round(dest.stat().st_size/1048576,2),
                'peak_rss_mib':round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss/1024,2),
                'sha256':digest.hexdigest(),'reopen_count_verified':True}),flush=True)
            prev = target
            dest.unlink()
        start = time.monotonic()
        n = 0
        path = root / 'stream.zip'
        with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_STORED,allowZip64=True) as z:
            for volume in range(40):
                with z.open(f'volume-{volume+1:04d}.xml','w',force_zip64=True) as out:
                    out.write(b'<reviews>')
                    for (payload,) in c.execute('SELECT payload FROM records WHERE seq>? AND seq<=? ORDER BY seq',
                                                (volume*100000,(volume+1)*100000)):
                        row = json.loads(payload)
                        out.write(('<review>'+xml.escape(row['body'])+'</review>\n').encode())
                        n += 1
                    out.write(b'</reviews>')
        assert n == 4000000
        with zipfile.ZipFile(path) as z:
            assert z.testzip() is None
        print(json.dumps({'stream_zip_rows':n,'volumes':40,'zip_mib':round(path.stat().st_size/1048576,2),
            'seconds':round(time.monotonic()-start,2),
            'peak_rss_mib':round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss/1024,2),
            'zip_crc_verified':True}),flush=True)
    finally:
        c.close()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--temp-parent', help='Optional directory on a disk with several GiB free')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='review-reference-',dir=args.temp_parent) as directory:
        run(pathlib.Path(directory))
