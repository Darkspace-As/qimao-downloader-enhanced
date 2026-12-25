import '../widgets/book_actions.dart';
import 'package:flutter/material.dart';
import '../widgets/book_page_bar.dart';
import '../../enhanced/download/paragraph_collection_plan.dart';
import '../../enhanced/download/paragraph_coverage.dart';
import '../widgets/paragraph_coverage_chart.dart';

class ParagraphManagementScreen extends StatefulWidget {
  const ParagraphManagementScreen({super.key,required this.record});
  final Map<String,dynamic> record;
  @override
  State<ParagraphManagementScreen> createState()=>_ParagraphManagementScreenState();
}
class _ParagraphManagementScreenState extends State<ParagraphManagementScreen> {
  var strategy=ParagraphCollectionStrategy.coverage;
  static const labels={
    ParagraphCollectionStrategy.coverage:'全书覆盖优先',
    ParagraphCollectionStrategy.popular:'热门段落优先',
    ParagraphCollectionStrategy.complete:'章节完整优先',
    ParagraphCollectionStrategy.custom:'指定章节顺序',
  };
  void act(String action)=>Navigator.pop(context,(action,strategy));
  @override
  Widget build(BuildContext context) {
    final record=widget.record;
    final raw=record['metrics'];
    final metrics=raw is Map ? raw : const {};
    final total=record['requestedChapters'];
    final historical=ParagraphCoverage.parse(metrics['historicalParagraphCoverageV1'] ?? metrics['paragraphCoverageV1'],
      expectedChapters:total is int ? total : null);
    final scan=record['rc16Scan'];
    final scanned=scan is Map ? ParagraphCoverage.parse(scan['states'],expectedChapters:total is int ? total : null) : null;
    final unknown=scanned?.count('U');
    final reasons=scan is Map && scan['unmatched'] is List ? scan['unmatched'] : metrics['rc16Unmatched'];
    return Scaffold(appBar: const BookPageBar('段评管理中心'),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(record['title']?.toString() ?? '未命名',style:Theme.of(context).textTheme.titleLarge),
          Text('正文：${total ?? '未知'} 章 · 实际段评 ${metrics['writtenParagraph'] ?? '未知'} 条'),
          Text('本 EPUB 含段评章节：${metrics['writtenParagraphChapters'] ?? '未知'}'),
          if(historical!=null) Text('历史来源观察：${historical.states.length-historical.count('U')} / ${historical.states.length} 章'),
          if(scanned!=null && unknown!=null) Text('独立扫描有观察：${scanned.states.length-unknown} / ${scanned.states.length} 章（含异常）'),
          if(scan is Map && scan['first'] != null) Text('最近扫描第 ${scan['first']}–${scan['last']} 章 · 匹配来源 ${scan['sourceRows'] ?? '未知'} 条'),
          if(scan is Map && scan['inherited']==true) const Text('继承原副本的扫描观察；下一轮仍需核验来源。'),
          if(metrics['rc16PlannedGap']!=null) Text('上轮计划缺口：${metrics['rc16PlannedGap']} 条（不是全书总量）'),
          const Text('历史观察不代表当前来源完整。所有采集均需主动确认；普通单轮最多1000次请求、30分钟。'),
        ]))),
        if(historical!=null) ...[
          const SizedBox(height:12),
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('历史收录观察',style:Theme.of(context).textTheme.titleMedium),
              const SizedBox(height:12),
              ParagraphCoverageChart(coverage:historical),
            ]))),
        ],
        if(scanned!=null) ...[
          const SizedBox(height:12),
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('最近独立扫描',style:Theme.of(context).textTheme.titleMedium),
              const SizedBox(height:12),
              ParagraphCoverageChart(coverage:scanned),
            ]))),
        ],
        const SizedBox(height:12),
        Card(child:Column(children:[
          ListTile(title:const Text('采集策略'), subtitle:Text(labels[strategy]!),
            trailing:const Icon(Icons.chevron_right),onTap:() async {
              final chosen=await chooseBookAction(context,'采集策略',[
                for(final e in labels.entries)
                  BookAction(e.key,e.value,e.key==strategy?'checkmark.circle.fill':'circle',
                    detail:e.key==strategy?'当前策略':''),
              ]);
              if(mounted && chosen!=null)setState(()=>strategy=chosen);
            }),
          const Divider(height:1),
          ListTile(leading:const Icon(Icons.travel_explore),title:const Text('独立扫描章节气泡'),
            subtitle:const Text('不采集详情、不修改 EPUB'),onTap:()=>act('scan')),
          const Divider(height:1),
          ListTile(leading:const Icon(Icons.play_arrow),title:const Text('智能补评 · 全书副本'),
            subtitle:const Text('选择最多100章，保留其余正文与原评论'),onTap:()=>act('smart')),
          const Divider(height:1),
          ListTile(title:const Text('全书范围补评'),onTap:()=>act('all')),
          const Divider(height:1),
          ListTile(title:const Text('仅另存指定章节'),onTap:()=>act('range')),
        ])),
        const SizedBox(height:12),
        Card(child:Column(children:[
          ExpansionTile(title:const Text('未匹配及异常报告'),children:[
            if(reasons is List && reasons.isNotEmpty)
              for(final reason in reasons.take(100)) ListTile(title:Text(reason.toString())),
            if(reasons is! List || reasons.isEmpty) const ListTile(title:Text('无已保存异常明细；不代表全部章节已核验。')),
          ]),
          const Divider(height:1),
          ListTile(title:const Text('管理正文快照'),onTap:()=>act('snapshots')),
          const Divider(height:1),
          ListTile(title:const Text('结束补评并清理'),subtitle:const Text('原 EPUB 保留'),onTap:()=>act('finish')),
        ])),
      ]));
  }
}
