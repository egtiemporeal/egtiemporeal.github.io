@echo off
cd /d D:\eg-tiempo-real
start "" http://localhost:8097
python -m http.server 8097
