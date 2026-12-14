@echo off
title Coconomics bot
cd /d "%~dp0"
if not exist node_modules\discord.js (
  echo Installing discord.js, once...
  call npm install --no-fund --no-audit
)
echo.
echo  Leave this window open. Don't click inside it: Windows pauses a program while text in its window is selected.
echo.
node coconomics-bot.js
pause
