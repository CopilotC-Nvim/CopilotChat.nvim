describe('CopilotChat chat and tool history integrity', function()
  local Chat = require('CopilotChat.ui.chat')
  local client = require('CopilotChat.client')
  local config = require('CopilotChat.config')
  local constants = require('CopilotChat.constants')

  describe('Chat:remove_message', function()
    it('preserves following assistant message with empty content and tool_calls', function()
      local chat = Chat(config, function() end)
      chat:clear()
      chat:add_message({ id = 'u1', role = constants.ROLE.USER, content = 'help me' })
      chat:add_message({
        id = 'a1',
        role = constants.ROLE.ASSISTANT,
        content = '',
        tool_calls = { { id = 'call_1', name = 'file', arguments = '{}' } },
      })
      chat:add_message({
        id = 'call_1',
        role = constants.ROLE.TOOL,
        tool_call_id = 'call_1',
        content = '\nresult 1\n',
      })

      chat:remove_message(constants.ROLE.USER)

      local messages = chat:get_messages()
      assert.equals(2, #messages)
      assert.equals(constants.ROLE.ASSISTANT, messages[1].role)
      assert.equals('a1', messages[1].id)
      assert.equals('call_1', messages[1].tool_calls[1].id)
      assert.equals(constants.ROLE.TOOL, messages[2].role)
      assert.equals('call_1', messages[2].tool_call_id)
      chat:delete()
    end)

    it('cleanly removes the trailing user message without disturbing earlier messages', function()
      local chat = Chat(config, function() end)
      chat:clear()
      chat:add_message({ id = 'u1', role = constants.ROLE.USER, content = 'first' })
      chat:add_message({
        id = 'a1',
        role = constants.ROLE.ASSISTANT,
        content = '',
        tool_calls = { { id = 'call_1', name = 'file', arguments = '{}' } },
      })
      chat:add_message({ id = 'u2', role = constants.ROLE.USER, content = '#file:call_1' })

      chat:remove_message(constants.ROLE.USER)

      local messages = chat:get_messages()
      assert.equals(2, #messages)
      assert.equals('u1', messages[1].id)
      assert.equals('a1', messages[2].id)
      assert.equals('call_1', messages[2].tool_calls[1].id)
      chat:delete()
    end)
  end)

  describe('client.sanitize_history', function()
    it('strips orphaned tool outputs and duplicate tool outputs while keeping valid pairs', function()
      local history = {
        { role = constants.ROLE.TOOL, tool_call_id = 'call_orphan_1', content = 'orphan 1' },
        { role = constants.ROLE.TOOL, tool_call_id = 'call_orphan_2', content = 'orphan 2' },
        { role = constants.ROLE.USER, content = 'question' },
        {
          role = constants.ROLE.ASSISTANT,
          content = '',
          tool_calls = {
            { id = 'call_valid_1', name = 'file', arguments = '{}' },
            { id = 'call_valid_2', name = 'grep', arguments = '{}' },
          },
        },
        { role = constants.ROLE.TOOL, tool_call_id = 'call_valid_1', content = 'ok 1' },
        { role = constants.ROLE.TOOL, tool_call_id = 'call_valid_1', content = 'duplicate 1' },
        { role = constants.ROLE.TOOL, tool_call_id = 'call_unknown', content = 'unknown' },
        { role = constants.ROLE.TOOL, tool_call_id = 'call_valid_2', content = 'ok 2' },
      }

      local sanitized = client.sanitize_history(history)
      assert.equals(4, #sanitized)
      assert.equals(constants.ROLE.USER, sanitized[1].role)
      assert.equals(constants.ROLE.ASSISTANT, sanitized[2].role)
      assert.equals('call_valid_1', sanitized[3].tool_call_id)
      assert.equals('ok 1', sanitized[3].content)
      assert.equals('call_valid_2', sanitized[4].tool_call_id)
      assert.equals('ok 2', sanitized[4].content)
    end)
  end)
end)
