# 七猫书评、章评、段评公开来源审计

- 公开网页取证：2026-11-24 20:01–20:04（Asia/Shanghai）。
- 报告完成：2026-11-25；本次续作仅恢复并核对落盘证据，没有重复网络请求。
- 优先级：书评、段评优先；章评同时核查。
- 证据目录：[evidence/reviews/](../evidence/reviews/)。本任务不修改业务代码、不实现未知接口。

## 1. 结论及产品边界

**暂不支持在线获取七猫书评、章评或段评。** 本次样本中未取得可验证的评论列表，也没有确认无需鉴权即可获取这些列表的 HTTP 数据接口、分页协议或段落锚定协议。因此没有可交付的真实评论 API 请求/响应样本；不能以空数组代替“来源尚未支持”，也不能展示模拟评论并称其为抓取结果。

已确认公开可访问的是书籍详情 HTML、首章 HTML、网页静态脚本，以及 HTML 内嵌的书籍/章节元数据。**评分、好评徽章、推荐语不等于读者评论列表。** 脚本中的原生评论管理路由不等于 HTTP 接口。

这一结论只覆盖下列抽样、当时的页面与会话，不证明七猫所有网页或 App 都不存在评论功能。尚未完成登录态页面、全部懒加载脚本、所有书籍和 App 内评论页面的调查。若继续推进，先取得用户本人正常访问所得的非敏感合法样本，详见第 7 节。

## 2. 先核对旧源码：确无评论实现

证据：[source-audit.json](../evidence/reviews/source-audit.json)。

实际核对旧快照目录：`../qimao-snapshot/shing-yu-swiftcat-downloader-flutter-1aad711/lib/`，共 **14 个 Dart 文件**。检索表达式为 `comment|review|书评|章评|段评|评论|reply|paragraph`（忽略大小写）。仅命中 `lib/core/epub_builder.dart:318–320` 的正文分段变量 `paragraphs`，不是段评。

结合 API、模型和 UI 检查：

- `lib/core/api_client.dart` 只有搜索、书籍详情、目录、下载链接与章节解密流程，没有评论请求方法。搜索参数固定 `page=1`，这是书籍搜索分页，不能借作评论分页。
- `lib/models/book.dart` 定义 `Book`、`BookChapter`、`SearchResultBook`；章节字段为 `id/title/sort`，没有评论 ID、作者、回复、评论正文或段落锚点模型。
- 旧 UI 文件没有评论入口或列表流程。
- 证据 JSON 包含每个旧 Dart 文件的 SHA-256，以及取证时与当前对应文件的字节比较；旧 API、模型等一致，首页已有增强修改。

**版本区别：** 初次检索当前 `lib/` 时尚无评论命中；随后再次落盘核对时当前文件已增至 29 个，出现 `lib/enhanced/reviews/`、独立评论工具入口等其他开发中的代码。其 `UnsupportedReviewProvider` 明示来源未提供接口。不能将这些后增离线模型/工具算成旧版功能，也不能从它们推导出七猫线上字段。这份报告不替这些并行开发模块作功能验收。

来源可信度沿用 [AUDIT.md](AUDIT.md) 的限制：旧快照此前获取曾使用 `curl -k`，本地哈希与字节相同不等于重新认证了上游身份。本次网页取证没有使用该快照的签名、密钥或 App 接口。

## 3. 实际请求与原始响应

以下请求均为普通公开 GET；curl 未主动提供 Cookie、Authorization 或签名，未使用 `-k/--insecure`。实际 curl 命令成功，没有出现 CA 错误，也未跳过 TLS 验证。响应设置的匿名 `acw_tc` Cookie 不代表请求携带了登录凭据。

| 请求 URL | HTTP 结果及响应范围 | 落盘证据 |
|---|---|---|
| `https://www.qimao.com/shuku/195958/` | 200，`text/html; charset=utf-8`，72536 bytes；《盖世神医》详情 | `desktop.headers.txt`、`desktop.html` |
| `https://www.qimao.com/shuku/1879266/` | 200，HTML，77602 bytes；《封总，太太想跟你离婚很久了》详情 | `second-book.headers.txt`、`second-book.html` |
| `https://www.qimao.com/shuku/195958-499610/` | 200，HTML，40427 bytes；真实详情链接指向的首章 | `chapter.headers.txt`、`chapter.html` |
| `https://m.qimao.com/shuku/195958/?hasNavBar=false&full_screen=3` | curl 默认 UA 收到 302，转到 `https://www.qimao.com/shuku/195958/`，最终 200、73075 bytes | `mobile.headers.txt`、`mobile.html` |

**重要：`mobile.html` 实际是重定向后的桌面页，不能冒充移动版原始 HTML。**

真实请求命令形式（当时在项目根目录执行）：

```sh
curl -L --max-time 30 -D evidence/reviews/desktop.headers.txt -o evidence/reviews/desktop.html https://www.qimao.com/shuku/195958/
curl -L --max-time 30 -D evidence/reviews/chapter.headers.txt -o evidence/reviews/chapter.html https://www.qimao.com/shuku/195958-499610/
curl -L --max-time 30 -D evidence/reviews/second-book.headers.txt -o evidence/reviews/second-book.html https://www.qimao.com/shuku/1879266/
curl -L --max-time 30 -D evidence/reviews/mobile.headers.txt -o evidence/reviews/mobile.html 'https://m.qimao.com/shuku/195958/?hasNavBar=false&full_screen=3'
```

第一份真实响应头摘录：

```http
HTTP/1.1 200 OK
Date: Tue, 24 Nov 2026 12:02:37 GMT
Content-Type: text/html; charset=utf-8
Content-Length: 72536
```

桌面详情响应内嵌 JS 摘录（不是独立 JSON API；省略号仅为报告节选）：

```javascript
E.bookDetail={book_id:D,original_book_id:f,latest_chapter_id:"1792766733", ... score:"9.3", ... catalogue_num:"4592"};
// 推荐书条目中出现：
short_comment:"我，医武双绝，从女子监狱走出后，全球震动！"
```

压缩脚本的 `D/f` 等是函数局部别名，不能当作字段值直接用于接口实现。

## 4. 网页是否展示评论

### 桌面详情（两本）

[html-analysis.json](../evidence/reviews/html-analysis.json) 保存 HTML 字节数、哈希、脚本地址、关键字上下文与段落标签抽样。两份详情 HTML 各有 10 个评论相关英文命中，均为推荐书对象的 `short_comment`。没有获得包含读者身份、评论正文、评论 ID、时间、回复关系的评论列表。

《盖世神医》有 `score:"9.3"`，徽章包括“累计好评30万个”等。这些是聚合评分/荣誉文案，不是可遍历评论数或列表总数；不可据此宣布“已获取30万条书评”。`short_comment` 的上下文是推荐书营销简介，不能当成当前书籍的读者短评。

### 桌面章节

`chapter.html` 的上述评论关键字检索为零命中。首章正文可见普通 `<p>` 标签；抽样段落没有可确认的评论段落 ID。内嵌状态含 `bookId`、`chapterId`、`currentBookId`、`currentChapterId`，这些是阅读器定位，不是评论锚定协议。

### 移动浏览器补充观察

此前 browser 实际从桌面详情导航到 `https://m.qimao.com/shuku/195958/?hasNavBar=false&full_screen=3`，页面展示作品评分、阅读人数、人气、简介、目录和正文。执行 JS 看到 `window.__NUXT__` 的 `book_detail`、`first_fifty_chapter_list`，以及章节 `id/title/is_vip/update_time/words/index/chapter_sort`。

这些观察留存在会话工具返回中，**没有保存完整移动 DOM 或 HAR 到证据目录**，证明强度低于原始落盘 HTML。后续精简提取尝试返回 `Browser is not active`，没有取得该次结果，不能把未执行的检索或 XHR 过滤当成成功证据。此前资源清单也不是完整网络日志，不能用它证明绝无后台接口。

## 5. 静态脚本线索：不能升级为接口契约

实际下载了页面引用的以下四个脚本，保存在证据目录；未下载所有脚本，也未做完整反混淆或运行时请求追踪：

- `https://cdn-front.qimao.com/qimao/pc/js/c0ccc87.js` → `pc-c0ccc87.js`
- `https://cdn-front.qimao.com/qimao/pc/js/8885834.js` → `pc-8885834.js`
- `https://cdn-front.qimao.com/qimao/m/d9b9ba7.js` → `m-d9b9ba7.js`
- `https://cdn-front.qimao.com/qimao/m/0a280ea.js` → `m-0a280ea.js`

[script-review-matches.json](../evidence/reviews/script-review-matches.json) 保存筛选结果与上下文。结果包括：

```javascript
Q.callNativeAsync(te,et.ROUTER,f({uri:"/comment/mangager_page"},t))
J.callNative("native",et.ROUTER,{data:["/comment/mangager_page",t]})
```

这里的 `mangager` 拼写来自原文。**这是通过原生桥分发的页面路由，不是 HTTP 地址。** 未见 HTTP 方法、主机、评论列表响应或分页契约，故没有拼接域名尝试请求，更没有实现它。

另外命中通用空态 `comment:"无评论"` 和“本站所收录小说作品、社区话题、书库评论均属其个人行为，不代表本站立场”的声明；都不能证明当前书籍页面提供评论列表。“无评论”是组件资源文案，不是某次 API 返回空列表。

## 6. 分页、关联及锚点核验表

| 所需信息 | 本次证据 | 可采用程度 |
|---|---|---|
| 书籍定位 | URL 的 `195958/1879266`，内嵌 `book_id/bookId` | 可标识已观察书页；不能推导评论接口参数名 |
| 章节定位 | 首章 URL `195958-499610`，阅读器 `chapterId/currentChapterId`；移动列表 `id/chapter_sort/index` | 可描述章节；不同数据源 ID 映射未验证 |
| 书评/章评/段评列表端点 | 未确认 | 暂不支持在线获取 |
| 评论 `page/page_size/cursor/has_more/total` | 无真实列表响应 | 未知，不借用搜索或目录分页 |
| 排序方式、回复分页、父评论 ID | 无真实请求响应 | 未知 |
| 段落 ID、段落下标起点、字符偏移/引用范围 | 无官方评论锚点样本 | 未知；普通 `<p>` 顺序不是官方协议 |
| 文本修订后的锚点稳定性 | 未测试 | 不作稳定性保证 |
| `index/chapter_sort` | 观察于章节目录 | 不是段落序号，更不是段评游标 |
| `hasNavBar/full_screen` | 移动页 URL 展示参数 | 不是鉴权或评论分页字段 |

若产品使用本地段落索引、文本哈希或上下文匹配，只能称作本地锚点策略，不能宣称已兼容七猫官方段评锚定。

## 7. 继续调查需要的非敏感合法样本

优先提供**用户本人通过正常浏览器即可看到评论**的官方页面信息；无需提供账户凭据，也不要发送未经清理的完整 HAR。

1. **入口与环境**：官方书籍/章节 URL、书名和公开书籍 ID、操作时间、桌面或移动浏览器、是否必须登录（只需是/否）。如果只有 App 有该功能，请明确“仅 App 可见”，不要把 App 路由转换成 HTTP URL。
2. **最小界面证据**：书评列表、打开段落评论的入口，以及下一页/加载更多前后的截图。遮掉头像、昵称、用户 ID、通知等不必要个人信息；正文仅保留必要少量片段。
3. **仅相关请求的脱敏样本**：从用户本人正常访问的浏览器开发者工具中，导出评论首次加载、第二页/下一游标、段评打开时对应的请求方法、公开 URL 路径、非敏感参数名称和响应状态、响应结构。删除 Cookie、Set-Cookie、Authorization、token、签名值、设备标识、手机号及个人资料；敏感查询参数也应遮盖。标明哪些字段被替换，不要求提供可重放的凭据。
4. **结构和关联样本**：一两条获准分享的评论，保留字段名、数据类型、是否为空、评论/父评论/书籍/章节/段落之间的关联；公开性不明的 ID 可用一致假名替换。段评尽量包含同一章节两个不同段落的样本，说明序号是否包含标题/空段，以及引用文本如何关联。
5. **分页证据**：第一页和第二页各少量行、下一游标或结束标志、排序切换情况。没有这些就不确认分页正确性，不推测可无限遍历。
6. **许可边界**：说明样本来源和可供个人研究/导入的权限。能查看不自动等于可批量抓取、存储或再分发。优先提供官方文档、许可说明或本人获准导出的数据。

如果仅提供截图，可以确认界面存在，但不能确认 HTTP 协议。若样本表明请求必须登录/签名，只记录这一限制，不将其标为无鉴权公开接口，也不尝试绕过。满足正常访问和使用授权条件后，才对真实样本作字段映射及最小范围验证。

## 8. 证据完整性与操作限制

- 原始证据在本地，HTML 包含网页本来附带的正文；本次没有扩展到全书下载。对外分享应只提供必要节选并清理响应 Cookie，不能把原始证据目录直接视作可公开发布资产。
- `html-analysis.json` 覆盖三份首次 HTML，不包括后来重定向得到的 `mobile.html`；移动重定向以响应头为准。
- 本次网页请求正常使用 TLS；旧源码快照曾跳过 TLS 的事实单列于第 2 节，不混淆两次获取的可信度。若未来发生 CA 错误，应优先 browser；任何跳过 TLS 必须单独记录，不能隐瞒。
- 首次复合 shell 命令未被正确解析，曾误建空目录；已用 Python 清除并核对根目录恢复，随后以单独 curl 命令取得上述真实响应。误执行不计入成功请求。
- 本会话没有可调用的子代理工具，未声称独立多代理复核。没有执行 Flutter 测试或构建；此任务交付的是来源审计而非评论功能实现。
- 本次续作仅新增本报告；之前证据写入限于 `evidence/reviews/`。工作区并行开发变更不归入本报告，也未覆盖或回滚。

**下一步决策：保持“在线来源尚未确认，暂不支持在线获取”的明确状态；待用户提供第 7 节样本后再审计。不得用原生路由、评分或推荐语填补真实评论接口的证据缺口。**
