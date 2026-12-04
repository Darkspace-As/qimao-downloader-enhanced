# RC22 验收记录

用户日志末尾：task.route rc21 download selectedBudget=1000 mode=continuous；后台正文传输完成1493646字节。无异常事件及 continuous.start。无法确认具体异常。检查下载后处理，修正 SQLite PRAGMA busy_timeout 返回结果行时使用 execute 的潜在移动端问题，改为 rawQuery；记录结构化阶段和异常类型，不记录正文、凭据或原始异常中的敏感字段；工作区清理不掩盖原始错误。

UI：全局渐变、透明卡片、模糊导航，420ms 页面转场、380ms tab切换，保留原生减弱动态效果判断。设置整合；番茄批量最多30本，授权自有服务每本最多60章。自定义颜色和应用内照片本地存储；iOS 仅切换打包预置图标。未进行真机视觉或签名测试。

测试门禁：沿用 RC21、215章连续任务及4档容量测试，新增设置导航测试、iOS Info.plist 预置图标验证。以 CI / Build / Release 实际运行结果为准。
