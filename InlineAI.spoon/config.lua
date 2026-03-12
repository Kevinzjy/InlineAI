local M = {}

-- InlineAI Spoon configuration
-- This file lives next to init.lua inside InlineAI.spoon, so it travels
-- together with the Spoon and keeps secrets out of your main init.lua.

M.API_KEY = "YOUR_DASHSCOPE_API_KEY"
M.API_URL = "https://coding.dashscope.aliyuncs.com/v1/chat/completions"

return M

