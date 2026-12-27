require "./vtutil/vt"

# A headless terminal: a screen driven by method calls, and an emulator that
# reads the escape sequences of programs into those calls.
#
# `require "vtutil"` loads all of it, `require "vtutil/term"` only
# `VTUtil::Terminal`, `require "vtutil/base"` only cells, colors and keys.
module VTUtil
end
