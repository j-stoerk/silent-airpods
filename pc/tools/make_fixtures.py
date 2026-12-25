"""Writes the numbers the iPhone app's recognizer is tested against: made-up motion plus what the Python version
makes of it. No real recordings.

    python tools/make_fixtures.py      (in the pc folder)
"""

from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from handsfree_reference import HandsFree  # noqa: E402
from silentpods.recognizer import (NONE, Model, Sample, Take, decide, dtw_many, normalise,  # noqa: E402
                                   preprocess_raw)

OUT = Path(__file__).resolve().parents[2] / "ios/SilentCore/Tests/SilentCoreTests/Fixtures/golden.json"
SHAPES = {  # word -> syllables per second and strength for each rotation axis, length in s
    "Licht an": ((3.0, 0.0, 1.5), (0.5, 0.0, 0.3), 1.6),
    "Öffne den Kalender": ((0.0, 4.0, 2.0), (0.0, 0.6, 0.2), 2.6),
}
rng = random.Random(7)


def motion(word: str | None, seconds: float, t0: float, rate: float = 50.0, pad: float = 0.0) -> list[Sample]:
    """`pad` seconds of rest around the word, all with sensor noise and slow head drift."""
    out, t = [], 0.0
    freqs, strength, _ = SHAPES.get(word, ((0, 0, 0), (0, 0, 0), 0))
    phase, drift = rng.uniform(0, 0.4), rng.uniform(0, 6)
    while t < seconds + 2 * pad:
        u = (t - pad) / seconds
        env = math.sin(math.pi * u) ** 0.5 if 0 < u < 1 else 0.0
        rot = [rng.gauss(0, 0.02) + 0.1 * math.sin(0.8 * t + drift + k)
               + env * strength[k] * math.sin(2 * math.pi * freqs[k] * u * seconds + phase) for k in range(3)]
        acc = [rng.gauss(0, 0.004) + 0.06 * env * strength[k] * math.cos(2 * math.pi * freqs[k] * u * seconds + phase)
               for k in range(3)]
        out.append(Sample(*(round(v, 5) for v in (t0 + t, *acc, *rot, 0.0, 0.0, 0.0))))
        t += rng.uniform(0.9, 1.1) / rate
    return out


def take(word: str, n: int, loc: str = "left") -> Take:
    seconds = SHAPES[word][2] * rng.uniform(0.85, 1.15) if word in SHAPES else rng.uniform(1.5, 2.5)
    return Take(word, motion(word, seconds, 100.0 * n, pad=0.3), loc, f"take-{n}", 0.0)


def main() -> None:
    takes = [take(w, i * 3 + k, "right" if i == 3 else "left")
             for i in range(5) for k, w in enumerate([*SHAPES, NONE])]
    model = Model(takes)
    queries = [take(w, 50 + i) for i, w in enumerate([*SHAPES, NONE, *SHAPES])]
    queries.append(Take("half", queries[1].samples[: len(queries[1].samples) // 3], "left", "take-half", 0.0))

    predictions = []
    for q in queries:
        x = normalise(preprocess_raw(q.samples, q.loc), model.floor)
        p = model.predict(q.samples, q.loc)
        predictions.append({"take": q.to_dict(), "distances": dtw_many(x, model.X).tolist(), "word": p.word,
                            "confidence": p.confidence, "runnerUp": p.runner_up, "accepted": bool(p.accepted)})

    # Leave one out, with the threshold (what the app shows as its score)
    score = {w: [0, 0] for w in model.labels}
    for i, word in enumerate(model.labels):
        keep = [j for j in range(len(takes)) if j != i]
        p = decide(dtw_many(model.X[i], model.X[keep]), [model.labels[j] for j in keep], model.d_ref,
                   float((model.X[i] ** 2).sum()), 0.5)
        score[word][0] += 1
        score[word][1] += (not p.accepted) if word == NONE else (p.accepted and p.word == word)

    # Hands-free: rest, a phrase, rest, the other phrase, a short twitch, rest
    stream: list[Sample] = []
    for word, seconds in ((None, 4.0), ("Licht an", 1.6), (None, 2.0), ("Öffne den Kalender", 2.6), (None, 2.0),
                          ("Licht an", 0.4), (None, 2.0)):
        stream += motion(word, seconds, stream[-1].t + 0.02 if stream else 1000.0)
    ears = HandsFree()
    for s in stream:
        ears.feed(s)

    golden = {
        "takes": [t.to_dict() for t in takes],
        "raw": {t.id: np.round(preprocess_raw(t.samples, t.loc), 12).ravel().tolist() for t in (takes[0], takes[9])},
        "floor": model.floor.tolist(),
        "reference": model.d_ref,
        "predictions": predictions,
        "score": {w: {"takes": a, "right": int(b)} for w, (a, b) in score.items()},
        "stream": [s.to_list() for s in stream],
        "segments": [[seg[0].t, seg[-1].t, len(seg)] for seg in ears.segments],
        "restLevel": ears.floor,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(golden, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"{OUT.name}: {OUT.stat().st_size // 1024} KB")
    for p in predictions:
        print(f"  {p['take']['word']:20} -> {p['word']:20} {p['confidence']:.2f} {'ok' if p['accepted'] else '-'}")
    print("  score", score, " segments", golden["segments"])


if __name__ == "__main__":
    main()
