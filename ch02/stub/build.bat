@echo off
rem Build from the project root: build.bat
if not exist build mkdir build
acme --strict-segments --report build/autorun.report --vicelabels build/autorun.vs src/main.asm
