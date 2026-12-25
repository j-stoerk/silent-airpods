"""Reference for the iPhone app's hands-free listening (ios/SilentCore/Sources/SilentCore/Segmenter.swift).

The PC version's automatic mode stops after 4 s, but a phrase like "Spiele Lieblingssongs auf Spotify" takes 4 to 5 s
to mouth. This one follows only the jaw-speed part of the rotation (above 1.5 Hz), so slow head drift does not
count. make_fixtures.py uses it to check that the Swift version cuts the same takes.
"""

from __future__ import annotations

import math
import statistics

import numpy as np

from silentpods.recognizer import Sample, _butter_highpass2

B, A = _butter_highpass2(1.5)


class HandsFree:
    SMOOTHING = 0.25
    WARMUP = 0.5
    CALIBRATION = 2.0
    START_RATIO = 1.5
    END_RATIO = 1.3
    ATTACK = 0.12
    HANGOVER = 0.6
    TAIL = 0.3
    PRE_ROLL = 0.5
    MIN_ACTIVE = 1.0
    MAX_LENGTH = 7.5
    MIN_FLOOR = 0.01

    def __init__(self) -> None:
        self.floor: float | None = None
        self.segments: list[list[Sample]] = []
        self._last_t: float | None = None
        self._reset()

    def _reset(self) -> None:
        self._z = np.zeros((2, 3))
        self.level = 0.0
        self._warm = 0.0
        self._cal: list[float] = []
        self._cal_time = 0.0
        self._above = self._below = 0.0
        self._pre: list[Sample] = []
        self._buf: list[Sample] | None = None
        self._start = 0.0

    def feed(self, s: Sample) -> None:
        if self._last_t is not None and not 0 < s.t - self._last_t <= 0.5:
            self._reset()
            self._last_t = None
        dt = 0.02 if self._last_t is None else min(s.t - self._last_t, 0.1)
        self._last_t = s.t
        x = np.array([s.rx, s.ry, s.rz])
        y = B[0] * x + self._z[0]
        self._z = np.stack([B[1] * x + self._z[1] - A[1] * y, B[2] * x - A[2] * y])
        self.level += (math.sqrt(float((y * y).sum())) - self.level) * (1 - math.exp(-dt / self.SMOOTHING))
        self._pre.append(s)
        while self._pre[0].t < s.t - self.PRE_ROLL:
            self._pre.pop(0)
        if self._warm < self.WARMUP:
            self._warm += dt
            return
        if self.floor is None:
            self._cal.append(self.level)
            self._cal_time += dt
            if self._cal_time >= self.CALIBRATION:
                self.floor = max(statistics.median(self._cal), self.MIN_FLOOR)
                self._cal, self._cal_time = [], 0.0
            return
        ratio = self.level / self.floor
        if self._buf is None:
            if ratio > self.START_RATIO:
                self._above += dt
            else:
                self._above = 0.0
                self.floor = max(self.floor + (self.level - self.floor) * dt / 10, self.MIN_FLOOR)
            if self._above >= self.ATTACK:
                self._buf, self._start, self._below = list(self._pre), s.t, 0.0
            return
        self._buf.append(s)
        self._below = self._below + dt if ratio < self.END_RATIO else 0.0
        length = s.t - self._start
        quiet, too_long = self._below >= self.HANGOVER, length > self.MAX_LENGTH
        if not quiet and not too_long:
            return
        end = s.t - (self.HANGOVER - self.TAIL if quiet else 0.0)
        segment = [v for v in self._buf if v.t <= end]
        active = length - self._below
        self._buf, self._above = None, 0.0
        if too_long:
            self.floor = None  # the resting level was measured too low: measure again
        elif active >= self.MIN_ACTIVE:
            self.segments.append(segment)
