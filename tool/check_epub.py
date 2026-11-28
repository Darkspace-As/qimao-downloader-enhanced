#!/usr/bin/env python3
"""Supplemental offline structural checks; NOT a substitute for EPUBCheck."""
import argparse
import posixpath
import struct
import urllib.parse
import xml.etree.ElementTree as ET
import zipfile


def check(path):
    with zipfile.ZipFile(path) as z:
        infos = z.infolist()
        assert infos and infos[0].filename == 'mimetype', 'mimetype is not first'
        assert infos[0].compress_type == zipfile.ZIP_STORED, 'mimetype must be STORE'
        assert not infos[0].extra, 'mimetype has extra fields'
        assert z.read('mimetype') == b'application/epub+zip', 'bad mimetype bytes'
        names = z.namelist()
        assert len(names) == len(set(names)), 'duplicate ZIP entries'
        assert all(not n.startswith('/') and '..' not in n.split('/') for n in names), 'unsafe ZIP path'
        with open(path, 'rb') as f:
            header = f.read(30)
        values = struct.unpack('<IHHHHHIIIHH', header)
        assert values[0] == 0x04034b50 and values[3] == 0 and values[-1] == 0, 'bad local mimetype header'
        container = ET.fromstring(z.read('META-INF/container.xml'))
        rootfile = container.find('.//{*}rootfile')
        assert rootfile is not None, 'missing rootfile'
        opfpath = rootfile.attrib['full-path']
        package = ET.fromstring(z.read(opfpath))
        assert package.attrib.get('version') == '3.0', 'not EPUB 3'
        base = posixpath.dirname(opfpath)
        manifest = package.find('{*}manifest')
        assert manifest is not None, 'missing manifest'
        items = list(manifest)
        byid = {item.attrib['id']: item for item in items}
        assert len(byid) == len(items), 'duplicate manifest IDs'
        navs = [x for x in items if 'nav' in x.attrib.get('properties', '').split()]
        assert len(navs) == 1, 'need exactly one nav'
        for item in items:
            target = posixpath.normpath(posixpath.join(base, urllib.parse.unquote(item.attrib['href'])))
            assert target in names, f'missing resource: {target}'
        spine = package.find('{*}spine')
        assert spine is not None and len(spine), 'empty spine'
        for ref in spine:
            assert ref.attrib['idref'] in byid, 'unresolved spine'
        xmls = {name: ET.fromstring(z.read(name)) for name in names if name.endswith(('.xhtml', '.opf', '.xml'))}
        noteref_count = 0
        for name, tree in xmls.items():
            ids = [n.attrib['id'] for n in tree.iter() if 'id' in n.attrib]
            assert len(ids) == len(set(ids)), f'duplicate IDs in {name}'
            if not name.endswith('.xhtml'):
                continue
            for node in tree.iter():
                if 'noteref' in node.attrib.get('{http://www.idpf.org/2007/ops}type', '').split():
                    noteref_count += 1
                    link = urllib.parse.urlsplit(node.attrib.get('href', ''))
                    assert link.fragment and not link.scheme and not link.netloc, 'noteref requires local fragment'
                    dest = posixpath.normpath(posixpath.join(posixpath.dirname(name), urllib.parse.unquote(link.path))) if link.path else name
                    assert dest in xmls, 'noteref document missing'
                    targets = [n for n in xmls[dest].iter() if n.attrib.get('id') == urllib.parse.unquote(link.fragment)]
                    assert len(targets) == 1, 'noteref target missing or duplicated'
                    assert 'footnote' in targets[0].attrib.get('{http://www.idpf.org/2007/ops}type', '').split(), 'noteref must target footnote'
                for attr in ('src', 'href'):
                    link = node.attrib.get(attr)
                    if not link:
                        continue
                    parsed = urllib.parse.urlsplit(link)
                    assert not parsed.scheme and not parsed.netloc, f'remote link/resource: {link}'
                    target = posixpath.normpath(posixpath.join(posixpath.dirname(name), urllib.parse.unquote(parsed.path))) if parsed.path else name
                    assert target in names, f'broken link: {name} -> {link}'
                    if parsed.fragment:
                        assert target in xmls and any(n.attrib.get('id') == urllib.parse.unquote(parsed.fragment) for n in xmls[target].iter()), f'broken anchor: {link}'
        return {'entries': len(names), 'manifest': len(items), 'spine': len(spine), 'noterefs': noteref_count}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('epub')
    args = parser.parse_args()
    print(check(args.epub))
