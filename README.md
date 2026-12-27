<div align="center">
  <img src="docs/icon.png" width="96" alt="VoxCPM Launcher">
  <h1>VoxCPM-Launcher</h1>
  <p>在 Mac 上用自己的声音读一段文字。</p>
  <p><a href="https://github.com/pchan-ame/VoxCPM-Launcher/releases/latest">下载 Mac 版</a> · <a href="docs/guide.md">使用手册</a> · <a href="assets/sample.wav">听听示例</a></p>
</div>

有时候只是想听听刚写好的稿子顺不顺，没必要先打开终端、配一遍 Python 环境。这个小工具把 VoxCPM2、语音识别和对齐模型都装进了一个 Mac 应用。打开它，粘贴一段话，按 **⌘↩** 就能听。

如果你跟我一样，常常要生成好几遍才挑得出满意的一条，可以一次生成三个版本，边听边切换。**只保存喜欢的那一版**，剩下的随应用退出一起清掉，下载目录里不会多出一排 WAV。

![VoxCPM2 主界面，左侧输入文字，右侧选择声线和合成设置](docs/main.png)

## 先装起来

适用于 **Apple 芯片的 Mac，macOS 14 或更高版本**。安装后约占 8.3 GiB，下载和安装时建议预留 18 GB。模型已经放在包里，所以下载有点大，装好后可以断网用。

1. 到 [Releases](https://github.com/pchan-ame/VoxCPM-Launcher/releases/latest)，展开 **Assets**，把下面 **4 个文件** 下载到同一个文件夹。保留原文件名，不用解压或手动拼接。

   ```text
   VoxCPM-Launcher-arm64.dmg
   VoxCPM-Launcher-arm64.002.dmgpart
   VoxCPM-Launcher-arm64.003.dmgpart
   VoxCPM-Launcher-arm64.004.dmgpart
   ```

2. 只需双击第一行的 **`.dmg`**，把 **VoxCPM2** 拖进 **Applications**。应用在访达里就叫 VoxCPM2。
3. 从「应用程序」打开它。想先听听效果，可以点「填入示例」，再按「生成语音」。语言自动识别，不用手动切换。

> 打不开镜像？先检查四个文件是否下齐，有没有被浏览器加上 `(1)`。也可以把 `SHA256SUMS.txt` 放在同一目录，在该目录的终端运行 `shasum -a 256 -c SHA256SUMS.txt`。GitHub 自动生成的 Source code 压缩包只有源码，不含模型。
>
> 应用使用本地签名，未经 Apple 公证。如果 macOS 提示无法验证开发者，请先核对下载来源和校验值，再前往「系统设置 → 隐私与安全性」查看该应用的打开选项。

## 换成自己的声音

点右上角的「学习声音」。第一次可以在安静的房间里读两三段试读文案，每段十几秒就够了。也可以直接拖出以前录好的素材，通过「导入录音」一次选中多个文件。长录音会在声音较轻的位置自动切段。

![录音打分、首选片段与原文校对](docs/voice.png)

点「转录并对齐」，听一遍，尤其留意人名和数字。哪里没听清，点对应的字就能从那里重听。选一段**最像你平时说话**的录音作为首选，给声线起个名字，然后点「学习并使用」。

| 想做什么 | 选哪个模式 | 怎么准备 |
| --- | --- | --- |
| 先试试看 | 快速学习 | 一段 10–20 秒的清晰录音 |
| 做一个常用声线 | 高保真 | 录 1–3 分钟，从中挑最多三段作参考 |
| 训练个人 LoRA | 深度学习 | 建议 10–30 分钟，至少两段，逐段核对原文 |

前两种模式用录音作为参考。深度学习会冻结基础模型，只训练扩散解码器的一部分参数。想听听训练有没有帮上忙，可以拿一句没读过的话，分别把 LoRA 强度设为 0 和 1 试一试。录音质量、口音和语气都会影响结果，训练轮数并非越多越好。

## 试听、保存，再下次用

![播放器里的数字按钮可切换同一次合成的多个版本](docs/compare.png)

- **换个读法**：在「质量与版本」里调步数、CFG 和版本数。先试标准档；如果语气不合适，再加一句「放慢一点，像在讲故事」。
- **保存音频**：按 **⌘S** 导出当前版本的 48 kHz 单声道 WAV。没保存的音频只在内存里，退出后无法找回。
- **保存声线**：勾选「保存声线档案」才能下次直接使用。档案保存在 `~/Library/Application Support/local.voxcpm2.studio/Voices/`，包含可反映原声的特征、首选原文和可选的 LoRA 权重。请只使用本人或已获授权的声音。

## 想改代码？

界面用 SwiftUI 写，推理和训练交给本地 Python 子进程。二者通过管道传递数据。`src/Learn.swift` 是学习窗口，`src/render.py` 负责合成，`src/processing.py` 负责转录和对齐，`src/adapter.py` 是个人 LoRA 的实现。

先安装 Xcode Command Line Tools 和上面的正式版。仓库不存放大模型和 Python 运行时，构建脚本从已安装的应用复制它们，按清单核对 SHA-256；缺失的模型文件从 ModelScope 补齐。正式版不在默认位置时，用 `VOX_APP` 指向它。

```bash
git clone https://github.com/pchan-ame/VoxCPM-Launcher.git
cd VoxCPM-Launcher
python3 build.py --test    # 使用内置合成样音测试，使用独立的应用标识
python3 build.py           # 生成当前目录下的 VoxCPM2.app
python3 scripts/package.py         # 可选：在新建的 dist 目录生成分卷和校验文件
```

## 致谢

感谢 [OpenBMB / VoxCPM](https://github.com/OpenBMB/VoxCPM)、[Qwen3-ASR](https://github.com/QwenLM/Qwen3-ASR)、[MLX Audio](https://github.com/Blaizzy/mlx-audio) 和 [mlx-community](https://huggingface.co/mlx-community)。这是一个独立的 Mac 客户端，模型和运行组件的来源见[第三方说明](licenses/NOTICES.md)。
