## InlineAI Hammerspoon 插件

InlineAI 是一个在 macOS 上运行的 **Hammerspoon Spoon**，提供类似 Cursor / VS Code 内联 AI 的体验：  
通过全局快捷键 `alt + K` 抓取当前选中文本，在屏幕中央弹出一个快速对话面板，把代码和指令发送到阿里云百炼（DashScope）等模型进行处理，并在同一面板里查看结果、继续追问。

### 1. 使用说明

1. **选中任意文本**（可选）
2. **按 `⌥K` 唤醒对话框** — 选中文本自动作为上下文
3. **在对话框中输入指令**，例如：
   - `优化这段代码`
   - `解释这段代码的作用`
   - `帮我写单元测试`

![输入示例](./input.png)

4. **按 `Enter` 发送**，模型回复会显示在下方

![结果示例](./demo.png)

5. **继续输入**可进行多轮对话

### 2. 切换模型

目前默认使用百炼 coding plan，推荐使用 `qwen3-coder-next` 模型以实现快速响应

点击面板**左下角下拉框**，可以切换使用模型:

- `qwen3-coder-next`
- `qwen3.5-plus`
- …（其他内置模型）

选择后会自动保存，下次默认使用切换后的模型。

### 3. 安装说明

#### 前置依赖

- **操作系统**：macOS
- **Hammerspoon**：已安装并允许访问辅助功能  
  下载与文档参考 `https://www.hammerspoon.org/`
- **网络环境**：可以访问你配置的大模型服务（默认示例为阿里云百炼 DashScope 接口）

#### 安装 InlineAI 插件

1. **克隆仓库**

```bash
git clone https://github.com/Kevinzjy/InlineAI.git
cd InlineAI
```

2. 配置 API Key

修改 `InlineAI.spoon/config.lua` 中的 **API Key 和接口地址**：

```lua
local M = {}

-- InlineAI Spoon configuration
-- This file lives next to init.lua inside InlineAI.spoon, so it travels
-- together with the Spoon and keeps secrets out of your main init.lua.

M.API_KEY = "YOUR_DASHSCOPE_API_KEY"
M.API_URL = "https://coding.dashscope.aliyuncs.com/v1/chat/completions"

return M
```

- **API_KEY**：你的阿里云百炼 / 其他兼容接口的 API Key
- **API_URL**：兼容 OpenAI Chat Completions 风格的 HTTP 接口地址（可根据需要替换）

3. **双击 InlineAI/InlineAI.spoon 安装插件

4. 编辑 `~/.hammerspoon/init.lua` 启用插件:

```lua
hs.loadSpoon("InlineAI")
spoon.InlineAI:start()
```

5. 启用插件

保存后，点击菜单栏 Hammerspoon 图标选择「Reload Config」，或在 Hammerspoon Console 里执行：

```lua
hs.reload()
```

如果没有配置 `API_KEY`，插件启动时会在 Console 中打印提示，并弹出 `hs.alert`：

- `"[InlineAI] API_KEY is not configured. Please create InlineAIConfig.lua with your key."`
