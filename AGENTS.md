# 余时协作规则

用户于 2026-12-12 指定，余时后续改动验证通过后，自动提交并推送到 GitHub 私有仓库 `huajianyihujiu/available-time` 的 `main`。用户另有要求时遵从当次指示。

- 只提交本次任务相关文件。保留其他改动，排除应用包、构建目录、运行证据、个人设置和凭据。只读任务不提交。
- 按变更范围验证。原生检查入口为 `./script/test.sh` 和 `./script/test.sh --ui`，仅构建用 `./script/build_and_run.sh --build`。
- 推送前核对远端分支。只做快进更新，不强推。遇到并发提交先重新核对和整合，冲突无法安全解决时说明阻塞。
- 推送后回读远端 `main`，核对本地与远端提交及文件树。GitHub 插件操作见 [维护入口](MAINTENANCE.md#github-私有源码仓库)。
