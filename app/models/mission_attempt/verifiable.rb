# "Check this": three ways to check a message, offered the same way on every one, at the same cost
# (MissionAttempt::Timed#check_penalty), so neither the choices nor their price hint at the answer.
#
# - call_back uses the contact details in the message itself. Whoever answers says it's fine: the
#   attacker on a phish, the real sender on a genuine message. Both give one of the same few answers,
#   chosen from the attempt's token without looking at the message, so it teaches nothing.
#   The lesson is the channel.
# - verify_sender calls someone from the staff directory. Their scripted answer is the truth.
# - open_bookmark goes to the real site, which shows what's really waiting there. Going back to one
#   already opened for the same message is free, as the other answers stay on screen.
#
# The last two are trusted channels. Using one before acting earns credit in the debrief.
module MissionAttempt::Verifiable
  extend ActiveSupport::Concern

  NO_ANSWER = "Nobody picked up.".freeze
  REASSURANCES = [
    "Yes, that came from us. Please go ahead.",
    "That's right, we sent it. There's nothing to worry about.",
    "Yes, it's genuine. Thanks for checking.",
    "Yes, that's one of ours. You can carry on."
  ].freeze

  def call_back(message)
    acting_on(message) do
      reject "You've already used the contact details in this message." if called_back?(message)

      record :call_back, message:, penalty: check_penalty, result: { "reply" => reassurance(message) }
    end
  end

  def verify_sender(message)
    acting_on(message) do
      reject "You've already called someone from the directory about this." if sender_verified?(message)

      record :verify_sender, message:, penalty: check_penalty,
        result: { "reply" => message.verify_result.presence || NO_ANSWER }
    end
  end

  # Opens a bookmarked site in the in-game browser, to check a message.
  def open_bookmark(message, bookmark_id)
    acting_on(message) do
      bookmark = mission.bookmark(bookmark_id) or reject "That isn't one of your bookmarks."

      open_tab :open_bookmark, message, { "bookmark" => bookmark["id"] },
        penalty: bookmark_opened?(message, bookmark["id"]) ? 0 : check_penalty
    end
  end

  def called_back?(message)
    done?(:call_back, message.key)
  end

  def sender_verified?(message)
    done?(:verify_sender, message.key)
  end

  def call_back_reply(message)
    check_reply(:call_back, message)
  end

  def verification_reply(message)
    check_reply(:verify_sender, message)
  end

  # What a bookmarked site shows waiting for the player. An item appears with the message about it, so
  # it never reveals one still to come. It stays once the job's done, so it never shows that the job was
  # done somewhere fake.
  def waiting_at(bookmark)
    arrived = arrived_messages.map(&:key)
    bookmark["waiting"].filter_map { |item| item["text"] if item["message"].in?(arrived) }
  end

  private
    def bookmark_opened?(message, bookmark_id)
      actions.any? do |action|
        action.open_bookmark? && action.target_key == message.key && action.result["bookmark"] == bookmark_id
      end
    end

    def check_reply(kind, message)
      actions.find { |action| action.kind == kind.to_s && action.target_key == message.key }&.result&.dig("reply")
    end

    def reassurance(message)
      digest = OpenSSL::HMAC.digest("SHA256", self.class.call_back_secret, "#{token}/#{message.key}")
      REASSURANCES[digest.unpack1("N") % REASSURANCES.size]
    end

  class_methods do
    def call_back_secret
      @call_back_secret ||= Rails.application.key_generator.generate_key("mission_attempt/call_back", 32)
    end
  end
end
