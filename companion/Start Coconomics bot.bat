@echo off
title Coconomics bot
cd /d "%~dp0"
if not exist node_modules\discord.js (
  echo Installing discord.js, once...
  call npm install --no-fund --no-audit
)
node coconomics-bot.js
pause
