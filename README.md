# XHSDuoGlass 小红书玻璃开关

在 iPhone 上直接开关**小红书**的液态玻璃（Liquid Glass）配置。不注入、不重签小红书、不需要越狱 —— 改的是小红书「配置中心」的本地快照。

做法移植自 [QQ1828848182/WBDuoGlass](https://github.com/QQ1828848182/WBDuoGlass)（微博版）与 [PIE-xu/WCDuoGlass](https://github.com/PIE-xu/WCDuoGlass)（微信版），把目标换成小红书，并把 plist 读写换成了 JSON 快照 + MMKV 布局的存储。

| 项 | 微博（WBDuoGlass） | 小红书（本版） |
| --- | --- | --- |
| 目标 App | `com.sina.weibo` | `com.xingin.discover` |
| 配置存储 | `Library/Preferences/WBAB2*.plist` | `Documents/XYStorageCoreRoot/Infra/storage.infra.configCenter` |
| 数据源 | plist（Alchemy） | `Files/*.representation`（JSON 快照） |
| 主开关 | `p_current_liquidGlass_tab_enable` | `ios_liquid_glass_enable` |
| 开关数量 | 3 | 34 |

## 原理

小红书的液态玻璃由一组配置项控制，落盘在：

```
<容器>/Documents/XYStorageCoreRoot/Infra/storage.infra.configCenter/
    Files/storage.infra.configCenter.representation   ← JSON 快照（启动时读取）
    KVPairs/specialCharacter/<hash>                   ← MMKV 原始数据 + .crc
```

App 启动时把 `representation` 读进内存，**解析成功就直接采用**；只有解析失败才会从 MMKV 重建。
所以改这份 JSON 是有效的 —— 本工具正是这么做的：

1. 用 [worse_query](https://github.com/forcequitOS/worse_query) 申请沙盒扩展，拿到小红书容器的读写权限；
2. **文本级**替换/追加 34 个开关（不做 JSON 反序列化再序列化，避免重排和数字精度损失），改完再校验一遍必须是合法 JSON；
3. 写入前备份原文件（最多保留 10 份），写入后可给文件加 `UF_IMMUTABLE`，防止小红书启动后用服务端下发的配置覆盖回去。

## 34 个开关

主开关是 `ios_liquid_glass_enable`，其余是各页面/组件的细粒度适配：

```
ios_applet_liquid_glass_adapter            ios_live_liquid_glass_adapt_enable
ios_base_vc_liquid_glass_adapter_enable    ios_live_push_bottom_glass_duo
ios_bcim_duo_glass_enable                  ios_live_vod_slide_liquid_glass_opt
ios_board_profile_liquid_glass_adapter_0730 ios_message_box_comment_adapt_liquid_glass
ios_cmt_feedback_panel_duo_liquid_glass_enable
ios_comment_at_vc_adapt_liquid_glass       ios_note_duo_layout_v2_enable
ios_con_profile_private_notes_liquid_glass_adapter
ios_dots_liquid_glass_enabled              ios_note_duo_toolbar_background_layout_fix_enable
ios_follow_requests_adapt_liquid_glass     ios_note_duo_toolbar_share_capsule_enable
ios_hybrid_liquid_glass_adapt_enable       ios_note_liquid_glass_adapter_enable
ios_im_duo_glass_viewport_reentrancy_fix   ios_relation_following_batch_manage_adapt_liquid_glass
ios_im_duo_input_glass_enable              ios_relation_vc_adapt_liquid_glass
ios_interact_follow_adapt_liquid_glass     ios_social_liquid_glass_fix_create_group_uiswitch_size
ios_like_and_collect_adapt_liquid_glass    ios_social_liquid_glass_fix_transparent_keyboard
ios_live_enable_liquid_glass_opt           ios_tabbar_adapt_liquid_glass
                                           ios_vf_duo_glass_background_style_enable
                                           ios_vf_duo_glass_cancel_exit_fix_enable
                                           ios_xyqrcode_adapt_liquid_glass
```

其中两个 `*_disable_*` 键按「关闭」写入（`false`）。

## 兼容性

- **iOS 26+ 才可能有液态玻璃渲染**。小红书内部有 `__isPlatformVersionAtLeast(2, 26, 0, 0)` 的硬门槛，17.x 上开关写得进去，但调用链第一行就 return false，看不到效果。
- 支持 iOS 27.3 beta 1 及以下（worse_query 在 27.3 beta 2 被修补）。
- 需要能访问小红书容器，以 App 内诊断结果为准。
- 小红书版本：逆向基于 **9.58.1 (9581802)**。配置键名可能随版本变化，升级后可能失效。

## 构建

需要 Xcode 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)：

```sh
xcodegen generate
xcodebuild -project XHSDuoGlass.xcodeproj -scheme XHSDuoGlass \
  -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO
```

或在 GitHub Actions 里构建：推送到 `main` 会生成未签名与 ad-hoc 签名的 IPA。

## 使用

1. 安装 IPA（侧载/TrollStore），重签时保留 **App Groups**。
2. 打开 App → 自动定位小红书容器 → 看到「已连接」。
3. **彻底退出小红书**（上滑结束进程）。
4. 点「开启液态玻璃」。
5. 冷启动小红书查看效果。
6. 若无效：先看诊断日志（容器/目录/进程/锁），再确认设备是 iOS 26+。

## 与 RedGlassSwitch 的关系

本工程只做「配置层」开关，与社区的 RedGlassSwitch 思路一致（它额外写入了 MMKV 和 `ios_device_foldable_arr` 设备型号伪装）。
本工程**没有**做设备型号伪装 —— 那会改变 App 对机型的判断，副作用更大。如果你的设备上单开配置仍无效，可以再考虑。

## 鸣谢

- [QQ1828848182/WBDuoGlass](https://github.com/QQ1828848182/WBDuoGlass)：本工程的直接框架来源
- [PIE-xu/WCDuoGlass](https://github.com/PIE-xu/WCDuoGlass)：worse_query 整合与 MMKV 插入思路
- [forcequitOS / Taj C — worse_query](https://github.com/forcequitOS/worse_query)：沙盒逃逸（GPL-3.0）

## 免责声明

本项目仅供学习交流。修改前请备份数据，修改配置缓存可能导致 App 功能异常，使用者须自行承担风险。

## 许可证

GNU GPL v3（沿用上游）。
