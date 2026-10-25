# 早期 Swift 草稿

本目录保留最初的 Swift 实现和当时的排查入口，仅用于历史回查，不参与当前正式构建。

在开发机的 Swift 6.0.3 与 Command Line Tools 环境中，曾遇到 PackageDescription 符号不一致、SwiftBridging 重复模块及 SDK/编译器不匹配；这不是对所有 Swift 环境的结论。随后正式实现迁至仓库根目录的 `SourcesNative/`，使用 Objective-C、AppKit 和系统 clang。

当前功能、修复和视觉迭代以正式源码为准；不要把本目录视作功能等价的替代版本。构建请使用根目录 `script/build_and_run.sh`，详细记录见根目录 `MAINTENANCE.md`。
