# 跟唱：YouTube Music 歌词，显示在 CarPlay 上

一个自用的 iPhone App：在里面登录 YouTube Music 放歌，锁屏和 CarPlay 上同步显示歌词，车上还能切歌、选歌。

- iOS 26 以上，用自己的 Apple ID 装到自己的手机上（免费账号 7 天过期，要重装）
- 后台放歌需要 YouTube Premium
- 非官方个人项目，与 Google、YouTube、Apple、LRCLIB、酷狗无关；歌词版权归权利人所有

## 界面
- 上面是 YouTube Music 页面，下面一条是正在唱的歌词；点歌词打开全屏歌词，横屏时左右分栏
- 齿轮里是设置：怎么放到车上、选歌组件里的歌、歌词准时换行、页面版本、诊断记录
- 从屏幕左边缘右滑返回上一页

## 组件（CarPlay 用小号，车上最多放几个看车型）
| 组件 | 功能 |
|---|---|
| 歌词 | 正在唱的一句和下一句 |
| 播放控制 | 歌名，上一首、播放/暂停、下一首 |
| 选歌 | 固定的歌单和最近听的歌，点一下就放；在设置 →「选歌组件里的歌」里固定 |

按钮要触屏的车机才能点，而且手机上的 App 得开着；没开时组件会提示先打开 App。在手机上选车上显示哪些：设置 → 通用 → CarPlay → 你的车 → 小组件。
这不是 CarPlay App：那种要先向苹果申请权限，而且音频类不允许显示歌词。

## 准备（只做一次）
1. 从 Mac App Store 安装 Xcode 26 以上，打开一次，同意条款，勾选 iOS 组件。
2. Xcode → Settings → Accounts，登录你的 Apple ID。免费账号就行，装好后 7 天过期，要重装。
3. iPhone（iOS 26 以上）用线连到这台 Mac，点「信任」。
4. iPhone 设置 → 隐私与安全性 → 开发者模式 → 打开，重启手机。
5. 在项目文件夹新建 `Local.xcconfig`，写上你自己的值（这个文件不会上传）：
   ```
   APP_ID = com.你的名字.lyricsprobe
   DEVELOPMENT_TEAM = 你的 Team ID
   PREMIUM = YES
   ```
   Team ID 是 10 位字母数字，在 Xcode 登录后可以从 Signing & Capabilities 里看到。账号有 YouTube Premium 才写 `PREMIUM = YES`，没有就去掉这一行。

## 安装
打开 `LyricsProbe.xcodeproj`，顶部选中你的 iPhone，点 ▶ 运行。别在 Xcode 里改选 Team，否则它会写进工程文件。
工程关掉了调试器：带着调试器时 iOS 不会挂起 App，后台测试会假通过。
第一次打开如果提示不受信任：设置 → 通用 → VPN 与设备管理 → 信任你的 Apple ID。

## 测试（人在室内或停车时做）
1. **登录**：在 App 里点 Sign in 登录 Google。被拦的话，截图留着。
2. **播放**：放一首有歌词的歌，看下面的歌词跟不跟得上，再点开全屏歌词。默认用桌面版页面，手机版页面放不出歌。
3. **后台**：歌放着时锁屏，听到下一首自己接上，看锁屏上的歌词动不动。
4. **CarPlay**：前三步都过了再试。停车连上 CarPlay，看歌词卡片和组件会不会换句，按钮有没有反应。
5. 设置 →「发送诊断记录」。里面有歌名、后台播放的结果和打开过的网站域名，没有账号信息。

## 锁屏播放
iPhone 上的 YouTube 网页一进后台就会清空播放器，会员也一样；iOS 还会暂停带画面的视频。`Core/probe.js` 只在账号有 Premium 音质（格式 141 或 774）时处理这两点，不是会员就保持原样。`Local.xcconfig` 里写了 `PREMIUM = YES` 就一打开直接按会员处理；没写的话，至少要放过一首带这种音质的歌才认得出来。车或耳机断开造成的暂停不会续播，正在加载的下一首也会停住，等你再点播放。YouTube 改网页后可能失效。

远程试脚本（Debug 版）：把脚本拷到 App 的 `Documents/probe.js`，启动时加 `-devScript YES`，可再加 `-startURL https://music.youtube.com/watch?v=…` 直接放歌，加 `-showLyrics YES` 会在 12 秒后打开全屏歌词。

## 歌词显示在哪
- **组件**：App 把歌词时间表写进 App Group，每换一句就让 iOS 重排一次。实测 CarPlay 不会自己按几秒一条的时间表换句，苹果建议的间隔是 5 分钟左右。App 在前台、放音频或用定位时，重排不占每天的次数。
- **实时活动**：逐句更新。只靠后台音频时 iOS 会压慢或丢掉更新，所以放歌时开低精度定位（设置里的「歌词准时换行」可关），位置不保存也不发送。
- **退出时**：划掉 App 会清掉卡片和组件里的歌词；暂停 10 分钟，或没有定位权限又快被系统挂起时，也会收起卡片。收起后点组件上的按钮继续放歌，卡片会重新出现；用方向盘或锁屏按钮继续时，要打开 App 才会回来。
- 诊断记录里的「卡片」和「组件」两行写着 iOS 实际收下了多少次更新、最慢几秒。

## 自动放下一首
歌一停，iOS 在后台会收回声音输出，下一首就放不出来（按 WebKit 源码和手机记录推断）。`probe.js` 在每首歌最后 3 秒开始放一段静音，接到下一首出声为止；锁屏后用方向盘或锁屏按钮切歌时也一样。7 秒后还没接上，就由 App 代点一次播放或下一首；没网时在后台每 15 秒再试，最多等 3 分钟。自己按了暂停就不再代点。后台时只对 Premium 账号这样做。

## 文件
- `Core/` 读播放进度、找歌词、记录后台播放的结果，以及注入网页的脚本；`App/` iPhone 界面；`Widget/` 组件和实时活动；`Shared/` 两边共用
- `project.yml` 是工程配置，改完用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 重新生成 `LyricsProbe.xcodeproj` 和 `Generated/`，三样一起提交
- 歌词先查 lrclib.net，没有的中文歌再查酷狗音乐（非公开接口，哪天可能失效）。歌名对得上、时长相差 5 秒以内才用，酷狗还要歌手对得上；请求失败会自动重试。只发送歌名和歌手

桌面版页面是给鼠标做的：手指点一行歌，iOS 先当成鼠标悬停，页面冒出按钮，这一下点击就没了。`WebPlayer.swift` 关掉了 WebKit 的这条规则（没有公开接口），`controls.js` 让整行都能点，并固定显示行尾的菜单按钮。

不用手机也能跑的检查：
```
swiftc -swift-version 5 -o /tmp/checks Core/*.swift Shared/LyricSchedule.swift Shared/PickList.swift checks/main.swift && /tmp/checks
```
在 Mac 上跑真实网页（歌曲网址、秒数、截图位置）：
```
swiftc -swift-version 5 -o /tmp/macprobe Core/*.swift Shared/LyricSchedule.swift Shared/PickList.swift mac-probe/main.swift && /tmp/macprobe "$PWD" 'https://music.youtube.com/watch?v=…' 40 /tmp/shot.png desktop
```
