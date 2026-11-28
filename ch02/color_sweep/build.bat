@echo off
rem Build from the project root: build.bat
if not exist build mkdir build
acme --strict-segments --report build/sweep.report --vicelabels build/sweep.vs src/main.asm
