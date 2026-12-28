# 许可与第三方说明

Copyright 2026 pchan-ame

VoxCPM2-Launcher 的原创代码采用 Apache License 2.0。协议全文见源码根目录或安装镜像中的 `LICENSE`。第三方模型与软件各自遵循上游许可。

VoxCPM2-Launcher 是独立的 macOS 图形界面，与下列模型和工具的作者没有官方隶属关系。

安装镜像包含以下由 mlx-community 转换的 BF16 模型，均采用 Apache License 2.0。本项目按清单原样分发转换后的权重，保留各模型的 README；个人 LoRA 仅在本机按需训练和加载。

- OpenBMB · [VoxCPM2](https://huggingface.co/openbmb/VoxCPM2) / [MLX 版本](https://huggingface.co/mlx-community/VoxCPM2-bf16)
- Qwen Team · [Qwen3-ASR](https://github.com/QwenLM/Qwen3-ASR) / [ASR](https://huggingface.co/mlx-community/Qwen3-ASR-0.6B-bf16) / [ForcedAligner](https://huggingface.co/mlx-community/Qwen3-ForcedAligner-0.6B-bf16)

应用内置 Python、MLX、MLX Audio 等运行组件。随附许可和版权说明位于 VoxCPM2.app/Contents/Resources/runtime/lib/python3.15/LICENSE.txt 和 site-packages 下各软件包及其 dist-info 目录中。各组件遵循各自的许可。

## 语音对话

- [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) · SherpaONNX.txt
- [ONNX Runtime](https://github.com/microsoft/onnxruntime) · ONNXRuntime.txt
- [Silero VAD](https://github.com/snakers4/silero-vad) · SileroVAD.txt
- [SenseVoiceSmall](https://huggingface.co/FunAudioLLM/SenseVoiceSmall) 随应用内置，模型来源和说明见 Contents/Resources/SenseVoiceSmall 目录中的 LICENSE、README.md。
