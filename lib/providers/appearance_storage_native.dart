import 'dart:io';
import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<File> _file() async => File(p.join((await getApplicationSupportDirectory()).path,'appearance-v1.json'));
Future<Map<String,dynamic>> loadAppearance() async {
  try {
    final file=await _file();
    if(!await file.exists()||await file.length()>1024*1024){return {};}
    return Map<String,dynamic>.from(jsonDecode(await file.readAsString()) as Map);
  } catch (_) {return {};}
}
Future<void> _pending=Future<void>.value();
Future<void> saveAppearance(Map<String,dynamic> value) {
  final bytes=utf8.encode(jsonEncode(value));
  if(bytes.length>1024*1024){return Future.error(StateError('外观数据超限'));}
  final next=_pending.then((_) async {
    final file=await _file();
    await file.parent.create(recursive:true);
    final temp=File('${file.path}.tmp');
    await temp.writeAsBytes(bytes,flush:true);
    await temp.rename(file.path);
  });
  _pending=next.catchError((Object _){});
  return next;
}
