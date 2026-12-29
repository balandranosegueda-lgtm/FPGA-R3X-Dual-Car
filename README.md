# FPGA R3X 双车循迹与通信 · 答辩交接

本交接以我方头车 V3 和车主确认用于最终联跑的从车 V9 为基线。两套工程均为 Cyclone IV E、EP4CE6F17C8、50 MHz、VHDL-1993。车主确认项目已完成。原始实车验收数值与运行影像尚未随工程取得，见[实测结果与局限](docs/11_实测结果与项目局限.md)。

| 角色 | Quartus 工程入口 | 顶层 | 配置证据 |
| --- | --- | --- | --- |
| 头车 V3 | [car.qpf](quartus/leader-v3/car.qpf) | [car_top.vhd](quartus/leader-v3/rtl/car_top.vhd) | JTAG SOF `0x002C427C`，EPCS16 JIC `0x1A7B8547`，CRC 成功 |
| 从车 V9 | [car.qpf](quartus/follower-v9/car.qpf) | [car_top.vhd](quartus/follower-v9/rtl/car_top.vhd) | JTAG SOF `0x002CFCE8`，最后一次可查成功为 2026-12-28 20:22。从车 V9 Flash 记录待补 |

## 答辩资料

1. [项目概述](docs/01_项目概述.md)
2. [硬件与接线](docs/02_硬件与接线.md)
3. [系统架构](docs/03_系统架构.md)
4. [代码模块详解](docs/04_代码模块详解.md)
5. [循迹与运动控制](docs/05_循迹与运动控制.md)
6. [状态机与路径规划](docs/06_状态机与路径规划.md)
7. [双车通信](docs/07_双车通信.md)
8. [超声波与避障](docs/08_超声波与避障.md)
9. [参数与公式](docs/09_参数与公式.md)
10. [开发过程与优化记录](docs/10_开发过程与优化记录.md)
11. [实测结果与项目局限](docs/11_实测结果与项目局限.md)

## 工程与证据

- `quartus/` 两套独立工程。每套含 QPF、QSF、SDC、参数包、RTL 与原测试台。基于 Quartus Prime Standard 18.1。头车有 20 个 RTL 文件，从车 19 个，另各有一份参数包。
- `firmware/` 与编程记录配套的头车 SOF/JIC、从车 SOF。归档编译输出请见原始镜像，重新编译生成的临时 `output_files/` 由 Git 忽略。
- [证据索引](evidence/README.md) 收录编译、时序、下载及仿真记录摘录，并登记验证范围和制品哈希。
- [附件索引](assets/README.md) 收录老师任务书共享副本、独立赛道图、参考手册和仿真图。
- [ChatGPT 教学入口](docs/12_教学与模拟答辩索引.md) 给出阅读次序、复用提示词和可追问的问题。

## 打开和复现

使用 Quartus Prime Standard 18.1 分别打开两份 `car.qpf`。`car.qsf` 确定依赖顺序、器件、引脚及 I/O 标准，`car.sdc` 确定时钟约束。仿真建议将工程复制到短英文路径，保持原布局。头车使用 ModelSim 10.5b，先把 `modelsim_ase/win32aloem` 加入 PATH，从任意目录调用头车 `sim/run.ps1`。从车原脚本及测试台保留用于追溯，现有测试台仍有早期接口和参数假设，运行结果见第 11 节。

答辩归档的完整 Git SHA 可用 `git rev-parse HEAD` 查询。共享时使用该提交的永久链接固定版本。
