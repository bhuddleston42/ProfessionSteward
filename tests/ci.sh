set -eu
lua5.1 tests/planner.lua Planner.lua
lua5.1 tests/trainer-reminders.lua .
lua5.1 tests/broker.lua .
lua5.1 tests/material-badges.lua .
lua5.1 tests/stock-training.lua .
lua5.1 tests/training-supplies.lua .
lua5.1 tests/learned-training.lua .
lua5.1 tests/tailoring.lua .
lua5.1 tests/window.lua .
