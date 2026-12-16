set -eu
lua5.1 tests/planner.lua Planner.lua
lua5.1 tests/trainer-reminders.lua .
lua5.1 tests/stock-training.lua .
