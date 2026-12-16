# 发现与研究

## 需求
- 使用 planning-with-files 生成并维护 task_plan.md、findings.md、progress.md
- 三个文件需同步到 GitHub，有新进展时必须更新（见 CLAUDE.md）
- 项目目标待用户确认（见 task_plan.md）

## 项目现状
- 仓库：yang-AIteam/Retrieval-based-Voice-Conversion-WebUI（origin），上游为 RVC-Project（upstream）
- 当前分支：VC-1-K；其他分支：main、VC-1、VC-2、VC-2-handoff-audit、VC-2-mic2mic
- 最近提交 d7834c7 “切换到 kushinada 日语 hubert 权重路径”，改动 4 个文件，每个文件 1 行：
  - infer/lib/rtrvc.py
  - infer/modules/train/extract_feature_print.py
  - infer/modules/vc/utils.py
  - tools/rvc_for_realtime.py
- 提交 f4d227a 已 Revert 上述 d7834c7，4 个加载点目前恢复为原 hubert_base.pt 路径（Revert 原因待用户说明）
- 其他近期提交：移动 logs 文件、修复推理 UI 问题、修复特征提取问题、修正 curl 命令

## 技术发现
- .gitignore 已忽略 hubert_base.pt、/logs、/weights、/pretrained 等，大文件不会被误提交
- 规划文件在仓库根目录，未被 .gitignore 忽略，可直接提交

## 资源
- 规划技能模板：~/.claude/plugins/cache/planning-with-files/planning-with-files/2.43.0/templates/

## 待查
- kushinada 权重的来源、格式与存放路径
- 各加载点是否还有遗漏的 hubert_base.pt 引用

## 安全：CVE-2024-47167（Gradio SSRF）评估（2026-10-08）
- 漏洞：Gradio `/queue/join` 中 `async_save_url_to_cache` 存在 SSRF，影响 gradio < 5.0（来源：用户提供的 CVE 描述）
- 本项目锁定 `gradio==3.34.0`（requirements*.txt、pyproject.toml），属于受影响范围；未在 3.34 源码中逐行核实具体触发路径
- 暴露面：infer-web.py:1614 以 `server_name="0.0.0.0"` 监听、无认证；Colab 模式（iscolab）用 `share=True` 生成公网链接
- 使用了 gr.File / gr.Audio 等文件类组件
- AWS 上的主要风险：通过 SSRF 访问 EC2 元数据服务 169.254.169.254，若允许 IMDSv1 可窃取 IAM 角色临时凭证；也可能访问 VPC 内部服务
- 缓解：强制 IMDSv2（HttpTokens=required，容器内 hop limit=1）；IAM 角色最小权限或不挂角色；安全组只对可信 IP 开放 WebUI 端口（默认 7865）；不使用 share=True；必要时前置带认证的反向代理或使用 SSH 隧道 / SSM 端口转发访问
- 升级到 gradio 5 需要大量改 UI 代码（如 queue(concurrency_count=...) 在 4.x 已移除），工作量较大
- 补充（2026-10-08）：项目中启动 Gradio 服务的入口只有 infer-web.py 和 tools/app.py（`app.launch()` 未指定 server_name，默认只监听 127.0.0.1:7860）
- Dockerfile（CMD python3 infer-web.py，EXPOSE 7865）和 run.sh 会自动启动 infer-web.py
- api_231006.py / api_240604.py 是 FastAPI 服务，监听 0.0.0.0:6242、无认证（/config、/start、/stop 等）。它们不受该 CVE 影响，但同样需要用安全组限制访问

## 安全：CVE-2024-0964（Gradio 本地文件包含 / 路径穿越）评估（2026-10-08）
- 漏洞：API 请求中用户可控的 JSON 值可远程触发本地文件包含，可读取服务器上的任意文件（来源：用户提供的 CVE 描述；osv.dev、GitLab Advisory）
- 影响版本 gradio < 4.9.0，4.9.0 修复；CVSS 7.5（部分来源 9.4）。本项目 gradio==3.34.0，属于受影响范围
- AWS 上的主要风险：读取 ~/.aws/credentials、.env、SSH 私钥、/proc/self/environ（环境变量中的 AWS 密钥）、模型与训练数据
- 与 CVE-2024-47167 的区别：IMDSv2 对这个漏洞无效，关键是服务器上不要以文件或环境变量形式存放长期密钥
- 缓解：与 CVE-2024-47167 相同的网络隔离（不对外开放端口、只用 SSH 隧道或 SSM 访问、不用时不启动 WebUI）；使用 IAM 角色而不是 Access Key；以非 root 用户运行；Docker 只挂载必要目录
- 修复版本核实（2026-10-08）：GitHub Advisory GHSA-f3h9-8phc-6gvh（经 OSV API 读取）写明 PyPI gradio 影响范围 introduced 0、fixed 4.9.0；修复提交 d76bcaa “Fix api event drops (#6556)”，提交时间 2023-12-12 23:24 UTC，PyPI 上 4.9.0 发布于 2023-12-13 02:37 UTC，时间上吻合。CVE 原始记录（huntr 提交）本身没有给出版本号；没有在 git 里直接确认该提交属于 4.9.0 标签（GitHub compare API 返回 diverged）

## 安全：CVE-2024-4325（Gradio SSRF，/queue/join + save_url_to_cache）评估（2026-10-08）
- 漏洞：用户传入的 path 被当作 URL 发起请求，没有校验，可访问内网或 AWS 元数据服务；NVD CVSS 8.6 High（来源：用户提供的 NVD 描述）
- OSV（GHSA-973g-55hp-3frw / PYSEC-2026-1413）范围为 introduced 0、last_affected 4.36.0（没有标注修复版本）；用 gradio 3.34.0 查询 OSV 时会命中这个 CVE
- 静态阅读 gradio 3.34.0 wheel 源码（未实际复现）：
  - 没有 save_url_to_cache 函数（这是 4.x 的代码），但有作用相同的旧实现
  - gradio/components.py `Audio.preprocess`：is_file=True 且 name 是 URL 时，先调用 utils.validate_url（HEAD，遇到 403/405 再 GET），再调用 download_temp_copy_if_needed（requests.get 下载到临时目录），没有任何 IP 或域名限制 → 完整的 SSRF，并且内容会落盘
  - gradio/routes.py `/file={path_or_url}`：对任意用户输入调用 validate_url，服务器会向该 URL 发起 HEAD/GET，再 302 跳转 → 盲 SSRF（看不到响应内容，但可探测内网），所有 3.34 应用都存在，不依赖具体组件；只有设置了 auth 时才需要登录
- 本项目中的可达性：
  - infer-web.py：gr.Audio 只作为输出（vc_output2，第 944 行），不会触发 Audio.preprocess；gr.File 在 3.34 中不会下载 URL；但 /file= 的盲 SSRF 仍然存在
  - tools/app.py：vc_input3 = gr.Audio 作为输入 → 完整 SSRF 可达；但 launch() 默认只监听 127.0.0.1
- AWS 上的风险：通过完整 SSRF 访问 IMDSv1 可拿到 IAM 凭证；盲 SSRF 只能探测，读不到凭证。IMDSv2 对这两条路径都有效（它们只发 HEAD/GET，没有 PUT）
- 结论：缓解措施与 CVE-2024-47167 相同（网络隔离 + 强制 IMDSv2 + 最小权限的 IAM 角色）
- 这些代码分析同样适用于 CVE-2024-47167 在 3.34 上的触发路径

## 安全：CVE-2024-0964 在 gradio 3.34.0 上的源码分析（2026-10-09，静态阅读，未复现）
- gr.File.preprocess（components.py:2733）：is_file=True 时直接对用户传入的 name 调用 make_temp_copy_if_needed → shutil.copy2，可以把服务器上的任意文件复制到 /tmp/gradio/<文件内容的 sha1>/<文件名>，没有路径限制。这和 CVE 描述的“通过用户提供的 JSON 值包含本地文件”是同一类问题
  - 要取回复制出来的文件，需要知道文件内容的 sha1，事先不知道内容就无法算出路径 → 直接读取较难
  - infer-web.py 有 3 个 gr.File 输入（f0_file:921、inputs:1076、wav_inputs:1126），所以这条路径可达
  - f0_file 解析失败时只在服务器端打印 traceback，不会返回给前端（pipeline.py:349）
- /file= 路由（routes.py:342 起）：app.cwd（=os.getcwd()，即项目根目录）下的文件，只要路径中没有以 . 开头的部分，就允许未认证下载 → 模型权重（assets/weights）、logs/ 下的训练数据和特征文件、配置文件等，谁都能下载。这是 3.34 本身的设计，不依赖 CVE
  - .env、~/.aws 等以 . 开头的路径会被 /file= 拒绝（403）
- WebUI 自身的功能允许指定服务器上的文件夹路径（批量转换的输入/输出、训练数据目录等），设计上就不适合对外公开
- 结论修正：CVE-2024-0964 这条路径本身“直接读取任意文件较难”，但项目目录下的模型和训练语音数据在当前公开状态下可以被直接下载，整体判断为高风险

## 安全：CVE-2024-47871（Gradio share=True 时 FRP 隧道未加密）评估（2026-10-09）
- 漏洞：share=True 时，FRP 客户端与服务器之间没有强制 HTTPS，通信内容（包括上传的文件）可被窃听或篡改；NVD CVSS 9.1 Critical（来源：用户提供的 NVD 描述）
- OSV（GHSA-279j-x4gx-hfrh / PYSEC-2024-219）：影响范围 introduced 0、fixed 5.0.0；用 3.34.0 查询会命中
- gradio 3.34.0 tunneling.py `_start_tunnel`：frpc 启动参数中没有 TLS 相关选项，和 CVE 描述一致（静态阅读）
- 本项目只有 infer-web.py:1612 使用 share=True，条件是 config.iscolab，而它只在加了 --colab 命令行参数时为真（configs/config.py:82）
  - --colab 只出现在两个 Colab 笔记本（Retrieval_based_Voice_Conversion_WebUI*.ipynb）中；run.sh、Dockerfile、go-web*.bat 都不带这个参数
  - tools/app.py 的 launch() 也没有使用 share
- 结论：在 AWS 上按常规方式启动（不加 --colab）时，不会建立 FRP 隧道，不受影响 → 低风险
- 另外：7865 端口本身是明文 HTTP，如果直接对外公开，也会被窃听。这不属于本 CVE，但属于同类问题；改用 SSH 隧道或 SSM 访问可以一并解决

## 安全：CVE-2026-28416（Gradio gr.load() 的 proxy_url 注入导致 SSRF）评估（2026-10-09）
- 漏洞：应用用 gr.load() 加载攻击者控制的 Space 时，Space 配置中的 proxy_url 会被加入代理白名单，攻击者可以借此让服务器访问内部服务或云元数据；6.6.0 修复；NVD 8.6 / GitHub 8.2 High（来源：用户提供的 NVD 描述）
- OSV（GHSA-jmh7-g254-2cq9 / PYSEC-2026-66）：用 3.34.0 查询会命中
- gradio 3.34.0 中的对应机制（静态阅读）：/proxy= 路由调用 routes.py:148 build_proxy_request，只允许代理 blocks.root_urls 中的主机；root_urls 只有在通过 gr.load() 加载外部应用时才会从其配置中填入（blocks.py:777–795、947），否则为空
- 本项目中没有任何 gr.load() / Interface.load() / Blocks.load() 的调用（对全部 .py 文件 grep 无结果） → root_urls 始终为空，/proxy= 拒绝所有请求，攻击路径不成立
- 结论：低风险（前提是今后不在本项目中使用 gr.load() 加载外部 Space）

## 安全：如果改用 gradio 3.48.0，评估是否会变化（2026-10-09，静态阅读）
- OSV 查询结果：3.48.0 和 3.34.0 命中的安全公告完全相同（各 77 条，包括 GHSA 和 PYSEC 的重复条目），今天评估的 5 个 CVE 全部仍然命中
- 源码对比（gradio 3.48.0 wheel）：
  - /file= 路由（routes.py:407–432）：仍然先对用户输入调用 validate_url，并且仍然允许下载 app.cwd 下的非 dotfile → 和 3.34 相同
  - Audio.preprocess（components/audio.py:204–208）：URL 时仍然调用 download_temp_copy_if_needed（判断函数改成 client_utils.is_http_url_like）→ SSRF 相同
  - File.preprocess（components/file.py:183）：仍然对用户传入的路径调用 make_temp_copy_if_needed；临时目录名仍然是文件内容的 sha1 → 和 3.34 相同
  - tunneling.py：frpc 仍然没有 TLS 选项
  - /proxy= 仍然依赖 root_urls（routes.py:167）
  - Blocks.queue() 仍然有 concurrency_count 参数，infer-web.py 的写法应该可以继续使用（未实际运行确认）
- 结论：改用 3.48.0，5 个 CVE 的风险等级都不变；要修复必须升级到 5.x 以上（CVE-2026-28416 要 6.6.0 以上）

## 2026-10-19：feature index 手动构建方法
- WebUI 的索引训练逻辑在 infer-web.py 的 `train_index()`：读取 `logs/<实验名>/3_feature768`（v1 为 3_feature256）下所有 .npy → 拼接打乱 → 样本数 > 20 万时 MiniBatchKMeans 压缩到 1 万中心 → faiss `IVF{n_ivf},Flat` 训练并 add → 写出 `added_IVF..._<实验名>_<版本>.index`。
- `n_ivf = min(16*sqrt(N), N//39)`：样本数 < 39 时 n_ivf=0，faiss 会报错；数据过少是失败原因之一。
- macOS 上 faiss 与 torch 的 OpenMP 冲突（OMP Error #15 / 段错误）常导致此步骤崩溃，可设置 `KMP_DUPLICATE_LIB_OK=TRUE`、`OMP_NUM_THREADS=1`。
- tools/infer/train-index-v2.py 为旧脚本，路径硬编码，不宜直接使用；已为用户提供独立脚本 tools/train_index_manual.py（已纳入仓库）。
- build_cross_domain_index.py 不在当前分支 VC-1-K，只存在于提交 799ba3a（VC-2、origin/VC-1 等分支）。它用于 sensor→mic 跨域检索：以 3_feature768_sensor 为 key 建索引，配对的 mic 特征存为 cross_domain_mic_values.npy；需要 extract_sensor_features.py 生成的配对特征，以及同一提交中修改过的 pipeline.py 才会读取 values。不能替代普通 feature index。
- VC-1 推理报错 `Cannot load file containing pickled data when allow_pickle=False` 的原因：799ba3a 修改的 pipeline.py 中 `file_index.replace("cross_domain_sensor_keys.index", ...)` 对普通 index 返回原路径，`os.path.exists` 为真，于是对 faiss index 文件执行 np.load。异常被 try/except 吞掉后 index=None，合成仍会继续，但检索（index_rate）完全失效。
- VC-1 与 VC-2 对比（2026-10-19）：两者从同一点分叉。VC-2 独有：配对训练（preprocess.py 支持 mic/ 与 sensor/ 配对数据集）、build_feature_index.py、split_channels_new.py、prepare_rvc_trainset.py；但删除了 requirements.txt，且仍有 cross_domain 的 np.load bug（未修复）。VC-1 独有：删除 hubert_inputs.pth、extract_feature_print 整理、train_index_manual.py、np.load 修复。两边特征提取都使用 SensorHubert（sensor_hubert_rvc.pth）。
- VC-1-K 不受 np.load bug 影响：VC-1-K 与 VC-1 在 6bdb14c（2026-05-14）分叉，不包含 799ba3a（2026-05-19），pipeline.py 仍为原版 reconstruct_n 逻辑。
- VC-1 训练参数：WebUI batch_size 滑块上限 40（infer-web.py:1309）；configs/v2/48k.json 学习率固定 1e-4、fp16_run=true，不随 batch size 缩放。用户显存 80GB、训练数据 1000 组。

## 立体声拆分为 mic / sensor 的脚本（2026-10-20 调查）
- VC-1：`split_channels.py`（wave+struct，L=mic，R=sensor，硬编码处理 `datasets/jvc_voice_g/*.wav`，输出 `<名>_mic.wav` / `<名>_sensor.wav` 到同目录，跳过已拆分文件和非立体声文件）
- VC-1-K：`split_channels_new.py`（4beb64d，scipy，命令行参数 `<文件或文件夹> [--out 输出目录]`，同样 L=mic、R=sensor）
- VC-2：两个脚本都有

## VC-1 能否训练原版 RVC（2026-10-22 调查）
- 不能：VC-1 把 SensorHubert 写死在三处，没有开关——特征提取 `infer/modules/train/extract_feature_print.py`（pth_path=assets/hubert/sensor_hubert_rvc.pth）、推理 `infer/modules/vc/utils.py` 的 `load_hubert()`、实时变声 `infer/lib/rtrvc.py`
- 原版 RVC（fairseq `assets/hubert/hubert_base.pt`）用 VC-1-K；两边的特征、模型、index 不能混用

## 训练索引时的 "Converged (lack of improvement in inertia) at step X/Y"（2026-10-23）
- 这是 sklearn MiniBatchKMeans 的提前停止提示（连续 max_no_improvement=10 个 mini-batch inertia 无改善即停），不是错误
- 只有特征帧数 > 2e5 时才会走 KMeans（压缩为 10000 个中心），之后会继续 faiss 训练和 add，正常结束会生成 added_*.index
- 想保留全部特征可用 `tools/train_index_manual.py <实验名> v2 --no-kmeans`（index 更大、检索更慢）
- 用户反馈 KMeans 收敛提示之后长时间无反应。KMeans 后只剩 10000×768 的 faiss IVF 训练和 add，正常应在几秒内完成；卡住最可能是同一进程内 sklearn 与 faiss 的 OpenMP 线程池冲突导致死锁。可通过 logs/<实验名>/ 下是否已有 total_fea.npy、trained_*.index 判断停在哪一步。对策：用 `OMP_NUM_THREADS=1 python tools/train_index_manual.py <实验名> v2` 单独构建

## 2026-10-26 工具链版本更新的影响
- pip：Dockerfile 固定 `pip==24.0`。pip ≥24.1 拒绝元数据不合规的旧包（fairseq 0.12.2 依赖的 omegaconf 2.0.x 的依赖声明不合规），会导致安装 fairseq 失败，不要升级 pip（保持 <24.1）。
- certifi：仅为 HTTPS 根证书包，更新无害，只影响下载。
- uv：项目未使用；若用 uv 代替 pip 安装，解析规则不同，fairseq/omegaconf 可能同样出问题，不建议。
- sigstore：签名验证工具，与运行无关。
- conda / pixi：只升级工具本身不改变已有环境；重新建环境时才可能解析出不同版本。项目依赖靠 requirements 中的固定版本保证。

## 2026-10-26 pip 升级到 26.x 的影响（推断，未实测）
- 已装好的环境：升级 pip 不改动已装包，WebUI/训练/推理运行不受影响。
- 新装或重装依赖：omegaconf 2.0.x（fairseq 0.12.2 → hydra-core 1.0.x 需要 omegaconf<2.1）元数据不合规，pip ≥24.1 会跳过，导致 fairseq 安装失败。
- pip 新版本默认 PEP 517 隔离构建，pyworld 等源码包可能用新版 numpy 构建，和 numpy==1.23.5 二进制不兼容；可用 `--no-build-isolation`。
- 需确认 pip 26.x 是否仍支持 Python 3.9（Dockerfile 使用 3.9）。
- 方案：安装依赖时临时用 pip 24.0，装完再升级到 26.2.2（运行无影响）。

## 2026-10-28 VC-2 下游 RVC 音色相似度差的代码层原因（仅代码审查，无实测数据）
- 🔴 训练/推理 sensor 预处理不一致（handoff 审计 #1）：VC-2 `preprocess.py:pipeline_paired` 直接写原始 sensor 到 1_16k_wavs；推理 `modules.py:165-168` 做 peak-norm(÷max/0.95)，`pipeline.py:326` 再做 48Hz 高通 filtfilt。推理特征相对训练 OOD。修复只在 VC-2-handoff-audit（85e241f、e138e4a 等），未合入 VC-2。
- 🔴 index 检索失效：VC-2 `pipeline.py:313-320` 对普通 index 的 replace 返回原路径，exists 为真 → np.load(faiss 文件) 抛异常 → index=None，index_rate 无效且不报错到界面。修复 054276c 也只在 VC-2-handoff-audit（VC-1 已另修）。
- ⚠️ 跨域 index（build_cross_domain_index.py）的 value 是 mic 特征，但生成器训练输入是 sensor 特征，混入会造成域偏移；审计 runbook 明确配对流程不要用跨域索引。
- ⚠️ 训练数据：runbook 中单说话人约 126 对（Vibravox），量偏少；若混入多说话人且都用 spk=0，输出音色会被平均。目标音色 = 训练集中 mic 的说话人，不能变成别人的声音。
- ⚠️ F0 取自 sensor（rmvpe），体传导信号上 F0 误差会直接影响像不像。
- 验证方法：VC-2-handoff-audit runbook §7 A/B（index_rate=0 隔离生成器，旧模型重跑、配方逐字相同）。

## 2026-10-28 VC-2-handoff-audit 训练的模型能否在其他分支推理
- 结论：不限于 handoff-audit。修复 #1（85e241f/e138e4a）只改**训练侧**（preprocess.py 对 sensor 加 peak-norm+48Hz 高通），推理侧本来就有这两步，模型文件格式不变。
- 各分支推理都用 SensorHubert（assets/hubert/sensor_hubert_rvc.pth），与训练所用 hubert 一致即可。
- VC-1 / VC-1-J：推理预处理一致 + index np.load 已修 → 可用。
- VC-2：生成器可用，但普通 index 静默失效（pipeline.py:316 未修）→ index_rate 无效。
- handoff-audit 独有：rvc_consist_off 环境变量（仅 A/B 实验用，默认关闭）。

## 2026-10-28 VC-2-handoff-audit 训练比 VC-1 快很多的原因（代码分析，未实测）
- train.py / data_utils.py / 模型结构两分支完全一致；差异只在 preprocess.py（配对模式不切片）和 extract_feature_print.py（只是去掉 layer_norm 选项，不影响速度）。
- VC-1 普通模式：按 per=3.7s（重叠 0.3s）切片，片段数多，全部落在 bucket 范围内。
- 配对模式（pipeline_paired）：整条写出不切片。DistributedBucketSampler（train.py:140，boundaries 100..900）
  的 _create_buckets 会**静默丢弃**长度不在 (100, 900] 的样本。
  length = 文件字节数 // (3*hop)，gt 为 float32 → 约 N/360（48k）。对应时长约 0.75s–6.75s（48k/40k 均是）。
  → 超过约 6.75s 的配对录音全部不参与训练，每个 epoch 的 step 大幅减少 → "快"。
- 另外：数据本身少（runbook 约 126 对）、runbook 用 -c 1（数据缓存到 GPU）也会加速。
- 风险：被丢掉的数据也导致音色学习不足，可能是 VC-2 音色差的又一原因。需要在训练机上统计 0_gt_wavs 时长分布确认。

## 2026-12-14 HuBERT 实时处理解读（VC-1-J，gui_v1.py）
- 调用关系：gui_v1.py 用 infer/lib/rtrvc.py（gui_v1.py:93 以 `rvc_for_realtime` 的名字 import）。tools/rvc_for_realtime.py 只给 API 版用，是 rtrvc.py 的旧版本，没有 formant。infer/modules/vc/utils.py 的 `load_hubert` 只给 WebUI/CLI 用，gui_v1.py 不会调用。
- 流程：`start_vc` 按钮（gui_v1.py:563）→ `start_vc()`（gui_v1.py:707-720）→ `RVC(..., self.rvc if hasattr(self, "rvc") else None)`；`audio_callback` → `self.rvc.infer()`（gui_v1.py:908）；热更新在 gui_v1.py:620-631。
- SensorHubert 加载（rtrvc.py:98-110）：只在 `last_rvc is None`（第一次 start_vc）时调用 `load_sensor_hubert()`，之后复用 `last_rvc.model`。`self.is_half and self.device not in ("cpu", "mps")` 时 `.half()`。`[sensor]` print 已由 f17b3c8 提交。
- `infer()` 的 HuBERT 部分（rtrvc.py:345〜）：
  - 每一块都把整个 `input_wav`（extra + crossfade + sola + block）`.view(1, -1)` 送进 extract_features，整窗重算，没有缓存（双向注意力，也无法增量计算）。
  - is_half 时输入是 `input_wav.half()`，但 loader 的 normalize_input 可能 `.float()`（dtype 问题，见阶段 5-2）。
  - `padding_mask` 全为 False；`output_layer` v1=9、v2=12；v1 会调用 `final_proj`，RVCHubert 没有。
  - 复制最后一帧补 1 帧：`torch.cat((feats, feats[:, -1:, :]), 1)`。
  - index 检索只对 `skip_head // 2` 之后的帧做。
  - 已有 `t1` / `t2` 计时代码，阶段 3-3 可直接使用。
- HuBERT 计算开销（理论，待 3-5 实测）：16kHz、总步长 320 → 50fps；v2 要算完 12 层 Transformer。注意力 O(T²)，CNN/FFN O(T)。窗口只有几秒时 T 约 100〜200，注意力不一定是主要开销。块右边缘缺少未来上下文（3-6 确认）。
- 设备与 is_half（configs/config.py）：CUDA "cuda:0"、XPU "xpu:0" 按设置；MPS "mps"、CPU "cpu"、DirectML（torch_directml.device 对象）强制 is_half=False。所以 rtrvc.py 不加 `str()` 比较目前没有实际影响（torch 2.12 里 `torch.device('cpu') in ('cpu','mps')` 为 False）。
- 其他：api_231006.py 调 `infer()` 的参数和现在的 rvc_for_realtime.py 对不上；e5ed9fc 删除了 logs/mute/。

## 2026-12-14 阶段 1-1：gui_v1.py 调用链（VC-1-J）
- 启动：`gui = GUI()`（gui_v1.py:1070）→ `__init__` → `update_devices()` → `launcher()` 建窗口 → `event_handler()`（gui_v1.py:532）进入事件循环。import 时（`__main__` 里）就启动了 n_cpu 个 Harvest 子进程（gui_v1.py:106-112），只有选 harvest 时才用到。
- 开始：「开始音频转换」按钮 key=`start_vc`（gui_v1.py:509）→ `event == "start_vc" and not flag_vc`（gui_v1.py:563）→ `set_values()`（655，检查 pth/index 路径并写入 gui_config）→ `start_vc()`（707）→ 保存 configs/inuse/config.json，计算显示用的算法延迟（605）。
- `start_vc()`：`RVC(...)`（709，传入 `self.rvc` 作为 last_rvc）→ 按采样率计算各帧长 → 分配 input_wav / input_wav_res / sola_buffer 等缓冲 → 建 Resample(→16k) 与 resampler2(tgt_sr→设备采样率) → `start_stream()`（818）→ `sd.Stream(callback=audio_callback, blocksize=block_frame)`（829）。
- 每一块：PortAudio 的音频线程调用 `audio_callback`（848）：转单声道 → 阈值静音 → input_wav 左移一块并写入新数据（871）→ 降噪/重采样到 16k → `self.rvc.infer(input_wav_res, block_frame_16k, skip_head, return_length, f0method)`（908）→ 输出降噪 → 音量包络混合 → SOLA 对齐与交叉淡化（964）→ 写 outdata（998）。
- `rvc.infer()` 内部顺序：HuBERT（t1→t2）→ index（t2→t3）→ F0（t3→t4）→ net_g.infer（t4→t5），并已经打印 `Spent time: fea/index/f0/model`（rtrvc.py:453）；audio_callback 打印 `Infer time`（gui_v1.py:1008）。所以阶段 3-3 的分段计时只需看日志。
- 停止：`stop_vc` 按钮或任何不支持热更新的事件 → `stop_stream()`（651，stream.abort/close，flag_vc=False）。RVC 实例保留，下次 start_vc 时作为 last_rvc 复用。关闭窗口时 stop_stream 后 exit()。
- 线程：GUI 事件循环在主线程；audio_callback 在 sounddevice 的回调线程，必须在一块的时间（默认 0.25s）内结束，否则会断音。回调里还直接更新窗口的 infer_time。
- 默认参数下的长度（40k 模型、sr_model：samplerate=40000、zc=400）：block_frame=10000（0.25s），extra_frame=100000（2.5s），crossfade_frame=2000，sola_buffer_frame=1600，sola_search_frame=400。input_wav=112400（2.81s），input_wav_res=44960（16k 下 2.81s）→ HuBERT 约 140 帧（50fps）。skip_head=250、return_length=30（单位 10ms）。即每 0.25s 新数据都要让 HuBERT 重算 2.81s 窗口（新数据约占 9%），与阶段 2-5 相关。

## 2026-12-14 GUI「算法延迟」的构成（VC-1-J，gui_v1.py:604-614）
- 公式：`stream.latency[-1]`（声卡输出延迟）+ `block_time` + `crossfade_length` + 0.01（勾输入降噪时再加 min(crossfade, 0.04)）。只在点开始时算一次，只显示在界面，不写 config.json。
- 推理时间（infer_time）不在公式里，HuBERT 再慢也不会让这个数变大；推理时间只决定会不会断音（超过 block_time 就断）。
- 公式没算输入侧延迟 `stream.latency[0]`，实际延迟会比显示值更大。
- `sd.Stream` 没有传 `latency` 参数，用 sounddevice 默认的 'high'；MME、VoiceMeeter 这类虚拟设备的输出延迟可能很大。仓库的 configs/config.json 正是 MME + VoiceMeeter、block_time=0.15、crossfade=0.08。
- 用户实测例：infer_time=72ms、算法延迟=1000ms → 按上述设置，声卡输出延迟约 1000-240=760ms，推测主因在声卡/hostapi（待确认实际的 block_time 和 stream.latency）。

## 2026-12-14 block_time 设成和推理时间一样会怎样（VC-1-J，分析，未实测）
- GUI 范围：block_time 0.02〜1.5s、crossfade 0.01〜0.15s、extra_time 0.05〜5.0s（gui_v1.py:425-473）。
- 推理时间主要由窗口长度（extra + block + crossfade + sola_search）决定，block 从 0.25 缩到 0.07 时窗口只从约 2.81s 变到约 2.63s，HuBERT 耗时几乎不变 → 每次仍约 70ms，但调用频率变成 3.5 倍，余量为 0，任何抖动都会断音。
- 建议：推理时间控制在 block_time 的 50〜70% 以内；要缩短 block_time，应先缩短 extra_time 来减少推理时间（阶段 3-5 实测）。

## 2026-12-16 算法延迟与 HuBERT 推理时间的关系（VC-1-J，分析，未实测）
- 直接关系：没有。显示的算法延迟公式不含 infer_time；只要推理在 block_time 内结束，输出块就按固定时刻播放，推理快 10ms 还是慢 10ms，实际延迟都一样。
- 间接关系有两点：
  1. 推理时间决定 block_time 能设多小（推理时间 < block_time，最好留 30〜50% 余量），而 block_time 直接计入延迟。所以 HuBERT 越慢，能做到的最低延迟越高。
  2. 公式里的 block_time 本身就是「留给处理的时间」：一块凑齐后才开始推理，结果最晚在下一块之前交给声卡，推理时间被包在 block_time 里，不再额外加。
- extra_time（HuBERT 的左侧上下文，默认 2.5s）只是过去的数据，不增加延迟，但会让推理变慢，从而间接限制 block_time。
- 超过 block_time 时不会让延迟慢慢累积，而是声卡输出欠载（断音、杂音）、输入溢出（丢数据）。
- 补充（2026-12-16）：GUI 显示的 infer_time 不是 HuBERT 单独的时间，而是整个 audio_callback 的耗时（gui_v1.py:855 start_time → 1006 total_time），包括 GUI 侧的单声道化、降噪、重采样、RMS 混合、SOLA，以及 rvc.infer 内的 HuBERT、index、F0、net_g。HuBERT 单独的时间要看 rtrvc.py:453 日志中的 fea。
- 补充（2026-12-16，连续两块的时序分析）：第 N 次回调在 block 结束时（t=250ms）执行，写出的 outdata 对应输入约 [-60, 190]ms（block 末尾 crossfade+SOLA 共 60ms 留到下一块），在 t=250+出力延迟 时开始播放。因此每个采样点的延迟都约等于 block_time + crossfade + SOLA + 出力延迟（SOLA 的偏移在 0〜10ms 浮动），算法延迟是每个采样点都相同的固定值，不是最坏值。推理（72ms）在等待出力缓冲期间完成，不影响播放时刻。
- 补充（2026-12-16，为什么公式不算 RVC 的转换时间）：「算法延迟」指算法结构上必须等待的数据量（block + crossfade + SOLA），与机器快慢无关；转换计算的时间不是另加在后面，而是和出力缓冲的排队时间重叠。PortAudio 回调模式下，outdata 的播放时刻（outputBufferDacTime）由缓冲长度决定，回调算 10ms 还是 200ms，播放时刻都一样，所以转换时间已经被包含在约 1000ms 之内。GUI 另外显示 infer_time，只用来检查是否小于 block_time。公式真正漏掉的是输入延迟 stream.latency[0]，所以实际延迟会比显示值再多一点。

## 2026-12-16 一次 audio_callback 内的完整处理顺序（VC-1-J，读代码）
- GUI 侧前处理（gui_v1.py:855-905）：单声道化 → 响应阈值门限（threhold > -60 时，按 zc 帧算 RMS，低于阈值的帧置 0）→ input_wav 左移一个 block 并写入新数据 → 输入降噪（可选，TorchGate + 淡入淡出）→ 重采样到 16k，写入 input_wav_res。
- rvc.infer（rtrvc.py:345-459，按顺序串行执行，不并行）：
  1. fea：HuBERT extract_features（v1 取第 9 层再 final_proj，v2 取第 12 层），末尾复制一帧。
  2. index：只对 skip_head//2 之后的帧做 faiss k=8 检索，按距离平方倒数加权，再按 index_rate 和原特征混合。
  3. f0：只对 input_wav 最后 block_frame_16k+800 样本（rmvpe 时对齐到 5120 倍数）提取 F0，结果滚动写入 cache_pitch / cache_pitchf（共振峰偏移时乘 return_length2/return_length）。
  4. model：特征 2 倍插值（50Hz→100Hz）并截到 p_len → net_g.infer（models.py:746）：说话人嵌入 emb_g → enc_p（音素特征+粗 F0）→ 采样 z_p → flow 反向 → 只截取 skip_head 起 return_length 帧 → dec（NSF-HiFiGAN，用 F0 生成波形）→ 共振峰偏移时再重采样。
- GUI 侧后处理（gui_v1.py:906-1001）：模型采样率≠设备采样率时 resampler2 → 输出降噪（可选）→ RMS 音量包络混合（rms_mix_rate<1 时）→ SOLA：conv1d 求归一化互相关找 sola_offset → 交叉淡化（或 phase vocoder）→ 保存下一块用的 sola_buffer → 复制到各声道、转 CPU numpy 写入 outdata。
- 补充（2026-12-16，net_g 内部，40k 模型默认值，10ms 帧）：p_len≈281 帧（2.81s）；skip_head=250，return_length=30（block+sola_buffer+sola_search）。enc_p 对全部 281 帧做 Transformer（双向注意力），之后切掉前 flow_head=226 帧；flow 反向只处理 55 帧；再从 dec_head=24 起截 30 帧送入 dec。dec（GeneratorNSF）：m_source 用 F0 生成正弦谐波源 → conv_pre + cond(g) → 4 级上采样 ×10×10×2×2（每级 leaky_relu → 转置卷积 → 加 noise_conv(谐波源) → ResBlock 平均）→ conv_post → tanh，输出 30×400=12000 样本（0.3s）。

## 2026-12-16 升级到 CUDA 13.x 的影响（VC-1-J，读依赖与代码，未实测）
- 当前依赖：requirements.txt / requirements_rvc.txt 固定 torch==2.8.0、torchaudio==2.8.0（pip 默认装 CUDA 12.8 版，wheel 自带 CUDA 运行库和 cuDNN，不用系统的 CUDA Toolkit）；Dockerfile 基础镜像 nvidia/cuda:11.6.2。
- 只升级 NVIDIA 驱动（nvidia-smi 显示 CUDA 13.x）：驱动向下兼容，torch 2.8.0+cu128 照常运行，项目代码不用改。
- 只升级系统 CUDA Toolkit：pip 版 torch 不用它，主流程无影响；但 onnxruntime-gpu（CUDA 12 版）依赖系统的 libcudart.so.12 / cuDNN 9，系统只剩 CUDA 13 时会找不到库，退回 CPU。用到的地方：UVR5 的 mdxnet.py、ONNX 推理 onnx_inference.py；实时变声主流程（gui_v1.py → rtrvc.py）不用 onnxruntime-gpu（rmvpe.py 的 onnx 分支只在 DML 时用）。
- 想让 torch 本身用 CUDA 13：torch 2.8.0 没有 cu13 wheel，必须升级 torch（cu130 从 torch 2.9 开始提供）。风险：sensor_hubert_rvc.pth 用严格 load_state_dict，pos_conv weight_norm 键名可能随 torch/transformers 版本变化；fairseq 0.12.2 与新 torch 的兼容性需重新确认。
- 硬件：CUDA 13 不再支持 Maxwell/Pascal/Volta（sm_50〜sm_70），这些显卡只能停留在 CUDA 12.x。

## 2026-12-16 现行 RVC 中 HuBERT 能看到的未来长度（VC-1-J，读代码，默认参数，未实测）
- 默认：block 250ms、crossfade 50ms → sola_buffer=min(50,40)=40ms、sola_search=10ms、extra 2.5s。HuBERT 输入 = input_wav_res 整个窗口 = extra+crossfade+sola_search+block = 2.81s，窗口右端就是「现在」（最新采样，gui_v1.py:761-766, 897-912），没有额外的未来。
- 返回区间：skip_head=extra 起 return_length=block+sola_buffer+sola_search=300ms → 相对窗口右端为 [-310, -10]ms。SOLA 后 infer_wav[sola_offset:]，实际播放 infer_wav[:block] → 对应 [-310+off, -60+off]ms，off∈[0,10]ms。
- 因此每个播放采样的前瞻：block 开头约 300〜310ms，线性下降到 block 末尾约 50〜60ms。交叉淡化开头 40ms 混入上一块的尾部（上一块 [-60,-20]ms，前瞻 60→20ms），淡出权重从 1 降到 0。
- 一般式：最小前瞻 = crossfade + sola_search − sola_offset，与 block_time 无关；最大前瞻 = 最小 + block_time。想增加最小前瞻只能加大 crossfade_length（延迟同步增加）。
- 帧级核对：2.81s=44960 样本 → HuBERT 140 帧(+复制 1 帧)，最后播放的约是第 137 帧，中心 2752.5ms，距窗口右端约 57.5ms，与上面一致。
- 对照用户提供的 SensorHuBERT 前瞻-精度曲线（12.5ms 0.763 / 32.5ms 0.815 / 212ms 0.949 / 412ms 0.975 …）：最差帧约 60ms 落在 0.815〜0.949 之间的陡峭区（线性插值约 0.835），最好帧约 310ms 约 0.96。
