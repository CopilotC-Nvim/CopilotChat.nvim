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

    it('drops unanswered tool_calls and rejects tool outputs after an intervening non-tool message', function()
      local history = {
        { role = constants.ROLE.USER, content = 'first' },
        -- Empty assistant message with completely unanswered tool_calls (interrupted by user message)
        {
          role = constants.ROLE.ASSISTANT,
          content = '',
          tool_calls = { { id = 'call_unanswered', name = 'file', arguments = '{}' } },
        },
        { role = constants.ROLE.USER, content = 'never mind' },
        -- Late tool output for the earlier interrupted turn must be dropped
        { role = constants.ROLE.TOOL, tool_call_id = 'call_unanswered', content = 'late output' },
        -- Assistant message with text + unanswered tool_call keeps text without tool_calls
        {
          role = constants.ROLE.ASSISTANT,
          content = 'Let me check that',
          tool_calls = { { id = 'call_also_unanswered', name = 'grep', arguments = '{}' } },
        },
        { role = constants.ROLE.USER, content = 'next' },
        -- Partially answered assistant tool_calls keeps only the answered call
        {
          role = constants.ROLE.ASSISTANT,
          content = '',
          tool_calls = {
            { id = 'call_a', name = 'file', arguments = '{}' },
            { id = 'call_b', name = 'grep', arguments = '{}' },
          },
        },
        { role = constants.ROLE.TOOL, tool_call_id = 'call_a', content = 'result a' },
        { role = constants.ROLE.USER, content = 'continue' },
      }

      local sanitized = client.sanitize_history(history)
      assert.equals(7, #sanitized)
      assert.equals('first', sanitized[1].content)
      assert.equals('never mind', sanitized[2].content)
      assert.equals('Let me check that', sanitized[3].content)
      assert.is_nil(sanitized[3].tool_calls)
      assert.equals('next', sanitized[4].content)
      assert.equals(constants.ROLE.ASSISTANT, sanitized[5].role)
      assert.equals(1, #sanitized[5].tool_calls)
      assert.equals('call_a', sanitized[5].tool_calls[1].id)
      assert.equals('call_a', sanitized[6].tool_call_id)
      assert.equals('continue', sanitized[7].content)
    end)
  end)

  describe('CopilotChat.apply_tool_results', function()
    local copilot = require('CopilotChat')

    it('marks already-recorded tool outputs as handled and skips only remaining calls', function()
      local chat = Chat(config, function() end)
      chat:clear()
      chat:add_message({ id = 'u1', role = constants.ROLE.USER, content = 'run tools' })
      chat:add_message({
        id = 'a1',
        role = constants.ROLE.ASSISTANT,
        content = '',
        tool_calls = {
          { id = 'call_a', name = 'trusted_tool', arguments = '{}' },
          { id = 'call_b', name = 'untrusted_tool', arguments = '{}' },
        },
      })
      chat:add_message({
        id = 'call_a',
        role = constants.ROLE.TOOL,
        tool_call_id = 'call_a',
        content = '\nauto result a\n',
      })
      chat:add_message({ id = 'u2', role = constants.ROLE.USER, content = '' })

      local resolved_tools = {}
      local handled = copilot.apply_tool_results(chat, resolved_tools)

      assert.is_true(handled)
      assert.equals(1, #resolved_tools)
      assert.equals('call_b', resolved_tools[1].id)
      assert.equals('User skipped this function call.', resolved_tools[1].result)

      local messages = chat:get_messages()
      assert.equals(4, #messages)
      assert.equals('u1', messages[1].id)
      assert.equals('a1', messages[2].id)
      assert.equals('call_a', messages[3].tool_call_id)
      assert.equals('auto result a', vim.trim(messages[3].content))
      assert.equals('call_b', messages[4].tool_call_id)
      assert.equals('User skipped this function call.', vim.trim(messages[4].content))
      chat:delete()
    end)

    it('does not delete an earlier user message when the last message is not a user message', function()
      local chat = Chat(config, function() end)
      chat:clear()
      chat:add_message({ id = 'u1', role = constants.ROLE.USER, content = 'run tools' })
      chat:add_message({
        id = 'a1',
        role = constants.ROLE.ASSISTANT,
        content = '',
        tool_calls = {
          { id = 'call_a', name = 'trusted_tool', arguments = '{}' },
          { id = 'call_b', name = 'untrusted_tool', arguments = '{}' },
        },
      })
      chat:add_message({
        id = 'call_a',
        role = constants.ROLE.TOOL,
        tool_call_id = 'call_a',
        content = '\nauto result a\n',
      })

      local resolved_tools = { { id = 'call_b', result = 'manual result b' } }
      local handled = copilot.apply_tool_results(chat, resolved_tools)

      assert.is_true(handled)
      local messages = chat:get_messages()
      assert.equals(4, #messages)
      assert.equals('u1', messages[1].id)
      assert.equals('a1', messages[2].id)
      assert.equals('call_a', messages[3].tool_call_id)
      assert.equals('call_b', messages[4].tool_call_id)
      chat:delete()
    end)
  end)
end)
