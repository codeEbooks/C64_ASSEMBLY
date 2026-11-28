#!/bin/sh
# Build from the project root: sh build.sh
mkdir -p build
acme --strict-segments --report build/chapter02.report --vicelabels build/chapter02.vs src/main.asm
