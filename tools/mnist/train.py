#!/usr/bin/env python3
"""train.py - trains the digit network from the proposal and writes the
integer weights the benchmark runs (sw/mnist_net.h).

The network: 784 inputs (one per pixel of a 28x28 image) -> 128 hidden
neurons (ReLU) -> 10 outputs, one per digit. The answer is the largest output.

What this script does, in order:
  1. Gets 10,000 handwritten digits from the npm package "mnist" 1.1.0
     (MIT license, https://github.com/cazala/mnist). It downloads the package
     once from the npm registry into tools/mnist/download/ and checks its
     SHA-1 against the one the registry publishes.
  2. Splits them, with a fixed seed, into 8,000 for training and 2,000 held
     out for testing. The test digits are never used for training or for
     picking any setting.
  3. Trains the network in floating point (numpy only).
  4. Turns it into the integer network the benchmark runs (sw/kernels.c):
       pixel     x = round(brightness * 127), 0..127
       layer 1   h = clamp((W1 x + b1) >> shift, 0, 127)   W1: 8-bit, b1: 32-bit
       layer 2   y = W2 h + b2                             W2: 8-bit, b2: 32-bit
       answer    the index of the largest y (the first one on a tie)
     The shift is picked on the training digits.
  5. Runs that integer network here, with the same integer math as the C
     code, and prints how many test digits it gets right.
  6. Writes sw/mnist_net.h: the integer weights, plus the first 10 test
     digits with their labels and the answer this script expects for each.
     The benchmark checks its answers against those.

Run it from the top folder:  python3 tools/mnist/train.py
It needs Python 3 with numpy, and internet the first time. It is not part of
"make all": sw/mnist_net.h is checked in, so the benchmark does not need it.
"""

import hashlib
import io
import json
import os
import sys
import tarfile
import urllib.request

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(HERE))

PACKAGE_URL = "https://registry.npmjs.org/mnist/-/mnist-1.1.0.tgz"
PACKAGE_SHA1 = "b83efc6af88d8db53b196665acdb50cf524bd2ba"  # from the npm registry
PACKAGE_FILE = os.path.join(HERE, "download", "mnist-1.1.0.tgz")
HEADER_FILE = os.path.join(TOP, "sw", "mnist_net.h")

N_IN, N_HIDDEN, N_OUT = 784, 128, 10
N_TRAIN, N_TEST = 8000, 2000
N_EXPORT = 10          # test digits written into the header
SEED = 573
EPOCHS = 40
BATCH = 100
LEARNING_RATE = 1e-3
WEIGHT_DECAY = 1e-4


# ---------------------------------------------------------------------------
# 1. Data
# ---------------------------------------------------------------------------

def get_package():
    if not os.path.exists(PACKAGE_FILE):
        os.makedirs(os.path.dirname(PACKAGE_FILE), exist_ok=True)
        print(f"Downloading {PACKAGE_URL}")
        with urllib.request.urlopen(PACKAGE_URL) as r:
            data = r.read()
        with open(PACKAGE_FILE, "wb") as f:
            f.write(data)
    with open(PACKAGE_FILE, "rb") as f:
        data = f.read()
    sha1 = hashlib.sha1(data).hexdigest()
    if sha1 != PACKAGE_SHA1:
        sys.exit(f"{PACKAGE_FILE} has SHA-1 {sha1}, expected {PACKAGE_SHA1}. "
                 "Delete it and run again.")
    return data


def load_digits():
    """Returns pixels (N x 784, brightness 0..1) and labels (N)."""
    tar = tarfile.open(fileobj=io.BytesIO(get_package()), mode="r:gz")
    images, labels = [], []
    for digit in range(10):
        member = tar.extractfile(f"package/src/digits/{digit}.json")
        flat = np.array(json.load(member)["data"], dtype=np.float64)
        rows = flat.reshape(-1, N_IN)
        images.append(rows)
        labels.append(np.full(len(rows), digit))
    return np.concatenate(images), np.concatenate(labels)


def to_pixels(brightness):
    """Brightness 0..1 -> the benchmark's 8-bit pixels, 0..127."""
    return np.round(brightness * 127).astype(np.int64)


# ---------------------------------------------------------------------------
# 3. Training (floating point)
# ---------------------------------------------------------------------------

def train(x, y, rng):
    """x: N x 784 (0..1), y: N labels. Returns W1, b1, W2, b2."""
    W1 = rng.normal(0, np.sqrt(2 / N_IN), (N_HIDDEN, N_IN))
    b1 = np.zeros(N_HIDDEN)
    W2 = rng.normal(0, np.sqrt(2 / N_HIDDEN), (N_OUT, N_HIDDEN))
    b2 = np.zeros(N_OUT)
    params = [W1, b1, W2, b2]
    m = [np.zeros_like(p) for p in params]   # Adam state
    v = [np.zeros_like(p) for p in params]
    step = 0
    onehot = np.eye(N_OUT)[y]

    for epoch in range(EPOCHS):
        order = rng.permutation(len(x))
        for start in range(0, len(x), BATCH):
            idx = order[start:start + BATCH]
            xb, tb = x[idx], onehot[idx]
            # forward
            z1 = xb @ W1.T + b1
            h = np.maximum(z1, 0)
            z2 = h @ W2.T + b2
            z2 -= z2.max(axis=1, keepdims=True)
            p = np.exp(z2)
            p /= p.sum(axis=1, keepdims=True)
            # backward (softmax cross-entropy)
            d2 = (p - tb) / len(idx)
            gW2 = d2.T @ h + WEIGHT_DECAY * W2
            gb2 = d2.sum(axis=0)
            d1 = (d2 @ W2) * (z1 > 0)
            gW1 = d1.T @ xb + WEIGHT_DECAY * W1
            gb1 = d1.sum(axis=0)
            # Adam
            step += 1
            for i, g in enumerate([gW1, gb1, gW2, gb2]):
                m[i] = 0.9 * m[i] + 0.1 * g
                v[i] = 0.999 * v[i] + 0.001 * g * g
                mhat = m[i] / (1 - 0.9 ** step)
                vhat = v[i] / (1 - 0.999 ** step)
                params[i] -= LEARNING_RATE * mhat / (np.sqrt(vhat) + 1e-8)
    return W1, b1, W2, b2


def float_predict(net, x):
    W1, b1, W2, b2 = net
    h = np.maximum(x @ W1.T + b1, 0)
    return np.argmax(h @ W2.T + b2, axis=1)


# ---------------------------------------------------------------------------
# 4. Integer network, same math as sw/kernels.c
# ---------------------------------------------------------------------------

def int_hidden(qnet, xq):
    W1q, b1q, _, _, shift = qnet
    v = (xq @ W1q.T + b1q) >> shift          # arithmetic shift, like C on RISC-V
    return np.clip(v, 0, 127)


def int_outputs(qnet, xq):
    _, _, W2q, b2q, _ = qnet
    return int_hidden(qnet, xq) @ W2q.T + b2q


def int_predict(qnet, xq):
    return np.argmax(int_outputs(qnet, xq), axis=1)   # first largest, like C


def quantize(net, xq_train, y_train):
    """Float network -> integer network. Returns (W1q, b1q, W2q, b2q, shift)."""
    W1, b1, W2, b2 = net
    s1 = np.abs(W1).max() / 127              # one scale per layer
    s2 = np.abs(W2).max() / 127
    W1q = np.round(W1 / s1).astype(np.int64)
    W2q = np.round(W2 / s2).astype(np.int64)
    # W1q . xq is about (W1 . x) * 127 / s1, so b1 gets the same scale.
    b1q = np.round(b1 * 127 / s1).astype(np.int64)

    best = None
    for shift in range(0, 20):
        # After the shift, one unit of h stands for 2^shift * s1 / 127.
        h_scale = (2 ** shift) * s1 / 127
        b2q = np.round(b2 / (s2 * h_scale)).astype(np.int64)
        qnet = (W1q, b1q, W2q, b2q, shift)
        right = int(np.sum(int_predict(qnet, xq_train) == y_train))
        if best is None or right > best[0]:
            best = (right, qnet)
    return best[1]


# ---------------------------------------------------------------------------
# 6. The header
# ---------------------------------------------------------------------------

def c_array(ctype, name, values, per_line, size_expr, aligned):
    attr = " __attribute__((aligned(8)))" if aligned else ""
    lines = [f"static const {ctype} {name}[{size_expr}]{attr} = {{"]
    values = [int(v) for v in np.asarray(values).ravel()]
    for i in range(0, len(values), per_line):
        lines.append("    " + ", ".join(str(v) for v in values[i:i + per_line]) + ",")
    lines.append("};")
    return "\n".join(lines)


def write_header(qnet, xq_export, labels, expected, summary):
    W1q, b1q, W2q, b2q, shift = qnet
    for name, a, lo, hi in [("W1", W1q, -128, 127), ("W2", W2q, -128, 127),
                            ("pixels", xq_export, 0, 127)]:
        assert a.min() >= lo and a.max() <= hi, name
    for name, a in [("b1", b1q), ("b2", b2q)]:
        assert np.abs(a).max() < 2 ** 31, name

    parts = [
        "// mnist_net.h - the trained digit network the benchmark runs.",
        "// Made by tools/mnist/train.py; do not edit by hand.",
        "//",
        "// 784 inputs (28x28 pixels, 0..127) -> 128 hidden (ReLU) -> 10 outputs.",
        "// Trained on 8,000 handwritten digits from the npm package \"mnist\" 1.1.0",
        "// (MIT license, https://github.com/cazala/mnist).",
    ] + [f"// {line}" for line in summary] + [
        "//",
        f"// mnist_images holds the first {N_EXPORT} of the held-out test digits;",
        "// mnist_expected is the answer train.py's integer network gives for each.",
        "",
        "#ifndef MNIST_NET_H",
        "#define MNIST_NET_H",
        "",
        "#include <stdint.h>",
        "#include \"kernels.h\"",
        "",
        f"#define MNIST_SHIFT {shift}",
        f"#define MNIST_N_IMAGES {N_EXPORT}",
        "",
        c_array("int8_t", "mnist_w1", W1q, 28, "MLP_HIDDEN * MLP_IN", True),
        "",
        c_array("int32_t", "mnist_b1", b1q, 8, "MLP_HIDDEN", False),
        "",
        c_array("int8_t", "mnist_w2", W2q, 32, "MLP_OUT * MLP_HIDDEN", True),
        "",
        c_array("int32_t", "mnist_b2", b2q, 10, "MLP_OUT", False),
        "",
        c_array("int8_t", "mnist_images", xq_export, 28, "MNIST_N_IMAGES * MLP_IN", True),
        "",
        c_array("uint8_t", "mnist_labels", labels, N_EXPORT, "MNIST_N_IMAGES", False),
        "",
        c_array("uint8_t", "mnist_expected", expected, N_EXPORT, "MNIST_N_IMAGES", False),
        "",
        "#endif",
        "",
    ]
    with open(HEADER_FILE, "w") as f:
        f.write("\n".join(parts))


# ---------------------------------------------------------------------------

def main():
    rng = np.random.default_rng(SEED)
    brightness, labels = load_digits()
    print(f"Loaded {len(labels)} digits")
    order = rng.permutation(len(labels))
    train_idx, test_idx = order[:N_TRAIN], order[N_TRAIN:N_TRAIN + N_TEST]

    # Train on the same 0..127 pixel values the integer network sees.
    xq = to_pixels(brightness)
    x = xq / 127.0
    net = train(x[train_idx], labels[train_idx], rng)

    float_right = int(np.sum(float_predict(net, x[test_idx]) == labels[test_idx]))
    qnet = quantize(net, xq[train_idx], labels[train_idx])
    int_test = int_predict(qnet, xq[test_idx])
    int_right = int(np.sum(int_test == labels[test_idx]))
    int_train_right = int(np.sum(int_predict(qnet, xq[train_idx]) == labels[train_idx]))
    agree = int(np.sum(int_test == float_predict(net, x[test_idx])))

    # How often the hidden values hit the top of their range (127).
    hidden = int_hidden(qnet, xq[train_idx])
    clipped = float(np.mean(hidden == 127)) * 100

    summary = [
        f"Held-out test digits right: integer network {int_right} of {N_TEST} "
        f"({100 * int_right / N_TEST:.1f}%), floating point {float_right} of {N_TEST} "
        f"({100 * float_right / N_TEST:.1f}%).",
        f"Training digits right (integer network): {int_train_right} of {N_TRAIN}.",
        f"The integer and floating-point networks give the same answer on "
        f"{agree} of {N_TEST} test digits.",
        f"Shift: {qnet[4]}. Hidden values at 127 (the top of the range): "
        f"{clipped:.2f}% of all hidden values on the training digits.",
    ]
    for line in summary:
        print(line)

    export = test_idx[:N_EXPORT]
    expected = int_predict(qnet, xq[export])
    write_header(qnet, xq[export], labels[export], expected, summary)
    print(f"First {N_EXPORT} test digits: labels {[int(v) for v in labels[export]]}, "
          f"integer network says {[int(v) for v in expected]}")
    print(f"Wrote {os.path.relpath(HEADER_FILE, TOP)}. Run \"make clean\" before the next "
          "\"make\", so the benchmark is built again with it.")


if __name__ == "__main__":
    main()
