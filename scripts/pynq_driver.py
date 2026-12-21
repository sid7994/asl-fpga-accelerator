#!/usr/bin/env python3
"""
pynq_driver.py — PYNQ-Z2 driver for mlp_top_pynq
Run on the PYNQ-Z2 board (Jupyter / terminal).

Requires: pynq, numpy, mediapipe, opencv-python (on the board, or
feed pre-captured landmarks from a file for a bench test).

Overlay: mlp.bit built from Vivado Block Design with:
  - ZYNQ7 PS, FCLK_CLK0 = 100 MHz
  - mlp_top_pynq_0, AXI-Lite base 0x43C00000 (example — confirm in the
    Vivado Address Editor and set BASE below to match)
  - AXI DMA optional, not needed for MMIO path

Usage (bench test with a CSV row):
  python3 pynq_driver.py --bit mlp.bit --csv landmarks.csv --row 0

Usage (live webcam on PYNQ, if camera attached):
  python3 pynq_driver.py --bit mlp.bit --live
"""
import argparse
import time
import numpy as np

# PYNQ imports are board-only — guard them so this file can be linted off-board
try:
    from pynq import Overlay, MMIO
    HAS_PYNQ = True
except ImportError:
    HAS_PYNQ = False

BASE = 0x43C00000  # set to the Address Editor base for mlp_top_pynq_0
REG_CONTROL = 0x000
REG_STATUS  = 0x004
REG_CLASS   = 0x008
REG_LOGIT   = 0x00C
REG_COUNT   = 0x010
REG_CYCLES  = 0x014
REG_IN_BASE = 0x100

CLASSES = ['a', 'b', 'c', 'g', 'l', 'y']

def q88(x):
    q = np.round(np.asarray(x, dtype=np.float64) * 256).astype(np.int32)
    return np.clip(q, -32768, 32767).astype(np.int16)

def predict_mmio(mmio, feats_q88):
    """feats_q88: 63 int16 Q8.8 values. Returns (class_idx, logit_q88, cycles)."""
    # Write 63 inputs
    for i, v in enumerate(feats_q88):
        mmio.write(REG_IN_BASE + i*4, int(v) & 0xFFFF)
    # Start
    mmio.write(REG_CONTROL, 1)
    # Poll DONE (100 ms timeout; inference itself is a few hundred
    # cycles at 100 MHz, i.e. a few microseconds)
    t0 = time.time()
    while True:
        status = mmio.read(REG_STATUS)
        if status & 0x1:
            break
        if time.time() - t0 > 0.1:
            raise RuntimeError(f"Timeout waiting for DONE, STATUS={status:#x}")
    cls = mmio.read(REG_CLASS) & 0x7
    if cls > 5:
        raise RuntimeError(f"Invalid RESULT_CLASS={cls} (7 = no result)")
    logit_raw = mmio.read(REG_LOGIT) & 0xFFFF
    logit = logit_raw - 0x10000 if logit_raw & 0x8000 else logit_raw
    cycles = mmio.read(REG_CYCLES)
    return cls, logit, cycles

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--bit', default='mlp.bit')
    ap.add_argument('--csv', default=None)
    ap.add_argument('--row', type=int, default=0)
    ap.add_argument('--live', action='store_true')
    args = ap.parse_args()

    if not HAS_PYNQ:
        print("PYNQ not installed — this script runs on the PYNQ-Z2 board.")
        print("On the board: python3 pynq_driver.py --bit mlp.bit --csv landmarks.csv --row 0")
        return

    print(f"Loading overlay {args.bit} ...")
    ol = Overlay(args.bit)
    # IP name depends on the Block Design — adjust if different
    ip = ol.mlp_top_pynq_0
    mmio = MMIO(BASE, 0x1000)
    print("Overlay loaded. INPUT_COUNT =", mmio.read(REG_COUNT))

    if args.live:
        print("Live mode is not implemented in this script (it needs a")
        print("camera + MediaPipe landmark extraction on the board).")
        print("Use --csv for a bench test with pre-captured landmarks.")
        return

    if not args.csv:
        print("Give --csv landmarks.csv --row N for a bench test.")
        return

    import csv
    with open(args.csv, newline='') as f:
        r = list(csv.reader(f))
        row = r[1 + args.row]
        feats = np.array([float(v) for v in row[:-1]])
        label = row[-1]
    feats_q = q88(feats)
    cls, logit, cycles = predict_mmio(mmio, feats_q)
    print(f"Row {args.row} label={label} -> predicted {CLASSES[cls]} ({cls}), logit Q8.8={logit} ({logit/256:.3f}), cycles={cycles}")

if __name__ == '__main__':
    main()
