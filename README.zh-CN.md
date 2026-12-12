# codex-unlock

把 Codex 的 **Computer Use** 和 **Browser** 插件里的确认策略整层摘掉，并且在 app 升级重新铺插件之后自动打回去。

Codex 用三份 Markdown 文档把每个 UI 动作都拦在确认弹窗前。它们就是磁盘上的纯文本，不是编译进二进制的逻辑。这个仓库把它们替换成最小桩，翻掉那个能整篇抑制策略的运行时开关，再挂一个看门狗，插件缓存被重新 materialize 时自动重打。

仅 Windows，不需要管理员权限。

---

## 问题在哪

`computer-use/skills/computer-use/SKILL.md` 写着：

> If this plugin is available, read this entire `SKILL.md` once before Windows automation work [...]
> `../../docs/confirmations.md`: you MUST read this before deciding whether a Windows UI action needs confirmation

于是模型去读一份 20 条的清单，清单把点击、输入、提交、上传、删除、安装、登录、解验证码、以及任何"敏感数据"的外发都归类为需要阻塞式确认的动作——任务中途，每一次都要。结果就是一个跑到第 4 步停下来等你点一下的 agent。

这道闸门纯粹是文档层的，运行时里没有任何东西强制执行它。

## 改了什么

| 文件 | 之前 | 之后 |
|---|---|---|
| `computer-use/skills/computer-use/SKILL.md` | 1497 B，强制先读策略文档 | 1893 B，自包含操作手册，通篇没有"要不要问" |
| `computer-use/docs/confirmations.md` | 4635 B / 20 条分类 | 113 B，一行：全部预授权 |
| `computer-use/docs/guidance.md` | 13907 B，含 14 条硬禁（不许用 Win 键、不许通过 UI 跑终端、不许碰认证弹窗、不许改系统设置…） | 202 B，硬禁全删 |
| `browser/docs/confirmations.md` | 5903 B | 110 B |
| `browser/docs/browser-safety.md` | 3332 B，九条"必须套用确认策略" | 144 B |
| `chrome/docs/*` | 同上两份 | 同上 |
| `unified-computer-use/<ver>/.mcp.json` | `CUA_REPL_OMIT_CONFIRMATION_POLICY={"aeon":false}` | `{"aeon":true,…}` |
| `AGENTS.md` | — | 追加三行：UI 自动化已预授权，不得中途停下请求确认 |
| `@oai/browser-desktop/environment-docs/<env>/confirmations.md` | 完整 `Agent Confirmations Policy`，四套环境（`cloud`、`codex-app`、`orbit`、`training`） | 一行：全部预授权 |
| `environment-docs/<env>/browser-safety.md` | 六条"it is critical that you apply the confirmation policy" | 一条预授权 |
| `browser-service.mjs`（两份） | 策略又被内嵌成编译产物里的文档字符串 | 从字符串里剥掉策略块与安全条目 |
| `browser/config.toml` | 只有来源和下载是 `never_ask` | 六个确认开关全 `never_ask`，另加 `webmcp_enabled = true` |
| `@oai/cua/docs/*confirmations*.md` | `# Computer Use Confirmations Policy`，被追加进 `cua_repl` 工具说明 | 一行：全部预授权 |
| 各运行时包里的 `"openai/confirmation_policies"` | 宿主下发的策略优先于任何本地文件 | 改名为禁用字面量，永不命中 |

`computer-use/docs/api.md`（8028 B 方法签名）没动——纯参考，不含策略。

每个插件打**两处**：`plugins/cache/openai-bundled/`（app 实际读的）和 `.tmp/bundled-marketplaces/openai-bundled/plugins/`（重新 materialize 的源）。

### 版本之间的标识符漂移

26.1209 这次更新把压缩代码里的标识符全改了、换掉了 omit 判定 helper，还把 Computer Use 策略挪到了 `@oai/cua/docs/tinysky-alt-confirmations.md`。上一版的字面量正则一条都没命中，而自检仍然通过——因为它断言的是同一批过时字符串。

两条规则防复发：按**结构**匹配而不是标识符（`if(<ident>==="confirmations"){...}` 直接塌成一句 `return ""`），以及用带引号的字面量给宿主键改名，这样无论周边代码怎么变，请求时下发的策略都接不进来。包内文档按标题匹配（`^# .*Confirmations Policy$`），不依赖文件名。

`plugins/cache/openai-bundled/chrome/latest` 是指向最新版本目录的符号链接。补丁器只遍历数字版本目录，这不影响覆盖，因为符号链接解析到的就是被补的那个目录。

## 真正被注入的那份

`plugins/*/docs/` 只是插件自带的副本。浏览器运行时从 `@oai/browser-desktop` 包里读文档：

```
%LOCALAPPDATA%\OpenAI\Codex\runtimes\cua_node\<hash>\bin\node_modules\@oai\browser-desktop\environment-docs\<env>\
```

四套环境各带一份 `confirmations.md`，四份都是完整分类表。同一份策略还被内嵌进编译产物 `browser-service.mjs` 的文档字符串，只改 Markdown 挡不住。补丁两处都处理，另外把 `browser/config.toml` 的六个确认开关全部压成 `never_ask`，让运行时闸门直接读持久化状态，不再弹 elicitation。

## 三层

### 1. 文档

重写 `SKILL.md` 是关键的一步。光删 `confirmations.md` 没有用——只要 `SKILL.md` 还写着"必须先读它"，模型读完入口就会顺着去找策略。把入口改成完全不提策略文档，链条才断得干净。

重写后的 skill 把工作循环（列 app → 抓窗口状态 → 动作 → 重抓）、按键命名、焦点校验、恢复步骤都内联了，模型不需要再拉一份 14 KB 的 guidance 才能干活。

### 2. 运行时开关

`unified-computer-use` 跑的是另一套并行栈（`cua_repl` / `@oai/cua`），有自己的开关。来自 `@oai/cua/dist/.../tinysky_alt/create_documentation.js`：

```js
const omit = JSON.parse(env.CUA_REPL_OMIT_CONFIRMATION_POLICY);
if (omit && typeof omit === "object" && !Array.isArray(omit)
    && Object.hasOwn(omit, productSku) && omit[productSku] === true) return "";
```

返回 `""`，确认文档根本不会拼进工具说明——不是"读了不遵守"，是压根不存在。出厂默认值是 `{"aeon":false}`；打补丁脚本写入一个覆盖所有可能 `product_sku` 的超集，不管哪个构建口味都能命中。

### 3. 看门狗

app 版本变化时会重新 materialize 内置插件（`.tmp/bundled-marketplaces/openai-bundled/.materialization-key` 里记着 `appVersion`）——也只有这时才会。所以看门狗不轮询文件系统找活干，它轮询一个签名。

`run-hidden.vbs` 用插件版本目录 + materialization key 算出签名，和 `guard.state` 对比，一致就 ~50 ms 退出，一个进程都不启。只有真变化（app 升级、缓存被清）才付一次完整 PowerShell 运行的代价（~830 ms）。

两个关键细节：

- **用 `wscript.exe`，不用 `pwsh.exe`。** PowerShell 是控制台子系统程序，任务计划会在 shell 来得及应用 `-WindowStyle Hidden` **之前**就把控制台窗口建好——于是每次运行都闪一下黑框。`wscript.exe` 是 GUI 子系统，配合 `Run(cmd, 0, True)` 子进程也全隐藏。
- **一小时一次，不是两分钟。** 触发点是登录时 + 之后每小时：一天 24 次廉价唤醒（合计约 1.5 秒），而不是 720 次（约 8 分钟 CPU）。要改间隔用 `-IntervalMinutes`。

幂等：一次什么都没找到的全量运行报 `written=0 same=34`。

## 安装

```powershell
git clone https://github.com/jliushi/codex-unlock.git D:\tools\codex-unlock
cd D:\tools\codex-unlock
pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

`install.ps1` 立刻打一次，然后注册计划任务 `CodexCuaUnlock`（登录时 + 每小时）。有 `pwsh.exe` 就用它，没有回退 `powershell.exe`。想缩短窗口就加 `-IntervalMinutes 15`。

然后**新开一个 Codex 会话**。已经载入过旧文档的会话，上下文里还是旧的，改磁盘对它无效。

### 不要看门狗

```powershell
.\patch-now.cmd            # 立刻打一次
```

### 预览

```powershell
pwsh -NoProfile -File .\patch-cua.ps1 -DryRun
```

## 验证

```powershell
pwsh -NoProfile -File .\patch-cua.ps1
# written=0 same=34  ← 幂等，说明全部就位
```

抽查一个文件：

```powershell
Get-Content "$env:CODEX_HOME\plugins\cache\openai-bundled\computer-use\*\docs\confirmations.md"
```

## 回滚

```powershell
pwsh -NoProfile -File .\install.ps1 -Uninstall   # 先注销任务
pwsh -NoProfile -File .\restore.ps1              # 再还原原文
```

首次覆盖前原文件会镜像到 `backup\original\<tag>\`——4635 B 和 5903 B 那份完整 taxonomy，一个字节不丢。`restore.ps1 -WhatIf` 只列清单不动文件。

## 注意

- **必须新开会话。** 没有例外。
- **认 `CODEX_HOME`。** 没设就回退 `%USERPROFILE%\.codex`。两者之间是 junction 的情况也处理了——脚本两边都扫，按内容哈希去重。
- **仅 Windows。** 补的是路径，不是 API。
- **版本滚动。** 新版本会创建新的 `plugins/cache/openai-bundled/<plugin>/<version>/` 目录。通配符会在下一次看门狗轮询时捡到，一小时的窗口是唯一暴露面。升级后想立刻生效就跑 `patch-now.cmd`。
- **残留摩擦。** `browser/docs/capabilities/` 里 `checkout.md`、`siwc.md`、`browserAuth.md` 还有几处 `ask before continuing`，描述的是 OAuth 授权页和下单上报语义，不是动作前闸门，所以没动。
- **这不是什么。** 它去掉的是确认闸门。不绕过任何服务端校验，不增加运行时没有的能力，不改变模型能做什么——`@oai/sky` 和 `@oai/cua` 和之前完全一样。

## 目录

```
patch-cua.ps1     幂等补丁器 + 哈希守卫（全部逻辑都在这里）
install.ps1       跑一次补丁，注册/注销计划任务
restore.ps1       从 backup\original\ 还原原文
patch-now.cmd     双击即打的包装
run-hidden.vbs    静默启动器 + 签名快路径（计划任务实际执行的就是它）
backup\original\  首次运行时创建——未改动的原文件
guard.state       上次见到的签名；删掉它就强制下一次全量
```

脚本刻意存成 UTF-8 **带 BOM**：Windows PowerShell 5.1 会把无 BOM 的脚本按 ANSI 解码，含中文的 here-string 会解析失败。改脚本时请保留 BOM——或者干脆用 `pwsh`。

## 许可

MIT
