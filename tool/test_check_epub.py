"""Synthetic ZIP fixtures test only the Python checker, not the Dart exporter."""
import tempfile
import unittest
import zipfile
from pathlib import Path
from check_epub import check


class CheckerTest(unittest.TestCase):
    def build(self, path, target_type='footnote', target='note'):
        with zipfile.ZipFile(path, 'w') as z:
            z.writestr('mimetype', 'application/epub+zip', compress_type=zipfile.ZIP_STORED)
            z.writestr('META-INF/container.xml', '<container><rootfiles><rootfile full-path="EPUB/package.opf"/></rootfiles></container>')
            z.writestr('EPUB/package.opf', '<package version="3.0"><manifest><item id="nav" href="nav.xhtml" properties="nav"/><item id="c" href="text/c.xhtml"/></manifest><spine><itemref idref="c"/></spine></package>')
            z.writestr('EPUB/nav.xhtml', '<html><body><a href="text/c.xhtml">Chapter</a></body></html>')
            z.writestr('EPUB/text/c.xhtml', f'<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body><p>TEST<a id="ref" epub:type="noteref" href="#{target}">[2]</a></p><aside id="note" epub:type="{target_type}"><p>TEST COMMENT</p><a href="#ref">Back</a></aside></body></html>')

    def test_valid_reference(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d)/'test.epub'
            self.build(p)
            self.assertEqual(check(p)['noterefs'], 1)

    def test_wrong_semantics(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d)/'test.epub'
            self.build(p, target_type='chapter')
            with self.assertRaisesRegex(AssertionError, 'target footnote'):
                check(p)

    def test_missing_target(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d)/'test.epub'
            self.build(p, target='missing')
            with self.assertRaisesRegex(AssertionError, 'target missing'):
                check(p)


if __name__ == '__main__':
    unittest.main()
