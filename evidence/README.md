# 证据索引

日志节选保留原消息号、时间、校验值和结论，编程器日志省略设备环境信息，绝对宿主路径作了去标识化。Quartus 硬件校验值与 [SHA-256 文件清单](../firmware/SHA256SUMS) 使用不同算法。

| 来源 | 归档位置 |
| --- | --- |
| V3 原编译、FIT/STA、JTAG 与 EPCS16 写入 | [quartus](leader-v3/quartus.txt) · [fit_sta](leader-v3/fit_sta.txt) · [programmer](leader-v3/programmer.txt) |
| V9 原编译、FIT/STA、JTAG | [quartus](follower-v9/quartus.txt) · [fit_sta](follower-v9/fit_sta.txt) · [programmer](follower-v9/programmer.txt) |
| 两套归档源码独立重编译 | [V3](leader-v3/archive-rebuild.txt) · [V9](follower-v9/archive-rebuild.txt) |
| ModelSim V3 复跑 | [UART](leader-v3/tb_uart.txt) · [路线](leader-v3/tb_leader.txt) · [顶层](leader-v3/tb_panel.txt) · [UART VCD](leader-v3/uart.vcd) |
| V9 原测试复跑 | [路线测试结果](follower-v9/original-solo-test.txt) · [面板测试编译失败](follower-v9/original-panel-tests.txt) · [障碍独立测试结果](follower-v9/original-obstacle-test.txt) |
| 历史配置 | [从车 V4 Flash](history/follower-v4-flash.txt) · [从车 V8 JTAG](history/follower-v8-jtag.txt) |
| 本机开发、现象与版本口径 | [开发过程](../docs/10_开发过程与优化记录.md) · [测试结果](../docs/11_实测结果与项目局限.md) |

归档未保存 ModelSim `work`/WLF 或 Quartus 编译缓存。UART SVG 读取同目录 `uart.vcd` 的跳变值绘制。
