#!/bin/sh
# Build from the project root: sh build.sh
mkdir -p build
acme --strict-segments --report build/sweep.report --vicelabels build/sweep.vs src/main.asm
