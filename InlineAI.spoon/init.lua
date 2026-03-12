-- ==========================================
-- 配置区域：请替换为你自己的阿里云百炼信息
-- ==========================================
local obj = {}
obj.__index = obj

obj.name = "InlineAI"
obj.version = "1.0"
obj.author = "Kevinzjy <kevinzjy1997@gmail.com>"
obj.license = "MIT"
obj.homepage = ""

-- API configuration: can be overridden in config.lua or from ~/.hammerspoon/init.lua
obj.API_KEY = nil
obj.API_URL = "https://coding.dashscope.aliyuncs.com/v1/chat/completions"

-- 可用模型列表：默认使用列表第一个；用户在 UI 里切换后会持久化
obj.MODEL_LIST = {
    "qwen3-coder-next",
    "qwen3.5-plus",
    "qwen3-max-2026-01-23",
    "qwen3-coder-plus",
    "glm-5",
    "glm-4.7",
    "kimi-k2.5",
    "MiniMax-M2.5",
}

obj.SETTINGS_KEY_MODEL = "cursorPanel.modelName"

-- Try to load external config module: Spoons/InlineAI.spoon/config.lua
do
    local src = debug.getinfo(1, "S").source
    local baseDir = src:match("^@(.*/)")
    if baseDir then
        local cfgPath = baseDir .. "config.lua"
        local loader, err = loadfile(cfgPath)
        if loader then
            local ok, cfg = pcall(loader)
            if ok and type(cfg) == "table" then
                if type(cfg.API_KEY) == "string" and cfg.API_KEY ~= "" then
                    obj.API_KEY = cfg.API_KEY
                end
                if type(cfg.API_URL) == "string" and cfg.API_URL ~= "" then
                    obj.API_URL = cfg.API_URL
                end
            end
        end
    end
end

local function isModelAllowed(modelList, name)
    if type(name) ~= "string" or name == "" then return false end
    for _, v in ipairs(modelList or {}) do
        if v == name then return true end
    end
    return false
end

-- 声明全局变量防止被垃圾回收
obj.cursorUI = nil
obj.cursorBridge = nil
obj.currentSelectedText = ""
obj.currentAiResult = ""
obj.lastPrompt = ""
obj.currentMessages = nil
obj.currentModelName = nil

local function setPanelLevelForInputMode(isInputMode)
    if not obj.cursorUI then return end
    if isInputMode then
        -- 输入/选词阶段：尽量让输入法候选框浮在面板之上
        obj.cursorUI:level(hs.drawing.windowLevels.normal)
    else
        -- 展示结果阶段：保持置顶体验（可能会盖住候选框）
        obj.cursorUI:level(hs.drawing.windowLevels.modalPanel)
    end
end

local function injectModelOptionsIntoUI()
    if not obj.cursorUI then return end
    local safeModelData = hs.json.encode({ models = obj.MODEL_LIST, current = obj.currentModelName })
    -- Guard against running before page JS is ready.
    obj.cursorUI:evaluateJavaScript([[
        (function(){
            try {
                if (typeof setModelOptions === 'function') { setModelOptions(]] .. safeModelData .. [[); }
            } catch (e) {}
        })();
    ]])
end

-- ==========================================
-- 前端 UI (HTML + CSS 复刻 Cursor 外观)
-- ==========================================
local htmlContent = [[
<!DOCTYPE html>
<html>
<head>
    <style>
        :root {
            --bg-color: #1e1e1e; /* VS Code/Cursor 深色背景 */
            --border-color: #3c3c3c;
            --text-color: #d4d4d4;
            --highlight: #007acc;
        }
        body {
            margin: 0; padding: 20px;
            background: transparent;
            overflow: hidden;
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
            box-sizing: border-box;
        }
        .box {
            background-color: rgba(20, 20, 20, 0.97);
            border: none;
            border-radius: 10px;
            box-shadow: 0 8px 20px rgba(0, 0, 0, 0.35);
            display: flex;
            flex-direction: column;
            padding: 12px 16px;
            max-height: calc(100vh - 40px);
            box-sizing: border-box;
        }
        textarea {
            background: transparent; border: none; outline: none;
            color: white; font-size: 14px; width: 100%;
            resize: none;
            min-height: 22px;
            max-height: 120px; /* JS autosize up to this */
            overflow-y: auto; /* JS will toggle hidden/auto as needed */
            overflow-x: hidden;
            line-height: 1.4;
        }
        textarea::placeholder { color: #888; }
        
        #result-container {
            display: none;
            margin-top: 10px;
            padding-top: 10px;
            border-top: 1px solid var(--border-color);
            flex: 1;
            min-height: 0; /* allow flex child to shrink for overflow */
            flex-direction: column;
        }
        #result-text {
            color: #9cdcfe; /* 类似代码高亮的浅蓝色 */
            font-family: 'Menlo', 'Monaco', monospace; font-size: 13px;
            white-space: pre-wrap; word-wrap: break-word;
            overflow-y: auto;
            min-height: 0;
            flex: 1 1 auto;
            -webkit-user-select: text;
            user-select: text;
        }
        #prompt-text {
            color: #d4d4d4;
            font-size: 12px;
            margin-bottom: 8px;
            white-space: pre-wrap;
            word-wrap: break-word;
            flex: 0 0 auto;
            -webkit-user-select: text;
            user-select: text;
        }
        .footer {
            margin-top: 12px; font-size: 11px; color: #666;
            display: flex; justify-content: space-between;
            flex: 0 0 auto;
            align-items: center;
            gap: 12px;
        }
        .footer-left {
            display: flex;
            align-items: center;
            gap: 8px;
            min-width: 0;
        }
        .footer-right {
            display: flex;
            align-items: center;
            gap: 8px;
            flex: 0 0 auto;
        }
        select.model-select {
            -webkit-appearance: none;
            appearance: none;
            background: transparent;
            color: #9aa0a6; /* Cursor-like muted text */
            border: 1px solid transparent;
            border-radius: 6px;
            padding: 3px 22px 3px 6px;
            font-size: 11px;
            outline: none;
            max-width: 260px;
            cursor: pointer;
            background-image: url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='10' height='10' viewBox='0 0 10 10'><path fill='%239aa0a6' d='M2 3.5l3 3 3-3z'/></svg>");
            background-repeat: no-repeat;
            background-position: right 6px center;
            background-size: 10px 10px;
        }
        select.model-select:focus {
            border-color: #3c3c3c;
            color: #d4d4d4;
            background-image: url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='10' height='10' viewBox='0 0 10 10'><path fill='%23d4d4d4' d='M2 3.5l3 3 3-3z'/></svg>");
        }
        select.model-select:hover {
            border-color: #3c3c3c;
            color: #d4d4d4;
            background-image: url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='10' height='10' viewBox='0 0 10 10'><path fill='%23d4d4d4' d='M2 3.5l3 3 3-3z'/></svg>");
        }
        select.model-select:disabled {
            opacity: 0.6;
            cursor: default;
        }
        kbd {
            background: #333; border-radius: 4px; padding: 2px 6px;
            font-family: inherit; font-size: 10px; color: #ccc;
        }
    </style>
</head>
<body>
    <div class="box">
        <textarea id="promptInput" placeholder="Ask AI to edit... (e.g. 优化这段代码)" autocomplete="off" autofocus></textarea>
        
        <div id="result-container">
            <div id="prompt-text"></div>
            <div id="result-text"></div>
        </div>

        <div class="footer">
            <div class="footer-left">
                <select id="modelSelect" class="model-select" title="选择模型"></select>
            </div>
            <div class="footer-right">
                <span><kbd>Esc</kbd> 取消</span>
                <span><kbd>Enter</kbd> 发送</span>
            </div>
        </div>
    </div>

    <script>
        const input = document.getElementById('promptInput');
        const resultContainer = document.getElementById('result-container');
        const promptText = document.getElementById('prompt-text');
        const resultText = document.getElementById('result-text');
        const modelSelect = document.getElementById('modelSelect');
        let state = "input"; // 状态: input, loading, result
        let composing = false; // IME (e.g. 中文输入法) composition state

        // Tell Lua we're ready for injected data (models, etc.)
        window.addEventListener('DOMContentLoaded', () => {
            safePostMessage({action: 'uiReady'});
        });

        function autosizeTextarea() {
            // Expand to fit content up to CSS max-height; avoid showing scrollbar.
            input.style.height = 'auto';
            const cs = window.getComputedStyle(input);
            const maxH = parseFloat(cs.maxHeight) || 120;
            const full = input.scrollHeight;
            const next = Math.min(full, maxH);
            input.style.height = next + 'px';
            input.style.overflowY = (full > maxH + 1) ? 'auto' : 'hidden';
        }

        input.addEventListener('input', autosizeTextarea);
        // initial size
        setTimeout(autosizeTextarea, 0);

        input.addEventListener('compositionstart', () => { composing = true; });
        input.addEventListener('compositionend', () => { composing = false; });
        input.addEventListener('focus', () => {
            window.webkit.messageHandlers.cursorBridge.postMessage({action: 'inputMode', enabled: true});
        });
        input.addEventListener('blur', () => {
            // blur 不一定意味着用户结束输入（可能在划词复制），所以这里不强制关闭 inputMode
        });
        input.addEventListener('compositionstart', () => {
            composing = true;
            window.webkit.messageHandlers.cursorBridge.postMessage({action: 'inputMode', enabled: true});
        });
        input.addEventListener('compositionend', () => {
            composing = false;
            window.webkit.messageHandlers.cursorBridge.postMessage({action: 'inputMode', enabled: true});
        });

        function submitIfReady() {
            if (state !== "loading" && input.value.trim() !== "") {
                state = "loading";
                input.disabled = true;
                resultContainer.style.display = "flex";
                promptText.innerText = "你：" + input.value.trim();
                resultText.style.color = "#888";
                resultText.innerText = "正在生成...";
                window.webkit.messageHandlers.cursorBridge.postMessage({action: 'inputMode', enabled: false});
                window.webkit.messageHandlers.cursorBridge.postMessage({action: 'submit', prompt: input.value});
            }
        }

        // 全局快捷键：即使点击了输出区域，Esc/Enter 也仍然生效
        document.addEventListener('keydown', function(e) {
            if (e.key === 'Escape') {
                e.preventDefault();
                window.webkit.messageHandlers.cursorBridge.postMessage({action: 'close'});
            } else if (e.key === 'Enter') {
                // 关键：中文输入法选词阶段也会按 Enter，这时不要触发发送
                // e.isComposing 在多数浏览器可用；keyCode 229 是 IME 常见标记
                if (composing || e.isComposing || e.keyCode === 229) return;

                // Shift+Enter：换行（仅在输入框聚焦且未禁用时）
                if (e.shiftKey && document.activeElement === input && !input.disabled) {
                    return; // let the default newline happen
                }

                // 只有输入框有内容时，Enter 才会发送；否则不做任何事（避免误触）
                if (input.value.trim() !== "") {
                    e.preventDefault();
                    submitIfReady();
                }
            }
        });

        function safePostMessage(payload) {
            try {
                window.webkit.messageHandlers.cursorBridge.postMessage(payload);
            } catch (e) {
                // Ignore when bridge isn't ready yet
            }
        }

        // 供 Lua 注入模型列表/当前模型
        function setModelOptions(data) {
            const models = (data && data.models) ? data.models : [];
            const current = (data && data.current) ? data.current : "";

            modelSelect.innerHTML = "";
            for (const m of models) {
                const opt = document.createElement('option');
                opt.value = m;
                opt.textContent = m;
                modelSelect.appendChild(opt);
            }
            if (current) modelSelect.value = current;
        }

        modelSelect.addEventListener('change', () => {
            const v = (modelSelect.value || "").trim();
            if (!v) return;
            safePostMessage({action: 'modelChanged', model: v});
        });

        // 供 Lua 调用的函数，用于显示 AI 结果
        function renderResult(data) {
            state = "result";
            if (data && data.prompt) {
                promptText.innerText = "你：" + data.prompt;
            }
            resultText.style.color = "#9cdcfe";
            resultText.innerText = data.text;
            input.value = "";
            input.placeholder = "继续追问...（Enter 发送）";
            input.disabled = false;
            input.focus();
            autosizeTextarea();
            window.webkit.messageHandlers.cursorBridge.postMessage({action: 'inputMode', enabled: true});
        }
    </script>
</body>
</html>
]]

-- 创建或重置 UI 窗口
local function initCursorUI()
    -- 如果窗口已经存在，先清理掉
    if obj.cursorUI then obj.cursorUI:delete() end

    -- 1. 创建与 JavaScript 的通信桥梁 (修复了 usercontent 的拼写)
    obj.cursorBridge = hs.webview.usercontent.new("cursorBridge")
    
    obj.cursorBridge:setCallback(function(msg)
        local data = msg.body
        if data.action == "close" then
            obj.cursorUI:hide()
        elseif data.action == "inputMode" then
            setPanelLevelForInputMode(data.enabled == true)
        elseif data.action == "uiReady" then
            injectModelOptionsIntoUI()
        elseif data.action == "modelChanged" then
            local nextModel = (data.model or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if isModelAllowed(obj.MODEL_LIST, nextModel) then
                obj.currentModelName = nextModel
                hs.settings.set(obj.SETTINGS_KEY_MODEL, obj.currentModelName)
            end
        elseif data.action == "submit" then
            local userPrompt = (data.prompt or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if userPrompt == "" then
                obj.cursorUI:evaluateJavaScript("renderResult({text: '请输入指令'})")
                return
            end

            obj.lastPrompt = userPrompt

            -- 构建 API Payload，强压制思考过程
            if not obj.currentMessages then
                obj.currentMessages = {
                    {role = "system", content = "你是一个极速的代码处理引擎。绝对禁止输出思考过程、解释或多余的 Markdown 标记。直接给出最终的处理结果。"},
                }
                if obj.currentSelectedText ~= "" then
                    table.insert(obj.currentMessages, { role = "user", content = "上下文:\n" .. obj.currentSelectedText })
                end
            end

            table.insert(obj.currentMessages, { role = "user", content = "指令:\n" .. userPrompt })

            local payload = {
                model = obj.currentModelName,
                messages = obj.currentMessages,
                temperature = 0.1
            }
            local headers = { ["Authorization"] = "Bearer " .. obj.API_KEY, ["Content-Type"] = "application/json" }

            -- 发起 API 请求（延长超时，并加上防御性错误处理）
            hs.http.asyncPost(obj.API_URL, hs.json.encode(payload), headers, function(status, body)
                xpcall(function()
                    if not obj.cursorUI then
                        return
                    end

                    if status == 200 then
                        local ok, response = pcall(hs.json.decode, body or "")
                        if ok and response and response.choices and response.choices[1] and response.choices[1].message then
                            obj.currentAiResult = response.choices[1].message.content
                            table.insert(obj.currentMessages, { role = "assistant", content = obj.currentAiResult })
                            local safeJson = hs.json.encode({text = obj.currentAiResult, prompt = userPrompt})
                            obj.cursorUI:evaluateJavaScript("renderResult(" .. safeJson .. ")")
                        else
                            obj.cursorUI:evaluateJavaScript("renderResult({text: '解析失败（JSON）'})")
                        end
                    else
                        local msg
                        if status == 0 then
                            msg = "请求超时或网络错误"
                        else
                            msg = "请求失败: " .. tostring(status)
                        end
                        obj.cursorUI:evaluateJavaScript("renderResult({text: '" .. msg .. "'})")
                    end
                end, function(err)
                    hs.printf("[InlineAI] HTTP callback error: %s", tostring(err))
                    if obj.cursorUI then
                        obj.cursorUI:evaluateJavaScript("renderResult({text: '内部错误，请查看 Hammerspoon Console 日志'})")
                    end
                end)
            end, 60)
        end
    end)
    
    -- 2. 设置窗口大小和居中位置
    local mainScreen = hs.screen.mainScreen():frame()
    local rect = hs.geometry.rect(0, 0, 600, 450)
    rect.center = mainScreen.center
    rect.y = rect.y - 150 -- 稍微偏上一点，视觉更舒服

    -- 3. 核心修复：使用 hs.webview.new，并将通信桥梁 cursorBridge 注入进去
    obj.cursorUI = hs.webview.new(rect, {}, obj.cursorBridge)
    obj.cursorUI:allowTextEntry(true) -- 关键：默认是 false，否则表单无法输入
    obj.cursorUI:windowStyle(hs.webview.windowMasks.borderless) -- 无边框（Cursor 风格）
    obj.cursorUI:transparent(true) -- 背景透明
    obj.cursorUI:level(hs.drawing.windowLevels.normal) -- 默认先用 normal，输入法候选框更容易显示
    
    -- 4. 加载 HTML
    obj.cursorUI:html(htmlContent)
    -- 5. 兜底：即使 uiReady 消息丢了，也尝试延迟注入一次
    hs.timer.doAfter(0.15, function()
        injectModelOptionsIntoUI()
    end)
end

function obj:start()
    if not self.API_KEY or self.API_KEY == "" then
        hs.printf("[InlineAI] API_KEY is not configured. Please create config.lua with your key.")
        hs.alert.show("InlineAI: API_KEY not configured")
        return
    end

    local stored = hs.settings.get(self.SETTINGS_KEY_MODEL)
    if not isModelAllowed(self.MODEL_LIST, stored) then
        stored = self.MODEL_LIST[1]
        hs.settings.set(self.SETTINGS_KEY_MODEL, stored)
    end
    self.currentModelName = stored

    if self._hotkey then
        self._hotkey:delete()
        self._hotkey = nil
    end

    self._hotkey = hs.hotkey.bind({"alt"}, "K", nil, function()
        -- Important: show panel on key release to ensure focus works.

        -- 模拟 Cmd+C 获取选中文本
        hs.eventtap.keyStroke({"cmd"}, "c")

        hs.timer.doAfter(0.2, function()
            self.currentSelectedText = hs.pasteboard.getContents() or ""

            -- 新一轮触发时重置对话（但保留 lastPrompt 方便再次调用时自动填充）
            self.currentMessages = nil

            initCursorUI()
            self.cursorUI:show()
            self.cursorUI:bringToFront(true)
            local hsApp = hs.application.get("Hammerspoon")
            if hsApp then hsApp:activate(true) end

            -- 弹出后自动聚焦输入框，并把光标放到末尾
            local safePrompt = hs.json.encode({ value = self.lastPrompt or "" })
            self.cursorUI:evaluateJavaScript([[
                setTimeout(() => {
                    const el = document.getElementById('promptInput');
                    if (!el) return;
                    const p = (]] .. safePrompt .. [[).value || "";
                    el.value = p;
                    el.focus();
                    el.setSelectionRange(p.length, p.length);
                }, 0);
            ]])
        end)
    end)
end

function obj:stop()
    if self._hotkey then
        self._hotkey:delete()
        self._hotkey = nil
    end
    if self.cursorUI then
        self.cursorUI:hide()
    end
end

return obj