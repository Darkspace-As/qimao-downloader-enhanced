// Stored ZIP32 entries, streamed to disk. EPUB mimetype is first and uncompressed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class StreamingEpubZip {
  StreamingEpubZip(this._file);
  final RandomAccessFile _file;
  final _central=<Uint8List>[];
  final _names=<String>{};
  bool _finished=false;
  static final _crcTable=List<int>.generate(256,(i){
    var v=i;
    for(var j=0;j<8;j++) { v=(v&1)!=0?(v>>>1)^0xedb88320:v>>>1; }
    return v;
  });
  static ByteData _header(int size,int signature)=>ByteData(size)..setUint32(0,signature,Endian.little);
  static void _u16(ByteData h,int pos,int value)=>h.setUint16(pos,value,Endian.little);
  static void _u32(ByteData h,int pos,int value)=>h.setUint32(pos,value,Endian.little);
  Future<void> text(String name,String value)=>entry(name,Stream.value(utf8.encode(value)));
  Future<void> entry(String name,Stream<List<int>> chunks) async {
    if(_finished || _names.length>=65534 || !_names.add(name) || name.startsWith('/') ||
        name.split('/').contains('..') || (_names.length==1 && name!='mimetype')) {
      throw StateError('Invalid EPUB entry');
    }
    final encoded=utf8.encode(name);
    final offset=await _file.position();
    if(encoded.length>65535 || offset>=0xffffffff) throw StateError('ZIP32 capacity');
    final local=_header(30,0x04034b50);
    _u16(local,4,20); _u16(local,6,0x800); _u16(local,12,33); _u16(local,26,encoded.length);
    await _file.writeFrom(local.buffer.asUint8List());
    await _file.writeFrom(encoded);
    var length=0,crc=0xffffffff;
    final pending=BytesBuilder(copy:false);
    await for(final chunk in chunks) {
      length+=chunk.length;
      if(length>=0xffffffff || offset+30+encoded.length+length>=0xffffffff) throw StateError('ZIP32 capacity');
      for(final byte in chunk) { crc=(crc>>>8)^_crcTable[(crc^byte)&255]; }
      pending.add(chunk);
      if(pending.length>=64*1024) await _file.writeFrom(pending.takeBytes());
    }
    if(pending.isNotEmpty) await _file.writeFrom(pending.takeBytes());
    crc=(crc^0xffffffff)&0xffffffff;
    final end=await _file.position();
    _u32(local,14,crc); _u32(local,18,length); _u32(local,22,length);
    await _file.setPosition(offset); await _file.writeFrom(local.buffer.asUint8List()); await _file.setPosition(end);
    final central=_header(46,0x02014b50);
    _u16(central,4,20); _u16(central,6,20); _u16(central,8,0x800); _u16(central,14,33);
    _u32(central,16,crc); _u32(central,20,length); _u32(central,24,length); _u16(central,28,encoded.length); _u32(central,42,offset);
    _central.add(Uint8List.fromList([...central.buffer.asUint8List(),...encoded]));
  }
  Future<void> finish() async {
    if(_finished || _names.isEmpty) throw StateError('Invalid ZIP state');
    _finished=true;
    final offset=await _file.position();
    var size=0;
    for(final row in _central) { size+=row.length; if(offset+size+22>=0xffffffff) throw StateError('ZIP32 capacity'); await _file.writeFrom(row); }
    final end=_header(22,0x06054b50);
    _u16(end,8,_names.length); _u16(end,10,_names.length);
    _u32(end,12,size); _u32(end,16,offset);
    await _file.writeFrom(end.buffer.asUint8List()); await _file.flush();
  }
}
