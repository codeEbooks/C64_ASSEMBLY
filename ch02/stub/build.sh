#!/bin/sh
# Build from the project root: sh build.sh
mkdir -p build
acme --strict-segments --report build/autorun.report --vicelabels build/autorun.vs src/main.asm
