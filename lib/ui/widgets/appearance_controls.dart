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

class AppBrandIcon extends ConsumerWidget {
  const AppBrandIcon({super.key,this.size=40});
  final double size;
  @override Widget build(BuildContext context,WidgetRef ref){
    final image=ref.watch(customIconProvider);
    Widget content=Image.asset('assets/logo.png',fit:BoxFit.contain);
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
  static const _channel=MethodChannel('maofan/appearance');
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
    var color=ref.read(customColorProvider);
    final result=await showDialog<Color>(context:context,builder:(context)=>StatefulBuilder(builder:(context,update){
      final hsv=HSVColor.fromColor(color);
      return AlertDialog(title:const Text('自定义主题配色'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Container(height:52,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(18))),
        const Text('色相'),Slider(max:360,value:hsv.hue,onChanged:(v)=>update(()=>color=hsv.withHue(v).toColor())),
        const Text('饱和度'),Slider(value:hsv.saturation,onChanged:(v)=>update(()=>color=hsv.withSaturation(v).toColor())),
        const Text('明度'),Slider(value:hsv.value,onChanged:(v)=>update(()=>color=hsv.withValue(v).toColor())),
        Text('#${color.toARGB32().toRadixString(16).padLeft(8,'0').substring(2).toUpperCase()}'),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('取消')),
        FilledButton(onPressed:()=>Navigator.pop(context,color),child:const Text('应用'))]);
    }));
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
    if(mounted)setState(()=>_status='桌面图标已切换');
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
        Wrap(spacing:8,children:[
          for(final entry in const <String?,String>{null:'原版','MaoFanMono':'黑白','MaoFanOcean':'海蓝'}.entries)
            OutlinedButton(onPressed:_busy?null:()=>_perform(()=>_systemIcon(entry.key)),child:Text(entry.value)),
        ]),
        const Text('iOS 仅允许切换随安装包提供的桌面图标。任意照片可用作应用内图标；桌面照片图标可通过快捷指令添加。'),
      ],
      if(_status!=null)Text(_status!),
    ]);
  }
}
