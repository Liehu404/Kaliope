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

PARTS = ("drums", "bass", "other")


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
    for name in PARTS:
        if name not in separated:
            write_progress(stems, -1, f"模型没有输出 {name}")
            return 4
        arr = separated[name].clamp(-1.0, 1.0).numpy()
        pcm = (arr.transpose(1, 0) * 32767.0).astype("<i2")
        tmp = stems / f"{name}.tmp.wav"
        sf.write(str(tmp), pcm, sr, subtype="PCM_16")
        os.replace(tmp, stems / f"{name}.wav")

    (stems / "info.json").write_text(
        json.dumps({"done": True, "model": args.model, "sources": list(separated.keys())},
                   ensure_ascii=False),
        encoding="utf-8",
    )
    write_progress(stems, 100, "完成")
    return 0


if __name__ == "__main__":
    sys.exit(main())
