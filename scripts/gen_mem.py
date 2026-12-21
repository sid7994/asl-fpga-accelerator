#!/usr/bin/env python3
"""
gen_mem.py — Convert a trained model.pkl (sklearn MLP) to Q8.8 .mem files
for the RTL weight arrays, and generate a golden test vector.

Usage:
  python3 scripts/gen_mem.py --model model.pkl --csv landmarks.csv --out tb/ --sample 0

Weights are quantized: q = clip(round(w * 256), -32768, 32767), stored as
16-bit hex (two's complement, 4 hex digits).
Order:
  w1.mem: out-major, w1[out*63+in]  (32*63 = 2016 entries)
  b1.mem: 32 entries
  w2.mem: out-major, w2[out*32+in]  (16*32 = 512)
  b2.mem: 16 entries
  w3.mem: out-major, w3[out*16+in]  (6*16 = 96)
  b3.mem: 6 entries
  golden_in.mem: 63 Q8.8 inputs from one CSV row (already normalized)

Weights provenance: the .mem files committed in tb/ were generated
from an earlier trained model and are kept as simulation test
fixtures. The accuracy figures quoted for this project (98.4% float
vs 97.9% Q8.8 RTL on 1,801 vectors) were measured on a later trained
model that is not committed to this repository. Regenerate the .mem
files from that model's model.pkl with this script before using the
weights for a board build or quoting accuracy for a specific build.
This script works with any 63-32-16-6 model in the format above.
"""
import argparse, pickle, csv
import numpy as np

def q88(x):
    q = np.round(np.asarray(x, dtype=np.float64) * 256).astype(np.int32)
    q = np.clip(q, -32768, 32767).astype(np.int16)
    return q

def write_mem(path, arr):
    arr = np.asarray(arr).flatten()
    with open(path, 'w') as f:
        for v in arr:
            # unsigned 16-bit hex
            f.write(f"{int(v) & 0xFFFF:04x}\n")

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--model', required=True)
    ap.add_argument('--csv', required=False, default=None)
    ap.add_argument('--out', default='tb')
    ap.add_argument('--sample', type=int, default=0)
    args = ap.parse_args()

    import os
    os.makedirs(args.out, exist_ok=True)
    with open(args.model, 'rb') as f:
        m = pickle.load(f)
    coefs, intercepts, classes = m['coefs'], m['intercepts'], m['classes']
    print(f"Classes: {list(classes)}")
    print(f"Shapes: {[c.shape for c in coefs]}")
    assert coefs[0].shape == (63, 32), f"w1 shape {coefs[0].shape} != (63,32)"
    assert coefs[1].shape == (32, 16)
    assert coefs[2].shape == (16, len(classes))

    # sklearn stores W as [in, out]; RTL wants [out, in]
    w1 = q88(coefs[0].T)
    b1 = q88(intercepts[0])
    w2 = q88(coefs[1].T)
    b2 = q88(intercepts[1])
    w3 = q88(coefs[2].T)
    b3 = q88(intercepts[2])

    write_mem(f"{args.out}/w1.mem", w1)
    write_mem(f"{args.out}/b1.mem", b1)
    write_mem(f"{args.out}/w2.mem", w2)
    write_mem(f"{args.out}/b2.mem", b2)
    write_mem(f"{args.out}/w3.mem", w3)
    write_mem(f"{args.out}/b3.mem", b3)
    print(f"Wrote w1/b1/w2/b2/w3/b3 .mem to {args.out}/")

    if args.csv:
        # The CSV is expected to hold already-normalized wrist-centred
        # floats in [-1,1]; they are quantized directly. Raw landmark
        # coordinates must be normalized before use.
        rows = []
        with open(args.csv, newline='') as f:
            r = csv.reader(f)
            header = next(r)
            for row in r:
                rows.append(row)
        row = rows[args.sample]
        feats = np.array([float(v) for v in row[:-1]], dtype=np.float64)
        label = row[-1]
        q = q88(feats)
        write_mem(f"{args.out}/golden_in.mem", q)
        print(f"Golden sample {args.sample}: label={label} -> golden_in.mem")
        # Python reference prediction (float, for comparison)
        def relu(x): return np.maximum(x, 0)
        h1 = relu(feats @ coefs[0] + intercepts[0])
        h2 = relu(h1 @ coefs[1] + intercepts[1])
        out = h2 @ coefs[2] + intercepts[2]
        pred = classes[int(np.argmax(out))]
        print(f"Python float prediction: {pred} (logits {out})")

if __name__ == '__main__':
    main()
