import 'book_prompts.dart';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb,defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import '../../providers/theme_provider.dart';
import '../../providers/appearance_storage.dart';

Future<void> persistAppearance(WidgetRef ref) => saveAppearance({
  'palette':ref.read(paletteProvider).name,'mode':ref.read(themeProvider).name,
  'color':ref.read(customColorProvider).toARGB32(),'icon':ref.read(customIconProvider),
});
Future<void> saveAppearanceWithFeedback(BuildContext context,WidgetRef ref) async {
  try{await persistAppearance(ref);}
  catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('外观设置未能保存')));}
}

const _icons = {'':'曜石黑','MaoFanMono':'象牙白','MaoFanTeal':'松石绿','MaoFanOcean':'雾霭蓝'};
final _activeIcon = StateProvider<String>((ref) => '');
String _asset(String name) => 'assets/icons/${name.isEmpty ? 'AppIcon' : name}.png';
const _channel=MethodChannel('maofan/appearance');
Future<String?> _readIcon() async {
  try {
    final reply = await _channel.invokeMapMethod<String,dynamic>('currentIcon');
    final name=reply?['name'];
    if(reply?['supported']==true && name is String && _icons.containsKey(name))return name;
  } catch (_) { /* Platform unavailable. */ }
  return null;
}
Future<void> restoreAppIcon(WidgetRef ref) async {
  if (kIsWeb || defaultTargetPlatform!=TargetPlatform.iOS) return;
  final context=ref.context;
  final current=await _readIcon();
  if (current!=null && context.mounted)ref.read(_activeIcon.notifier).state=current;
}
class AppBrandIcon extends ConsumerWidget {
  const AppBrandIcon({super.key,this.size=40});
  final double size;
  @override Widget build(BuildContext context,WidgetRef ref){
    final image=ref.watch(customIconProvider);
    Widget content=Image.asset(_asset(ref.watch(_activeIcon)),fit:BoxFit.contain);
    if(image!=null){
      try{content=Image.memory(base64Decode(image),fit:BoxFit.cover,errorBuilder:(_,_,_)=>Image.asset('assets/logo.png'));}
      catch(_){}
    }
    return ClipRRect(borderRadius:BorderRadius.circular(size*.23),child:SizedBox.square(dimension:size,child:content));
  }
}

class AppearanceControls extends ConsumerStatefulWidget {
  const AppearanceControls({super.key});
  @override ConsumerState<AppearanceControls> createState()=>_AppearanceControlsState();
}
class _AppearanceControlsState extends ConsumerState<AppearanceControls>{
  bool _supported=false;
  @override void initState(){
    super.initState();
    if (!kIsWeb && defaultTargetPlatform==TargetPlatform.iOS) {
      _readIcon().then((name){
        if(!mounted || name==null)return;
        ref.read(_activeIcon.notifier).state=name;
        setState(()=>_supported=true);
      });
    }
  }
  bool _busy=false;
  String? _status;
  Future<void> _perform(Future<void> Function() action) async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{await action();}
    catch(_){if(mounted)setState(()=>_status='操作未完成，请检查图片格式或系统支持');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _color() async{
    final result=await pickBookColor(context,ref.read(customColorProvider));
    if(!mounted||result==null)return;
    ref.read(customColorProvider.notifier).state=result;
    ref.read(paletteProvider.notifier).state=AppPalette.custom;
    await persistAppearance(ref);
    if(mounted)setState(()=>_status='配色已应用');
  }
  Future<void> _photo() async{
    final selected=await FilePicker.platform.pickFiles(type:FileType.image,withData:true);
    if(!mounted||selected==null)return;
    final file=selected.files.single;
    final bytes=file.bytes;
    if(bytes==null||file.size>8*1024*1024)throw StateError('请选择8 MiB以内的图片');
    final codec=await ui.instantiateImageCodec(bytes,targetWidth:256,targetHeight:256);
    try{
      final frame=await codec.getNextFrame();
      try{
        final data=await frame.image.toByteData(format:ui.ImageByteFormat.png);
        if(data==null)throw StateError('图片无效');
        if(!mounted)return;
        ref.read(customIconProvider.notifier).state=base64Encode(data.buffer.asUint8List());
        await persistAppearance(ref);
        if(mounted)setState(()=>_status='应用内图标已保存');
      }finally{frame.image.dispose();}
    }finally{codec.dispose();}
  }
  Future<void> _systemIcon(String? name) async{
    await _channel.invokeMethod<void>('setIcon',{'name':name});
    final current=await _readIcon();
    if(!mounted)return;
    if(current!=(name??''))throw StateError('图标尚未切换');
    ref.read(_activeIcon.notifier).state=current!;
    setState(()=>_status='已切换为${_icons[current]}');
  }
  @override Widget build(BuildContext context){
    final custom=ref.watch(customIconProvider);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      OutlinedButton.icon(onPressed:_busy?null:()=>_perform(_color),icon:const Icon(Icons.colorize),label:const Text('自定义颜色')),
      const SizedBox(height:20),Text('应用图标',style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:12),
      const Row(children:[AppBrandIcon(size:64),SizedBox(width:16),Expanded(child:Text('应用内图标可使用本地照片；图片不会上传。'))]),
      Wrap(spacing:8,children:[
        OutlinedButton(onPressed:_busy?null:()=>_perform(_photo),child:const Text('选择照片')),
        if(custom!=null)TextButton(onPressed:_busy?null:()=>_perform(() async{
          ref.read(customIconProvider.notifier).state=null;await persistAppearance(ref);
        }),child:const Text('恢复默认图片')),
      ]),
      if(!kIsWeb&&defaultTargetPlatform==TargetPlatform.iOS)...[
        const SizedBox(height:12),const Text('iOS 桌面图标'),
        for(final e in _icons.entries)
          ListTile(contentPadding:EdgeInsets.zero, leading:ClipRRect(borderRadius:BorderRadius.circular(10),
              child:Image.asset(_asset(e.key),width:44,height:44,excludeFromSemantics:true)),
              title:Text(e.value),selected:ref.watch(_activeIcon)==e.key,
              trailing:ref.watch(_activeIcon)==e.key?const Icon(Icons.check_rounded):null,
              onTap:_busy||!_supported||ref.watch(_activeIcon)==e.key?null:()=>_perform(()=>_systemIcon(e.key.isEmpty?null:e.key))),
        if(!_supported)const Text('当前系统或安装方式暂不支持切换桌面图标。'),
      ],
      if(_status!=null)Text(_status!),
    ]);
  }
}

String bookColorHex(Color color) => '#${color.toARGB32().toRadixString(16).padLeft(8,'0').substring(2).toUpperCase()}';

Future<Color?> pickBookColor(BuildContext context,Color color,{String title='自定义主题配色'}) async {
  final values=await showBookEditor(context,title,[
    BookField('颜色',style:'color',value:bookColorHex(color)),
  ],confirm:'应用',fallback:() async{
    final result=await showDialog<Color>(context:context,builder:(context)=>StatefulBuilder(builder:(context,update){
      final hsv=HSVColor.fromColor(color);
      return AlertDialog(title:Text(title),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Container(height:52,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(18))),
        const Text('色相'),Slider(max:360,value:hsv.hue,onChanged:(v)=>update(()=>color=hsv.withHue(v).toColor())),
        const Text('饱和度'),Slider(value:hsv.saturation,onChanged:(v)=>update(()=>color=hsv.withSaturation(v).toColor())),
        const Text('明度'),Slider(value:hsv.value,onChanged:(v)=>update(()=>color=hsv.withValue(v).toColor())),
        Text('#${color.toARGB32().toRadixString(16).padLeft(8,'0').substring(2).toUpperCase()}'),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
        FilledButton(onPressed:()=>Navigator.pop(context,color),child:const Text('应用'))]);
    }));
    return result==null?null:[bookColorHex(result)];
  });
  if(!context.mounted||values==null)return null;
  return Color(0xff000000|int.parse(values.single.substring(1),radix:16));
}
