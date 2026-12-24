// Native ZIP32 reader: central directory only in memory, one verified entry at a time.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class BoundedZipEntry {
  const BoundedZipEntry(this.name,this.method,this.flags,this.crc,this.packed,this.size,this.offset);
  final String name;
  final int method,flags,crc,packed,size,offset;
}

class BoundedEpubZip {
  BoundedEpubZip._(this.file,this.entries,this._centralOffset);
  final File file;
  final List<BoundedZipEntry> entries;
  final int _centralOffset;
  static const maxArchiveBytes=2*1024*1024*1024;
  static const maxExpandedBytes=2*1024*1024*1024;
  static const maxEntryBytes=64*1024*1024;
  static const maxDirectoryBytes=16*1024*1024;
  static final _crc=List<int>.generate(256,(i){
    var v=i;
    for(var j=0;j<8;j++){v=(v&1)!=0?(v>>>1)^0xedb88320:v>>>1;}
    return v;
  });
  static int _u16(ByteData b,int i)=>b.getUint16(i,Endian.little);
  static int _u32(ByteData b,int i)=>b.getUint32(i,Endian.little);
  static Future<Uint8List> _read(RandomAccessFile f,int pos,int count) async {
    await f.setPosition(pos);
    final bytes=await f.read(count);
    if(bytes.length!=count) throw const FormatException('ZIP truncated');
    return bytes;
  }
  static bool _safe(String name)=>name.isNotEmpty && !name.startsWith('/') &&
    !name.contains(r'\') && !name.contains('\u0000') &&
    !name.split('/').any((s)=>s=='..' || s=='.');

  static Future<BoundedEpubZip> open(File file) async {
    if(await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file) {
      throw const FormatException('EPUB must be a regular file');
    }
    final length=await file.length();
    if(length<22 || length>maxArchiveBytes) throw const FormatException('ZIP file size');
    final f=await file.open();
    try {
      final tailSize=length<65557?length:65557;
      final tail=ByteData.sublistView(await _read(f,length-tailSize,tailSize));
      var end=-1;
      for(var i=tailSize-22;i>=0;i--){
        if(_u32(tail,i)==0x06054b50 && i+22+_u16(tail,i+20)==tailSize){end=i;break;}
      }
      if(end<0 || _u16(tail,end+4)!=0 || _u16(tail,end+6)!=0 ||
          _u16(tail,end+8)!=_u16(tail,end+10)) {
        throw const FormatException('Unsupported ZIP directory');
      }
      final count=_u16(tail,end+10),size=_u32(tail,end+12),offset=_u32(tail,end+16);
      if(count==0 || count==65535 || size>maxDirectoryBytes || offset+size!=length-tailSize+end) {
        throw const FormatException('ZIP64, oversized or malformed directory');
      }
      final raw=await _read(f,offset,size),b=ByteData.sublistView(raw);
      final entries=<BoundedZipEntry>[],names=<String>{};
      var pos=0,expanded=0;
      for(var i=0;i<count;i++){
        if(pos+46>size || _u32(b,pos)!=0x02014b50) throw const FormatException('ZIP central header');
        final flags=_u16(b,pos+8),method=_u16(b,pos+10);
        final crc=_u32(b,pos+16),packed=_u32(b,pos+20),unpacked=_u32(b,pos+24);
        final n=_u16(b,pos+28),extra=_u16(b,pos+30),comment=_u16(b,pos+32),local=_u32(b,pos+42);
        if(n==0 || pos+46+n+extra+comment>size || _u16(b,pos+34)!=0 ||
            (flags&~0x80e)!=0 || (method!=0 && method!=8) ||
            unpacked>maxEntryBytes || local+30>offset || (method==0 && packed!=unpacked)){
          throw const FormatException('Unsupported or oversized ZIP entry');
        }
        final name=utf8.decode(raw.sublist(pos+46,pos+46+n));
        if(!_safe(name) || !names.add(name)) throw const FormatException('Unsafe or duplicate ZIP path');
        expanded+=unpacked;
        if(expanded>maxExpandedBytes) throw const FormatException('ZIP expanded size limit');
        entries.add(BoundedZipEntry(name,method,flags,crc,packed,unpacked,local));
        pos+=46+n+extra+comment;
      }
      if(pos!=size || entries.first.name!='mimetype' || entries.first.method!=0 ||
          entries.first.offset!=0 || entries.first.size!=20) {
        throw const FormatException('EPUB mimetype or directory');
      }
      return BoundedEpubZip._(file,List.unmodifiable(entries),offset);
    } finally {await f.close();}
  }

  late final _byName={for(final entry in entries) entry.name:entry};
  BoundedZipEntry require(String name)=>_byName[name]??(throw const FormatException('Missing EPUB entry'));

  Stream<List<int>> read(BoundedZipEntry e) async* {
    final f=await file.open();
    late int start;
    Uint8List? small;
    try {
      final h=ByteData.sublistView(await _read(f,e.offset,30));
      if(_u32(h,0)!=0x04034b50 || _u16(h,6)!=e.flags || _u16(h,8)!=e.method) {
        throw const FormatException('ZIP local header mismatch');
      }
      final n=_u16(h,26),extra=_u16(h,28);
      if(e.offset+30+n+extra>_centralOffset) throw const FormatException('ZIP local name bounds');
      if(e.name=='mimetype'&&extra!=0)throw const FormatException('EPUB mimetype extra field');
      if(utf8.decode(await _read(f,e.offset+30,n))!=e.name) throw const FormatException('ZIP name mismatch');
      if((e.flags&8)==0&&(_u32(h,14)!=e.crc||_u32(h,18)!=e.packed||_u32(h,22)!=e.size))throw const FormatException('ZIP local sizes or CRC mismatch');
      start=e.offset+30+n+extra;
      if(start+e.packed>_centralOffset) throw const FormatException('ZIP entry bounds');
      // Short documents fit in one bounded read using the already-checked
      // handle. Avoid a second open and a separate file stream per chapter.
      if (e.packed <= 65536 && e.size <= 65536) {
        small = await _read(f, start, e.packed);
      }
    } finally {await f.close();}
    final packed = small == null ? file.openRead(start,start+e.packed) : Stream<List<int>>.value(small);
    final stream=e.method==0?packed:packed.transform(ZLibDecoder(raw:true));
    var count=0,crc=0xffffffff;
    await for(final chunk in stream){
      count+=chunk.length;
      if(count>e.size || count>maxEntryBytes) throw const FormatException('ZIP expansion exceeds declared size');
      for(final byte in chunk){crc=(crc>>>8)^_crc[(crc^byte)&255];}
      yield chunk;
    }
    if(count!=e.size || ((crc^0xffffffff)&0xffffffff)!=e.crc) throw const FormatException('ZIP entry CRC or size mismatch');
  }
  Future<Uint8List> bytes(BoundedZipEntry e,{int limit=maxEntryBytes}) async {
    if(e.size>limit) throw const FormatException('EPUB entry exceeds memory limit');
    final result=Uint8List(e.size);
    var offset=0;
    await for(final chunk in read(e)){
      result.setRange(offset,offset+chunk.length,chunk);
      offset+=chunk.length;
    }
    return result;
  }
  Future<void> verify() async {
    for(final e in entries){await read(e).drain<void>();}
    if(utf8.decode(await bytes(require('mimetype')))!='application/epub+zip') {
      throw const FormatException('Invalid EPUB mimetype');
    }
  }
}
