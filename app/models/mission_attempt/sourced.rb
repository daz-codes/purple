# View raw: looking at a message's source, with its tags and anything hidden in it. It's free, and
# offered the same way on every message, so looking hints at nothing.
#
# It's the same markup as the normal view, styled differently (.message-source in application.css), so
# words can be flagged and saved as notes in either. It stays open until the player closes it, through
# every move in between, so flagging something in the source doesn't hide it again.
module MissionAttempt::Sourced
  extend ActiveSupport::Concern

  def view_raw(message)
    acting_on(message) do
      reject "You're already looking at the source." if viewing_raw?(message)

      record :view_raw, message:
    end
  end

  def close_raw(message)
    acting_on(message) do
      reject "You aren't looking at the source." unless viewing_raw?(message)

      record :close_raw, message:
    end
  end

  def viewing_raw?(message)
    actions.reverse_each.find { |action| action.target_key == message.key && (action.view_raw? || action.close_raw?) }&.view_raw? || false
  end
end
