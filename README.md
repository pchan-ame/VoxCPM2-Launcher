<div align="center">
  <img src="docs/images/icon.png" width="96" alt="VoxCPM2-Launcher">
  <h1>VoxCPM2-Launcher</h1>
  <p>在 Mac 上用自己的声音读一段文字。</p>
  <p><a href="#下载安装">下载安装</a> · <a href="docs/guide.md">使用手册</a> · <a href="assets/sample.wav">听听示例</a></p>
</div>

VoxCPM2-Launcher 是一款在 Mac 上离线运行的语音合成工具。把稿子粘进来，按 **⌘↩**，就能听到它读出来。想用自己的声音，也可以直接录一段，或者导入以前录好的音频。

同一句话，换个停顿，听起来就不一样。可以一次生成三个版本，边听边切换，最后按 **⌘S** 留下最喜欢的那一条。其他版本只放在内存里，退出应用就会清除。

![VoxCPM2 主界面，左侧输入文字，右侧选择声线和合成设置](docs/images/main.png)

## 下载安装

适用于搭载 **Apple 芯片、运行 macOS 14 或更高版本** 的 Mac。完整包内置模型和运行环境，安装时建议预留 18 GB。语音合成和识别都在本机完成，使用云端 AI 对话时需要联网。

**同一大版本只需一个完整包和最新的累积更新包。** 以 1.2.0 为例，它包含 1.1.0 的命令行工具和 1.2.0 的语音对话功能，不用逐版更新。

| 你的情况 | 安装到 1.2.0 的方法 |
| --- | --- |
| 第一次安装 | 先装 [1.0.0 完整包](#完整包)（共四个文件，约 6.8 GB），再装 [1.2.0 更新包](#累积更新包) |
| 已安装 1.0.0 或 1.1.0 | 直接装 [1.2.0 更新包](#累积更新包)，不用重新下载完整包 |
| 已安装 1.2.0 | 无需重复安装 |

跨大版本时要换完整包。例如以后升级到 2.x，先装 2.0.0 完整包，再按需安装最新的 2.x 更新包。

### 完整包

**四个文件都要下载。** 点下面的链接分别下载，或者去 [Releases](https://github.com/pchan-ame/VoxCPM2-Launcher/releases/tag/v1.0.0) 一次查看所有文件。

| 下载 | 大小 |
| --- | ---: |
| [主镜像 · VoxCPM-Launcher-arm64.dmg](https://github.com/pchan-ame/VoxCPM2-Launcher/releases/download/v1.0.0/VoxCPM-Launcher-arm64.dmg) | 1.89 GB |
| [分卷 002](https://github.com/pchan-ame/VoxCPM2-Launcher/releases/download/v1.0.0/VoxCPM-Launcher-arm64.002.dmgpart) | 1.89 GB |
| [分卷 003](https://github.com/pchan-ame/VoxCPM2-Launcher/releases/download/v1.0.0/VoxCPM-Launcher-arm64.003.dmgpart) | 1.89 GB |
| [分卷 004](https://github.com/pchan-ame/VoxCPM2-Launcher/releases/download/v1.0.0/VoxCPM-Launcher-arm64.004.dmgpart) | 1.11 GB |

1. 把四个文件放进同一个文件夹，保留原名，不用解压或手动拼接。
2. 双击 **VoxCPM-Launcher-arm64.dmg**，把 **VoxCPM2** 拖进 **Applications**。
3. 保留应用原名和安装位置，接着按下方步骤安装更新包。

> 打不开镜像？先检查四个文件是否下齐，有没有被浏览器加上 `(1)`。也可以把 [SHA256SUMS.txt](https://github.com/pchan-ame/VoxCPM2-Launcher/releases/download/v1.0.0/SHA256SUMS.txt) 放在同一目录，在该目录的终端运行 `shasum -a 256 -c SHA256SUMS.txt`。GitHub 自动生成的 Source code 压缩包只有源码，不含模型。
>
> 应用使用本地签名，未经 Apple 公证。如果 macOS 提示无法验证开发者，请先核对下载来源和校验值，再前往「系统设置 → 隐私与安全性」查看该应用的打开选项。

### 累积更新包

1. 在 [Releases](https://github.com/pchan-ame/VoxCPM2-Launcher/releases) 找到目标版本，下载附件中以 `-Update-arm64.zip` 结尾的文件。以 1.2.0 为例，文件名是 `VoxCPM2-Launcher-1.2.0-Update-arm64.zip`（约 175 MB，内含 SenseVoiceSmall 语音识别模型）。
2. 刚装好完整包可以直接更新，不用先打开应用。如果正在使用，请先保存想留下的音频，按 **⌘Q** 退出 VoxCPM2，并结束命令行朗读。
3. 双击 ZIP 解压，打开「VoxCPM2 更新至 1.2.0」，点击「开始更新」。更新器会复用原有的合成模型和运行环境，保留已保存的声线和设置。
4. 看到「已更新到 1.2.0」后，从「应用程序」打开 VoxCPM2。确认能正常使用后，可以推出磁盘镜像，删除下载的四个分卷、ZIP 和解压出的更新程序。

**找不到已安装的应用？** 更新器只查找 `/Applications/VoxCPM2.app`。请确认应用已从镜像拖到「应用程序」，并且没有改名。

如需校验更新包，把同一版本的 `.zip.sha256` 文件和 ZIP 放在一起，在该目录打开终端，运行 `shasum -a 256 -c VoxCPM2-Launcher-1.2.0-Update-arm64.zip.sha256`。

## 试读第一句

粘贴一段文字，按 **⌘↩** 生成语音。语言会自动识别，语气留空就用自然读法。试听满意后按 **⌘S** 保存 WAV。也可以[直接在终端朗读](#在终端朗读)。

## 换成自己的声音

点右上角的「学习声音」。第一次可以在安静的房间里读两三段试读文案，每段十几秒就够了。有现成的录音，就点「导入录音」，可以一次选多个文件。长录音会在声音较轻的位置自动切段。

![录音打分、首选片段与原文校对](docs/images/voice.png)

点「转录并对齐」，听一遍，尤其留意人名和数字。哪里没听清，点对应的字就能从那里重听。选一段**最像你平时说话**的录音作为首选，给声线起个名字，然后点「学习并使用」。

| 想做什么 | 选哪个模式 | 怎么准备 |
| --- | --- | --- |
| 先试试看 | 快速学习 | 一段 10–20 秒的清晰录音 |
| 做一个常用声线 | 高保真 | 录 1–3 分钟，从中挑最多三段作参考 |
| 训练个人 LoRA | 深度学习 | 建议 10–30 分钟，至少两段，逐段核对原文 |

前两种模式用录音作为参考。深度学习会冻结基础模型，只训练扩散解码器的一部分参数。想听听训练有没有帮上忙，可以拿一句没读过的话，分别把 LoRA 强度设为 0 和 1 试一试。录音质量、口音和语气都会影响结果，训练轮数并非越多越好。

## 试听和保存

![播放器里的数字按钮可切换同一次合成的多个版本](docs/images/compare.png)

- **换个读法**：在「质量与版本」里调步数、CFG 和版本数。先试标准档；如果语气不合适，再加一句「放慢一点，像在讲故事」。
- **保存音频**：按 **⌘S** 导出当前版本的 48 kHz 单声道 WAV。没保存的音频只在内存里，退出后无法找回。
- **保存声线**：勾选「保存声线档案」才能下次直接使用。档案保存在 `~/Library/Application Support/local.voxcpm2.studio/Voices/`，包含可反映原声的特征、首选原文和可选的 LoRA 权重。请只使用本人或已获授权的声音。

## 语音对话

从 1.2.0 起，打开「语音对话」，点「配置 AI」，填入接口地址和所需的密钥，选择模型后点「测试连接」。连接成功后点「完成」，选好声线，点击「开始对话」。默认停顿 2 秒后发送，听到提示音就可以接着说，20 秒没说话会自动暂停。详见[语音对话指南](docs/dialogue.md)。

### 温度怎么调

在「语音对话 → 设置 → 对话与记忆」里，**温度控制 AI 回复时的用词和表达有多随机**，不直接调节音色、语速或音质。日常聊天可以先用默认值 **0.7**，感觉太发散就试试 **0.5**。

| 温度 | 常见表现 | 适合场景 |
| --- | --- | --- |
| 0～0.2 | 同一个问题的回答往往比较接近 | 按固定格式回答、整理信息 |
| 0.3～0.5 | 措辞比较稳定，也有一些变化 | 工作问答、解释概念 |
| 0.6～0.8 | 说法更多样，语气较灵活 | 日常聊天、语音陪伴 |
| 0.9～1.2 | 联想更多，回答更开放 | 角色扮演、编故事 |
| 1.3～1.5 | 变化很大，也更容易跑题 | 尝试不同创意 |

这些范围只作参考，实际效果取决于模型和服务。调低温度不保证答案更准确。想调整模型思考的程度，请到「AI 接口」里选择「推理等级」。

## 在终端朗读

从 v1.1.0 起，命令行工具已经放进应用里。把 VoxCPM2 拖到「应用程序」后，在终端运行下面这行，就能在当前窗口使用 `voxcpm2`。想让新窗口也能用，可以把这行加到 `~/.zshrc`。

```bash
export PATH="/Applications/VoxCPM2.app/Contents/MacOS:$PATH"
```

不用打开窗口。默认自动识别语言，读完就释放音频，只有加上 `--save` 才会写入 WAV 文件，此时不会播放或覆盖已有文件。

```bash
voxcpm2 "早上好，今天想听点什么？"
voxcpm2 --list-voices
voxcpm2 "今天天气不错。" "温柔" --standard --voice "我的声音"
voxcpm2 --file 稿件.txt
voxcpm2 --file 稿件.txt --style "像讲故事一样" --long --pause 0.6 --voice "我的声音" --save 旁白.wav
printf 'Hello, world.' | voxcpm2 --file -
```

语气可以省略，也可以写在正文后或用 `--style` 指定。默认使用模型自然语气和标准质量。质量档位与界面一致：`--fast` 快速、`--standard` 标准、`--high` 高质量（也支持 `-high`）、`--extreme` 极致、`--long` 长文本。每次只选一档。`--pause` 设置换行时额外停顿的秒数（0–2，默认 0.4）。

把「我的声音」换成列表里的名称。重名时可以用第二列的 UUID。命令行只能读取在应用里保存过的声线。文本文件请用 UTF-8 编码。

## 从源码构建

界面用 SwiftUI 编写，语音合成和训练在本机的 Python 子进程里运行。`src/macOS/Learn.swift` 是学习窗口，`src/audio/render.py` 负责合成，`src/audio/processing.py` 负责转录和对齐，`src/audio/adapter.py` 是个人 LoRA 的实现。

先安装 Xcode Command Line Tools 和上面的正式版。仓库不存放大模型和 Python 运行时，构建脚本从已安装的应用复制它们，按清单核对 SHA-256；缺失的模型文件从 ModelScope 补齐。正式版不在默认位置时，用 `VOX_APP` 指向它。

```bash
git clone https://github.com/pchan-ame/VoxCPM2-Launcher.git
cd VoxCPM2-Launcher
python3 build.py --test    # 用内置样音测试，不读写个人声线库
python3 build.py           # 生成当前目录下的 VoxCPM2.app
python3 scripts/update.py  # 生成当前 1.x 累积更新包和校验文件
```

如果编译器提示找不到 `SwiftUIMacros`，且本机装有 macOS 26.5 SDK，可以运行 `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk python3 build.py`。

想单独检查语音合成或训练流程，可以在项目根目录运行 `python3 tests/voice.py VoxCPM2.app` 或 `python3 tests/training.py asr train`。

## 开源协议

VoxCPM2-Launcher 的原创代码采用 [Apache License 2.0](LICENSE)（包括 v1.0.0）。安装包里的模型和运行组件各自遵循上游许可，详见[第三方说明](licenses/NOTICES.md)。

## 致谢

感谢 [OpenBMB / VoxCPM](https://github.com/OpenBMB/VoxCPM)、[MLX Audio](https://github.com/Blaizzy/mlx-audio) 和 [mlx-community](https://huggingface.co/mlx-community)。

也感谢 [Qwen3-ASR](https://github.com/QwenLM/Qwen3-ASR) 和 [SenseVoice](https://github.com/FunAudioLLM/SenseVoice)。学习声线时，如果你没填录音原文，Qwen3-ASR 会自动转写；语音对话时，负责转写麦克风输入的是 SenseVoiceSmall。
