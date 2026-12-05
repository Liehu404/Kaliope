"""把一首歌分离成 鼓 / 贝斯 / 其他 三条音轨，供 Kaliope 标谱按轨试听。

由游戏在导入后后台调用（也可以手动跑）。依赖 demucs 4.x：

    pip install demucs

用法：
    python separate_song.py --audio <audio.mp3> --out <user://songs/<id> 的全局路径>

输出：
    <out>/stems/drums.wav   <out>/stems/bass.wav   <out>/stems/other.wav
    <out>/stems/progress    每完成一段写一次进度（0-100），结束时写 done
    <out>/stems/info.json   {"done": true, "model": ..., "sources": [...]}

首次运行会下载 htdemucs 权重（约 80 MB）到 ~/.cache/torch/hub/checkpoints。
"""

import argparse
import json
import os
import sys
import tempfile
from pathlib import Path

# vocals 不参与判定，但游玩/标谱都要一直听得到人声
PARTS = ("vocals", "drums", "bass", "other")


def estimate_bpm(mono, sr, seconds=8.0):
    """起音包络自相关估 BPM。

    把歌切成 seconds 秒一段，每段的起音序列各自自相关，取 30–80 帧
    （0.3–0.8 秒，对应 75–200 BPM）里最强的那个峰；所有段的 BPM 取中位数。
    短于 5 秒的片段估不准，直接返回 0。
    """
    import numpy as np
    hop = max(1, int(sr * 0.01))
    seg = max(1, int(seconds * 100))
    if len(mono) // hop < 500:
        return 0.0
    vals = []
    for s0 in range(0, len(mono) // hop - seg + 1, seg):
        chunk = mono[s0 * hop:(s0 + seg) * hop]
        rms = np.sqrt(np.add.reduceat(chunk ** 2, np.arange(0, seg * hop, hop)) / hop)
        onset = np.maximum(0.0, np.diff(rms, prepend=rms[0]))
        onset -= onset.mean()
        best_lag, best = 0, -1.0
        for lag in range(30, 81):
            acc = float(np.dot(onset[:seg - lag], onset[lag:]))
            if acc > best:
                best, best_lag = acc, lag
        if best_lag > 0:
            vals.append(6000.0 / best_lag)
    if not vals:
        return 0.0
    vals.sort()
    bpm = vals[len(vals) // 2]
    while bpm > 180.0:                         # 180 以上折回一倍
        bpm /= 2.0
    return bpm


def write_ogg(path: Path, mono_f32, sr: int) -> bool:
    """整轨 demo 用 Vorbis 代替 PCM wav：体积小、Godot 初始化快（不必整体解码）。

    需要带 libvorbis 的 ffmpeg（PATH 中）。没有 ffmpeg 时返回 False，调用方退回 wav。
    """
    import shutil
    import subprocess
    import tempfile
    import wave

    import numpy as np

    ff = _ffmpeg_path()
    if ff is None:
        return False
    pcm = (np.clip(mono_f32, -1.0, 1.0) * 32767.0).astype("<i2")
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        tmp_wav = tmp.name
    try:
        with wave.open(tmp_wav, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(sr)
            w.writeframes(pcm.tobytes())
        subprocess.run([ff, "-y", "-loglevel", "error", "-i", tmp_wav,
                        "-c:a", "libvorbis", "-q:a", "6", str(path)], check=True)
    except Exception:  # noqa: BLE001
        path.unlink(missing_ok=True)
        return False
    finally:
        os.unlink(tmp_wav)
    return True


def _ffmpeg_path():
    """先找 PATH 上的 ffmpeg；找不到时退回 imageio_ffmpeg 自带的那个。"""
    import shutil
    ff = shutil.which("ffmpeg")
    if ff:
        return ff
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:  # noqa: BLE001
        return None


def write_progress(stems: Path, pct: int, note: str = "") -> None:
    tmp = stems / "progress.tmp"
    tmp.write_text(json.dumps({"pct": pct, "note": note}), encoding="utf-8")
    os.replace(tmp, stems / "progress")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--audio", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--model", default="htdemucs")
    ap.add_argument("--device", default="cpu")
    args = ap.parse_args()

    out = Path(args.out)
    stems = out / "stems"
    stems.mkdir(parents=True, exist_ok=True)
    (stems / "info.json").unlink(missing_ok=True)
    write_progress(stems, 0, "加载模型")

    try:
        import soundfile as sf
        from demucs.api import Separator
    except Exception as e:  # noqa: BLE001
        write_progress(stems, -1, f"缺少 demucs / torch：{e}")
        print(f"ERROR: {e}", file=sys.stderr)
        return 2

    try:
        sep = Separator(model=args.model, device=args.device, progress=False)
    except Exception as e:  # noqa: BLE001
        write_progress(stems, -1, f"加载模型失败：{e}")
        print(f"ERROR: {e}", file=sys.stderr)
        return 2
    write_progress(stems, 3, "分离中")

    # demucs 4 的进度回调每段收到 {"state": {"segment_offset": 样例, ...},
    # "audio_length": 总样例数, "model_idx_in_bag": 0}
    def cb(data):
        try:
            state = data.get("state", {})
            done = float(state.get("segment_offset", 0))
            total = float(data.get("audio_length") or 0) or 1.0
            pct = int(min(90.0, 5.0 + 85.0 * done / total))
            write_progress(stems, max(5, pct), "分离中")
        except Exception:  # noqa: BLE001
            pass

    sep.update_parameter(callback=cb)
    try:
        origin, separated = sep.separate_audio_file(Path(args.audio))
    except Exception as e:  # noqa: BLE001
        write_progress(stems, -1, f"分离失败：{e}")
        print(f"ERROR: {e}", file=sys.stderr)
        return 3

    sr = sep.samplerate
    write_progress(stems, 92, "写出音轨")
    written = []
    for name in PARTS:
        if name not in separated:
            if name == "vocals":
                continue          # 模型没有 vocals 时不影响挖空/演奏
            write_progress(stems, -1, f"模型没有输出 {name}")
            return 4
        written.append(name)
        arr = separated[name].clamp(-1.0, 1.0).numpy()
        mono = arr.mean(axis=0) if arr.ndim > 1 else arr
        # 音频播放用 ogg（初始化快）。只有可判定的三轨保留 PCM wav 给挖空用；
        # 人声只播放、不挖空，存 wav 只会白白多占几十 MB。
        if name != "vocals":
            sf.write(str(stems / f"{name}.wav"), (arr.transpose(1, 0) * 32767.0).astype("<i2"),
                     sr, subtype="PCM_16")
        if not write_ogg(stems / f"{name}.ogg", mono, sr):
            (stems / f"{name}.wav").unlink(missing_ok=True)

    write_progress(stems, 96, "测速")
    try:
        _, drums_data = sf.read(str(stems / "drums.wav" if (stems / "drums.wav").exists() else stems / "drums.ogg"), dtype="float32")
        mono = drums_data.mean(axis=1) if drums_data.ndim > 1 else drums_data
        bpm = estimate_bpm(mono, sr)
    except Exception:  # noqa: BLE001
        bpm = 0.0
    # 重跑时沿用之前测得的 BPM：自动测速只在这首歌还没有 BPM 时才用
    prev: dict = {}
    try:
        prev = json.loads((stems / "info.json").read_text(encoding="utf-8")) or {}
    except Exception:  # noqa: BLE001
        prev = {}
    if bpm <= 0.0 and float(prev.get("bpm", 0.0) or 0.0) > 0.0:
        bpm = float(prev["bpm"])

    (stems / "info.json").write_text(
        json.dumps({"done": True, "model": args.model, "sources": written,
                    "bpm": bpm}, ensure_ascii=False),
        encoding="utf-8",
    )
    write_progress(stems, 100, "完成")
    return 0


def convert_existing(out_dir: str) -> int:
    """把旧版分轨（PCM wav）转成 ogg，不改谱面。用法：
    python separate_song.py --convert <user://songs/<id> 的全局路径>
    """
    import numpy as np
    import soundfile as sf
    stems = Path(out_dir) / "stems"
    for name in PARTS:
        wav = stems / f"{name}.wav"
        if wav.exists() and not (stems / f"{name}.ogg").exists():
            data, sr = sf.read(str(wav), dtype="float32")
            mono = data.mean(axis=1) if data.ndim > 1 else data
            if write_ogg(stems / f"{name}.ogg", mono, sr):
                wav.unlink()
    return 0


if __name__ == "__main__":
    if "--convert" in sys.argv:
        sys.exit(convert_existing(sys.argv[sys.argv.index("--convert") + 1]))
    sys.exit(main())
