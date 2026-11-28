@echo off
rem Build from the project root: build.bat
if not exist build mkdir build
acme --strict-segments --report build/chapter02.report --vicelabels build/chapter02.vs src/main.asm
