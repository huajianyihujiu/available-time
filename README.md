# 余时

余时是 macOS 14 及以上版本的菜单栏应用。电池显示距入睡或下次起床的剩余时间。点击电池查看半小时方格，进入设置可调整作息、顶部进度线和提醒。

全屏提醒出现时，按键或点击可将它关闭，操作会继续传给当前应用。可以从设置里预览效果。

从源码构建并打开应用需要 Xcode Command Line Tools。

```sh
./script/build_and_run.sh --build
open dist/余时.app
```
