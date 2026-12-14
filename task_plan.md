# 任务计划

> 本文件在所有分支间同步（见 CLAUDE.md）。当前任务在上面，已结束或暂停的任务放在下面的「历史任务」。

## 当前任务：HuBERT(RVC) 实时处理部分详细解读（gui_v1.py 为主，2026-12-14 起，分支 VC-1-J）

### 目标
解读 gui_v1.py 实时变声中包含 SensorHubert 的处理流程、HuBERT 推理开销和分块机制，用实测数据验证，最后整理成日文文档 docs/jp/realtime_hubert_ja.md。

### 当前阶段
阶段 1（1-1 已完成，下一步 1-2）

### 阶段 0：准备
- [x] 0-1 确定范围：gui_v1.py → infer/lib/rtrvc.py → rvc_hubert_loader.py 这条路径
- [x] 0-2 确定交付物：docs/jp/realtime_hubert_ja.md（日文）
- [x] 0-3 `[sensor]` print：已由用户提交为 f17b3c8（origin/VC-1-J），本地未提交的同类改动已丢弃
- **状态：** complete

### 阶段 1：整体流程（从启动到每一块音频）
- [x] 1-1 画出调用链：`start_vc` 按钮 → `start_vc()` → `RVC.__init__` → 音频流 → `audio_callback` → `rvc.infer()`（gui_v1.py:707-720, 908）
- [ ] 1-2 `RVC.__init__` 的初始化和 `last_rvc` 复用（HuBERT 只在第一次加载，合成器只在 pth 变化时重载，RMVPE/FCPE 沿用）
- [ ] 1-3 GUI 改参数时的热更新（gui_v1.py:620-631：key、formant、index_rate 等）
- **状态：** in_progress

### 阶段 2：HuBERT 特征提取（本次改动的重点）
- [ ] 2-1 逐行读 `infer()` 里的 HuBERT 部分（rtrvc.py:345〜）
  - 输入张量的形状和 dtype，`padding_mask` 的作用
  - 使用的层：v2 取第 12 层，v1 取第 9 层再过 `final_proj`
  - 特征帧率：50fps → `interpolate` 放大到 100fps，和 F0 对齐
- [ ] 2-2 确认 `RVCHubert.extract_features()` 和 fairseq 版本用法是否等价（返回值、`output_layer` 编号方式、`normalize_input`）
- [ ] 2-3 index 检索（faiss）：k=8 近邻加权平均，再按 `index_rate` 和原始特征混合
- [ ] 2-4 F0 和 HuBERT 特征的对应：`cache_pitch` / `cache_pitchf` 的更新方式
- [ ] 2-5 HuBERT 的模型结构和计算开销
  - CNN 特征提取（7 层，总步长 320）+ 12 层 Transformer
  - 双向注意力，不能增量计算或缓存，每一块都重新计算整个窗口
  - 计算量：注意力 O(T²)，CNN 和 FFN O(T)
  - 块的右边缘缺少未来上下文，会影响特征质量
- **状态：** pending

### 阶段 3：实测验证（用数据确认阶段 2 的理解）
- [ ] 3-1 运行 gui_v1.py，确认有 `[sensor]` 日志、转换后声音正常
- [ ] 3-2 在 `infer()` 临时打印每一块的长度（输入长度、HuBERT 输出帧数、插值后帧数、F0 长度）
- [ ] 3-3 分别计时每一块的 HuBERT / index / F0 / 合成，找出瓶颈
- [ ] 3-4 离线对比原版 hubert_base.pt 和 SensorHubert（特征形状、数值分布、耗时）
- [ ] 3-5 细测 HuBERT 推理时间
  - extra_time 分几档，看耗时是线性增长还是接近平方增长
  - 分开测 CNN 特征提取 / 各 Transformer 层 / 注意力部分
  - 比较 fp16 与 fp32、不同设备（CUDA / MPS / CPU）、注意力实现（eager / sdpa）
  - 算出相对块长的比例（RTF），找到能实时跑的极限
- [ ] 3-6 确认块右边缘特征变差（整段一次输入 vs 分块输入，比较末尾几帧的差）
- 注：3-2 的输入长度由阶段 4 的帧长决定。这里只记录数值，原因在阶段 4 解释。
- **状态：** pending

### 阶段 4：音频分块和缓冲（gui_v1.py 的 `audio_callback`）
- [ ] 4-1 整理各帧长（`block_frame`、`extra_frame`、`crossfade_frame`、`sola_buffer_frame`、`sola_search_frame`）及 16k 下的值，并和 3-2 实测值对照。`extra_frame` 结合 3-5 的结果，按「上下文长度（质量）和 HuBERT 耗时（延迟）的权衡」来解释
- [ ] 4-2 输入缓冲 `input_wav` 的滑动方式和重采样到 16k
- [ ] 4-3 `skip_head` / `return_length` 的意义（把前文一起送进推理、最后只取尾部的原因）
- [ ] 4-4 SOLA 交叉淡化（最佳对齐位置的搜索、fade in/out）
- [ ] 4-5 计算端到端延迟（block + extra + crossfade + 3-3 的推理时间）
- **状态：** pending

### 阶段 5：精度、设备、已知问题
- [ ] 5-1 设备对照表（`half()` 的条件，rtrvc.py 比较 device 时不加 `str()` 的影响）
- [ ] 5-2 dtype 问题：`is_half=True` 且 `normalize_input=True` 时，fp32 输入是否会进入 fp16 模型
- [ ] 5-3 v1 模型问题：RVCHubert 没有 `final_proj`，判断是否需要支持 v1
- **状态：** pending

### 阶段 6：整理成文档
- [ ] 6-1 写文档（流程图、HuBERT 输入输出、HuBERT 计算开销、实测数据、帧长计算表、改动点、已知问题）
- [ ] 6-2 删除调试代码后提交、推送
- [ ] （可选）附录：API 版的差异（tools/rvc_for_realtime.py 没有 formant；api_231006.py 的 `infer()` 参数对不上）
- **状态：** pending

### 关键问题
1. SensorHubert 的推理时间占块长的多少（RTF）？
2. 窗口只有几秒（T 约 100〜200 帧）时，瓶颈是注意力还是 CNN/FFN？
3. 块右边缘的特征变差，在转换结果里能不能听出来？
4. 是否需要支持 v1 模型？

### 已做决策
| 决策 | 理由 |
|------|------|
| 只看 gui_v1.py 这条路径，API 版作为附录 | 用户指定 |
| 顺序为 HuBERT → 实测 → 分块缓冲 | 用户指定，先用数据确认 HuBERT 的理解 |
| 加入 HuBERT 推理开销（双向注意力）：2-5 / 3-5 / 3-6 | 用户指出它对实时速度影响很大 |
| 交付文档用日文 | 和已有的 docs/jp 一致；规划文件按 CLAUDE.md 用中文 |
| 规划文件同步到所有分支 | 用户要求（2026-12-14），见 CLAUDE.md |

### 遇到的错误
| 错误 | 尝试次数 | 解决方案 |
|------|---------|---------|
| 一开始没找到 VC-1-K 上已有的规划文件，在 VC-1-J 新建了一份 | 1 | 改为以 VC-1-K 的最新版为基础合并 |

---

## 历史任务：RVC 日语变声（kushinada hubert）适配（2026-10-01〜，分支 VC-1-K）

> 已不再推进（之后改用 SensorHubert，见 VC-1 / VC-1-J）。以下内容按原样保留。

### 目标
基于 RVC WebUI，将特征提取模型切换为日语 hubert（kushinada）权重，并完成训练、推理、实时变声链路的端到端验证。

> 待确认：以上目标由 git 历史（分支 VC-1-K、最新提交“切换到 kushinada 日语 hubert 权重路径”）推断，请用户核对并修正。

### 当前阶段
阶段 1

### 阶段

#### 阶段 1：需求与现状梳理
- [x] 确认当前分支（VC-1-K）及最近提交
- [ ] 与用户确认最终目标与验收标准
- [ ] 梳理 hubert 权重的所有加载点（rtrvc.py、extract_feature_print.py、vc/utils.py、rvc_for_realtime.py）
- [ ] 将发现记录到 findings.md
- **状态：** in_progress

#### 阶段 2：方案与结构
- [ ] 确定 kushinada 权重的存放路径与获取方式
- [ ] 确认权重格式与 fairseq 加载方式是否兼容
- [ ] 记录决策及理由
- **状态：** pending

#### 阶段 3：实现
- [ ] 完成各加载点的权重路径切换
- [ ] 检查特征提取（v1 为 256 维 / v2 为 768 维）是否匹配
- [ ] 增量测试
- **状态：** pending

#### 阶段 4：测试与验证
- [ ] 特征提取脚本能正常运行
- [ ] 推理（WebUI）能正常出声
- [ ] 实时变声（gui_v1.py）能正常运行
- [ ] 将测试结果写入 progress.md
- **状态：** pending

#### 阶段 5：交付
- [ ] 复查所有改动文件
- [ ] 更新文档与 .gitignore（如需要）
- [ ] 同步到 GitHub 并交付
- **状态：** pending

### 关键问题
1. 最终目标是仅替换 hubert 权重，还是也需要重新训练日语底模？
2. kushinada 权重的来源与格式是什么，是否与 fairseq 的 checkpoint 兼容？
3. 推理、训练、实时变声三条链路是否都需要验证？

### 已做决策
| 决策 | 理由 |
|------|------|
| 使用 planning-with-files 管理任务 | 任务跨多次会话，需要持久化记录 |
| 三个规划文件纳入 git 并同步到 GitHub | 用户要求，详见 CLAUDE.md |
| 2026-10-19：另一台 PC 改用 VC-1-K 训练，VC-1 恢复原状 | VC-1/VC-2 含 SensorHubert 与 cross_domain 改动，VC-1-K 为原版 pipeline，index 可正常加载 |
| 2026-10-19（更正）：仍在 VC-1 上训练，重新应用 np.load 修复 | VC-1-K 不支持新的 SensorHubert |

### 遇到的错误
| 错误 | 尝试次数 | 解决方案 |
|------|---------|---------|
|      |         |         |

### 备注
- 阶段状态按 pending → in_progress → complete 更新
- 重大决策前重新阅读本计划
- 所有错误都要记录，不重复失败的操作
- 外部/网页内容只写入 findings.md，不写入本文件
