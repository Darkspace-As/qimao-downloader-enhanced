# 七猫评价资料接入（main 后续候选）

## 2026-12-02 折叠评价来源修复

普通列表之外已接入 `/api/v2/book-comment/fold-list`。书籍 `13177839` 实测取得第 6 条真实文字评价；1322 条评价记录包含 1316 条无文字评分。请求链、运行示例及验证数据见[折叠评价说明](QIMAO_FOLDED_REVIEWS.md)。

## 2026-12-01 在线验证与脚本

基于 main `649f0d3` 增加 `tool/fetch_qimao_reviews.py`，Python 3.10+ 标准库即可运行。
脚本读取仓库现有 `lib/core/api_client.dart` 的签名配置。请在完整仓库中运行。

```sh
# 两页书评，以及第一章两个段落各两页评论
python3 tool/fetch_qimao_reviews.py 1699531 --book-pages 2 --chapter first --paragraphs 2 --paragraph-pages 2 --output qimao-1699531.json --reviews-output reviews.json

# 首批精华书评
python3 tool/fetch_qimao_reviews.py 1699531 --tag 6 --output featured.json

# 在请求的两页内筛选 words_num <= 30 的短评
python3 tool/fetch_qimao_reviews.py 1699531 --book-pages 2 --short-max-words 30 --output short-reviews.json
```

终端直接打印真实评论正文。`--output` 保存评分、原始评论字段、分页游标和段落映射，
可以在书籍详情的「批量导入已有段落映射与评论 JSON」中导入。
`--reviews-output` 可选，输出现有独立评论工具与 `tool/export_reviews.dart` 支持的 version 1 格式。
`capture` 标识实际页数、保留条数和是否还有下一页。达到用户设定页数不会标为全量完成。
已完成的书评或段落会在后续请求失败时保留，失败进程返回非零退出码。

这本书实测取得 60 条书评、39 条段评（两个段落），总计 99 个不重复评论 ID。
首章 45 个有评论的气泡能唯一匹配原始行；另一个气泡对应重复原文，保留在
`unresolved_paragraph_ids` 中，没有强行定位。段评只在原始行 MD5 前 8 位与气泡 `p` 相符时采集。
其他章节可指定 `--chapter 章节ID --chapter-text 原始章节.txt`，文件须保留原始换行及空白。
分享页包含的章节可以自动取得原文。脚本每次最多读取 10 页书评和 20 个段落，每段最多 10 页。

本次统计为 `score=9.5`、`eval_people_count=1.3万人评价`、`eval_comment_count=12590`。
这是本次请求的返回值，后续应继续以接口返回为准。展示型人数按原文保留，不换算为精确整数。
短评与长书评共用 book-evaluates。`eval_rating` 保留 1/2/3 分类值。
`comment_time` 和 `last_reply_time` 保存在原始响应中；当前 Review 的 `time` 留空，避免把最后回复时间当成发布时间。

书评请求使用 app-version 73720，首屏 `need_common=1` 获取统计，续页为 0。
段评请求使用 80400，first 使用 POST，more 使用 GET。实测 73720 的 more 返回参数错误。
两类请求都复用已有 ApiClient 的参数/请求头签名，下一页原样传回 `next_id`。
Flutter 书评页支持加载下一页，解析器兼容旧导入格式及真实响应中的昵称、ID、点赞、评价等级。

## 已提交功能
- 书籍详情显示评分、评价人数、评价评论数和已载入评论数量。
- 书评与段评资料页：明确授权后可尝试用户提供的公开首批请求，或导入有权使用的原始 JSON。
- 书评读取 data.evaluates_info、data.list；评分、人数、评论数分别保存，不互相替代。好评率保留来源数值，不推断比例单位。
- 段评读取 hot_zone / time_zone 的 comment_list，重合内容去重；comment_count 不相加。缺少稳定 ID、点赞数及时间的响应不虚构字段。
- EPUB 书籍信息页独立输出评价资料；书评附录、段评脚注复用现有生成器。按真实段落原文及可选上下文匹配，无法可靠定位时不强行插入。
- 数据按书籍 ID 隔离、当前会话保存；首批响应不冒充全量。需要启用相应收录项并明确允许部分导出。

## 使用步骤
1. 发现页搜索一本有权使用的书，打开书评、段评与评分。
2. 勾选权限确认，查询评分与首批书评，或导入书评响应。
3. 段评需要来源提供的 chapter_id、paragraph_id、原文段落位置（从 0 起）和段落文本；可选上一段与下一段。查询该段或导入响应。
4. 也可导入整份本书评论资料（下方结构），最多 5 MiB、1000 个段落、10000 条评论。导入整份资料替换本书会话数据。
5. 返回详情页下载 EPUB，开启书评/段评收录并允许部分导出；关闭评论收录仍可保留评价统计。

## 批量导入结构（自定义本地封装，非平台原始协议）
以下均为原创示例，不代表实际接口响应：
```json
{
  "bookId": "123",
  "bookResponse": {
    "data": {
      "evaluates_info": {
        "score": "9.2",
        "eval_people_count": 20,
        "eval_comment_count": 10
      },
      "list": [{"user_info": {"nickname": "示例"}, "content": "原创书评"}]
    }
  },
  "paragraphs": [
    {
      "chapterId": "c1",
      "paragraphId": "source-provided-id",
      "index": 0,
      "text": "原创正文",
      "response": {
        "data": {
          "time_zone": {
            "comment_count": 1,
            "comment_list": [{"user_info": {"nickname": "示例"}, "content": "原创段评"}]
          }
        }
      }
    }
  ]
}
```
必须替换为真实书籍、章节和段落标识及合法取得的响应。没有段落标识时不要填写推测值。

## 验证范围
在线验证覆盖上述一本书的有限页数、两个段落的续页及原文哈希匹配。
章节评论与楼中楼回复尚未接入。Flutter 内手工段落查询保留原入口，脚本提供自动气泡匹配与导入。
不对全书评论覆盖率作保证。已有 rc.5 安装包不包含这些源码变化，设备界面验收须另行进行。
