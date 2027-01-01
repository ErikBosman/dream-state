#!/bin/sh
# one network from text to 8 bits:  16mb/tools/pipeline.sh 11-animals WORKDIR [million word pieces] [start from]
# PYTHON chooses the interpreter (it needs numpy and torch)
set -e
H=$(cd "$(dirname "$0")/.." && pwd); N=$1; D=$2/$N; P=${PYTHON:-python3}; mkdir -p "$D"
$P "$H/tools/gen.py" "$H/texts/$N.txt" "$D/train.txt" ${CHARS:-8000000} 1
$P "$H/tools/gen.py" "$H/texts/$N.txt" "$D/val.txt" 400000 777
$P "$H/../tools/tok.py" build "$D/train.txt" "$D/vocab.json"
$P "$H/../tools/tok.py" encode "$D/vocab.json" "$D/train.txt" "$D/train.npy"
$P "$H/../tools/tok.py" encode "$D/vocab.json" "$D/val.txt" "$D/val.npy"
$P "$H/tools/train.py" "$D" ${3:-40} $4
$P "$H/../tools/intmodel.py" export "$D/float.pt" "$D/vocab.json" "$D/model"
$P "$H/../tools/intmodel.py" eval "$D/model" "$D/vocab.json" "$D/val.npy"
echo "$N ready"
