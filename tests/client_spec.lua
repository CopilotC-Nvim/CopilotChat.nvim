describe('CopilotChat client selection', function()
  local function request(history, resources)
    local client = require('CopilotChat.client').new()
    local captured
    local provider = {
      get_models = function()
        return { { id = 'test', name = 'test' } }
      end,
      prepare_input = function(messages)
        captured = messages
        error('stop before sending', 0)
      end,
    }
    client:set_providers(function()
      return { test = provider }
    end)

    local _, err = pcall(client.ask, client, {
      headless = true,
      history = history,
      model = 'test',
      resources = resources,
      system_prompt = '',
      tools = {},
    })
    assert.equals('stop before sending', err)
    return captured
  end

  it('sends the current selection with the latest question and keeps files before history', function()
    local history = {
      { role = 'user', content = 'First question' },
      { role = 'assistant', content = 'First answer' },
      { role = 'user', content = 'Next question' },
    }
    local messages = request(history, {
      { uri = 'file:///empty', data = '' },
      { uri = 'neovim://selection', data = 'Josh' },
      { uri = 'file:///notes', data = 'Notes' },
    })

    assert.equals(5, #messages)
    assert.matches('Notes', messages[1].content)
    assert.equals('First question', messages[2].content)
    assert.equals('First answer', messages[3].content)
    assert.matches('Josh', messages[4].content)
    assert.equals('Next question', messages[5].content)
    assert.equals(3, #history)
  end)

  it('keeps tool results next to their calls when continuing the latest turn', function()
    local messages = request({
      { role = 'user', content = 'First question' },
      { role = 'assistant', content = 'First answer' },
      { role = 'user', content = 'Next question' },
      { role = 'assistant', content = '', tool_calls = { { id = '1', name = 'test', arguments = '{}' } } },
      { role = 'tool', tool_call_id = '1', content = 'Result' },
    }, { { uri = 'neovim://selection', data = 'Josh' } })

    assert.matches('Josh', messages[3].content)
    assert.equals('Next question', messages[4].content)
    assert.equals(messages[5].tool_calls[1].id, messages[6].tool_call_id)
  end)
end)
