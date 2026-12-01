# Gives each attempt its own persona details when it starts (see MissionAttempt::Persona), seeded from
# the attempt token and stored, so they stay the same for the whole attempt and its debrief and differ
# between attempts.
module MissionAttempt::Identified
  extend ActiveSupport::Concern

  included do
    before_validation :generate_persona_details, on: :create
  end

  def persona
    @persona ||= MissionAttempt::Persona.new(mission:, details: complete_persona_details)
  end

  private
    def generate_persona_details
      return if persona_details.present? || mission.nil? || token.nil?

      self.persona_details = generated_persona_details
    end

    # Attempts started before a detail existed (the password) get it from their token when it's needed.
    # What's stored always wins.
    def complete_persona_details
      return persona_details if (MissionAttempt::Persona::DETAILS - persona_details.keys).empty?

      generated_persona_details.merge(persona_details)
    end

    def generated_persona_details
      # Salt kept from before the rename to missions, so refs and codes in open attempts still match.
      secret = Rails.application.key_generator.generate_key("shift_attempt/persona", 32)
      seed = OpenSSL::HMAC.digest("SHA256", secret, token).unpack1("Q>")
      MissionAttempt::Persona.generate(mission:, seed:)
    end
end
