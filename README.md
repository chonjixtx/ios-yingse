# BallKeyMapper —— iOS 15-16 RootHide 键鼠映射插件

目标游戏：球球大作战（`com.juzi.balls`）
功能：键盘按键 / 鼠标按键 → 屏幕指定坐标的单击、长按、连招宏；游戏内悬浮编辑器可视化设置。

---

## 一、编译

iOS tweak **不能在本机 Windows 直接编译**，但可以用下面两条路之一。

### 方式 A：GitHub Actions 云编译（无需 Mac，推荐）

仓库已内置 `.github/workflows/build.yml`，云端会自动装好 roothide 版 Theos + iOS SDK 并打包。

步骤：
1. 在 GitHub 新建一个仓库（ public / private 都行），把整个 `BallKeyMapper` 目录传上去（`.github` 目录也要一起传，注意用能带隐藏目录的方式，比如 `git` 或网页拖拽整个文件夹）。
2. 打开仓库 → **Actions** 标签 → 左侧点 **Build BallKeyMapper (RootHide)** → 右侧 **Run workflow** → 再点一次绿色按钮。
3. 等 2~5 分钟，跑完后点进这次运行，页面底部 **Artifacts** 里下载 `BallKeyMapper-roothide-deb`，解压得到 `.deb`。

也可以不手动点：推送代码到 `main`/`master` 会自动触发一次构建。

> 若提示 Actions 未启用：仓库 **Settings → Actions → General → Allow all actions** 打开即可。
> 免费账号的 macOS runner 有月度额度，个人偶尔编译完全够用。

### 方式 B：本地 Mac 编译

#### 1. 安装 RootHide 版 Theos（首次）

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/roothide/theos/master/bin/install-theos)"
```

装完确认 `~/theos` 存在，并且里面带 `sdks/iPhoneOS*.sdk`。若没 SDK，把 iOS 15~16 的 SDK 放进 `~/theos/sdks/`。

#### 2. 一键构建

```bash
cd BallKeyMapper
bash build.sh
```

等价于：

```bash
export THEOS=~/theos
export LC_ALL=C
make clean
make package THEOS_PACKAGE_SCHEME=roothide
```

产物在 `packages/com.ballkeymapper.tweak.roothide_0.1_iphoneos-arm64e.deb`。

#### 3. 关键打包参数（已写死在 Makefile，不要改错）

| 项 | 值 | 原因 |
|---|---|---|
| scheme | `roothide` | RootHide 必须原生构建，不能拿 rootless 包转换 |
| Architecture | `iphoneos-arm64e` | control 里已设置 |
| 安装路径前缀 | 空（`/Library/...`） | RootHide 由 jbroot 翻译，不是 `/var/jb` |
| rpath | 两条 `@loader_path/.jbroot/...` | 缺了会启动即崩（pc=0） |
| CydiaSubstrate | 弱链接 + `%ctor` 判空 | 防止强链接失败跳 NULL |

构建后自检（可选但建议）：

```bash
dpkg-deb -I packages/*.deb                 # 看 Package/Architecture
lipo -archs .theos/obj/debug/BallKeyMapper.dylib   # 应含 arm64e
otool -l .theos/obj/debug/BallKeyMapper.dylib | grep -c LC_RPATH   # >= 2
```

---

## 二、安装与使用

1. 用 Sileo 安装打出来的 deb，或 `dpkg -i` 后 `uicache`（RootHide 环境按你惯用方式）。
2. 重启球球大作战。屏幕右侧偏上会出现半透明 **BKM** 悬浮球（可拖动）。
3. 点悬浮球展开面板：
   - **＋添加**：新增一条映射。填键码、标签、动作类型（`0`=单击 / `1`=长按 / `2`=连招）。也可先点「捕获按键」再按一下键盘，自动填入键码。
   - **取坐标**：点它，然后**点游戏画面上要点击的位置**，当前选中映射的坐标会被记录。
   - **恢复默认**：还原内置键位。
   - **删除**：在列表行左滑删除。
4. 配置保存在 `游戏沙盒/Documents/BallKeyMapper.plist`，跟随 App 走，不依赖越狱路径。

### 默认键位（仅起点，务必自己校准坐标）

| 输入 | 动作 | 说明 |
|---|---|---|
| W / A / S / D | 长按（hold） | 默认指向摇杆上下左右四个方向点，按住=持续移动 |
| J | 单击（tap） | 吐球 / 分裂按钮 |
| K | 长按（hold） | 按住某点 |
| 空格 | 连招（macro） | 三连点，每点间隔 90ms |
| 鼠标左键 | 单击（tap） | |
| 鼠标右键 | 长按（hold） | 按住不放 |

> 默认坐标是示例值（摇杆约 `0.18, 0.78`，按钮区约 `0.78, 0.74`），**必须用「取坐标」按你自己的分辨率和横竖屏重新设置**。

---

## 三、已知限制（先读，避免误判为“不工作”）

1. **鼠标**：iOS/iPadOS 只在**带指针支持的外设 + iPadOS 13.4+** 上把鼠标按键上报为 indirect pointer touch；**iPhone 上大多数蓝牙/有线鼠标没有原生指针事件**，此时鼠标映射不会触发。可改用键盘映射，或在 iPad 上使用。插件已按 `buttonMask & 2` 区分左右键，个别鼠标上报值不同需自行调整。
2. **键盘**：走 `UIEventTypePresses`，兼容蓝牙/USB 键盘。键码是 **HID usage**（如 A=4、J=13、空格=44），面板里的「捕获按键」会自动读，不用手背。
3. **触控注入**：默认走 `_enqueueHIDEvent:` 投递到游戏进程。若你的游戏（Unity 某些版本）只读原始 IOHIDEvent 而不吃 UIKit 事件，会出现“有反应但游戏不动”。此时打开 `Sources/BKMTouchInjector.m` 顶部的 `gUseSystemDispatch = YES` 重新编译（注意可能与 enqueue 叠加成双击，需实测二选一）。
4. **坐标是归一化 0~1**，基于 keyWindow 尺寸；横竖屏切换后需重新取点。
5. **不在 SpringBoard 注入**，filter 只命中 `com.juzi.balls`，不会影响其他 App。

---

## 四、故障排查

| 症状 | 原因 / 处理 |
|---|---|
| 装上后游戏闪退、`pc=0` | Roohide 缺 rpath；确认 Makefile 两条 rpath 在，且是 `make package THEOS_PACKAGE_SCHEME=roothide` 编的 |
| 完全没反应 | 看 `%ctor` 的 bundle id 是否匹配；确认 deb 里 filter plist 的 `Bundles` 是 `com.juzi.balls` |
| 有悬浮球但按键不触发 | 先用面板「捕获按键」确认键码；再确认动作类型和坐标已取 |
| 点击落到错误位置 | 重新「取坐标」；注意横竖屏 |
| 一次按键触发两次 | 关掉 `gUseSystemDispatch` |
| 按键一直按住不放 | App 切后台会自动释放；若前台卡住，重启游戏 |

---

## 五、文件结构

```
BallKeyMapper/
├── Makefile                # roothide scheme / arm64e / rpath
├── control                 # 包信息，Architecture: iphoneos-arm64e
├── BallKeyMapper.plist     # 注入过滤：com.juzi.balls
├── build.sh                # 一键构建
├── Tweak.xm                # 入口：hook sendEvent + 生命周期
└── Sources/
    ├── BKMConfig.{h,m}     # 配置模型、默认键位、沙盒持久化
    ├── BKMTouchInjector.{h,m} # IOHIDEvent 触控注入（多点/抬起）
    ├── BKMInputTap.{h,m}   # 键盘/鼠标拦截、动作与连招执行
    └── BKMOverlay.{h,m}    # 悬浮球 + 配置面板 + 取坐标
```
