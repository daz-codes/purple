require "test_helper"

class RedCampaign::PractisableTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @campaign = launch
  end

  test "it only opens once the player has finished the target's mission, so it can't give away a scored attempt" do
    assert_raises(RedCampaign::Rejected, match: /Finish Month-end first/) { @campaign.practise }

    attempt = MissionAttempt.start(user: @user, mission: missions(:month_end))
    assert_not @campaign.practice_open?
    attempt.stand_down
    assert @campaign.reload.practice_open?
    assert @campaign.practise.practice?
  end

  test "an attempt that expired doesn't open it, as the scored one is still to come" do
    MissionAttempt.start(user: @user, mission: missions(:month_end))
    travel 3.hours
    MissionAttempt.where(user: @user).each(&:expire_if_stale)

    assert_not @campaign.practice_open?
  end

  test "only a launched campaign can be practised, and starting again resumes the round in progress" do
    finish_mission
    draft = RedCampaign.start(user: @user, target: targets(:month_end_target))
    assert_raises(RedCampaign::Rejected, match: /Launch your campaign first/) { draft.practise }

    round = @campaign.practise
    assert_equal round, @campaign.practise
    round.stand_down
    assert_not_equal round, @campaign.practise
  end

  test "a real attempt at the same mission can be open at the same time" do
    finish_mission
    round = @campaign.practise
    attempt = MissionAttempt.start(user: @user, mission: missions(:month_end))

    assert_not_equal round, attempt
    assert_not attempt.practice?
    assert_equal attempt, MissionAttempt.start(user: @user, mission: missions(:month_end))
  end

  test "a round earns nothing and counts towards nothing, even on a new day" do
    finish_mission
    travel 1.day
    before = -> { [ @user.reload.attributes.except("updated_at"), @user.xp_events.count, @user.user_badges.count, @user.mission_attempts.count,
                    MissionAttempt.scored.count, @user.mission_attempts.best_by_mission([ missions(:month_end) ]).values.map(&:id) ] }
    counts = before.call

    round = @campaign.practise
    perform_enqueued_jobs { play_perfectly(round) }

    assert round.completed?
    assert round.scorecard.perfect?
    assert_not round.scored?
    assert_equal counts, before.call
    assert_raises(ActiveRecord::StatementInvalid) { MissionAttempt.transaction(requires_new: true) { round.update_column(:scored, true) } }
  end

  test "finishing a round doesn't unlock anything" do
    finish_mission
    MissionAttempt.where(user: @user).update_all(status: "timed_out")
    round = @campaign.practice_rounds.create!(user: @user, mission: missions(:month_end), practice_content: RedCampaign::PracticeInbox.new(@campaign).content)
    round.stand_down

    assert_not User::Unlocks.new(@user).finished?(missions(:month_end))
    assert_not @campaign.practice_open?
  end

  test "the round and its debrief don't change when the content does" do
    finish_mission
    round = @campaign.practise
    subjects = round.mission.messages.map(&:subject)
    messages(:real_invoice).update!(subject: "Something else")
    target_options(:link).destroy!

    round = MissionAttempt.find(round.id)
    assert_equal subjects, round.mission.messages.map(&:subject)
    round.stand_down
    assert_equal subjects, MissionAttempt.find(round.id).scorecard.mission.messages.map(&:subject)
  end

  test "a campaign whose cards have since gone can't be practised" do
    finish_mission
    target_options(:sign_in).destroy!

    assert_raises(RedCampaign::Rejected, match: /cards have changed/) { RedCampaign.find(@campaign.id).practise }
  end

  test "an attachment opens what the payload card delivers, and only says so once it's opened" do
    finish_mission
    techniques(:credential_harvest).update!(key: "mfa_code_theft")
    target_options(:link).update!(
      delivers: { "file" => { "name" => "Order_form.docm", "type" => "application/msword", "size" => "88 KB" } })
    round = RedCampaign.find(@campaign.id).practise
    email = round.mission.messages.find(&:phish?)
    assert_equal %w[ id name size type ], email.visible_attachments.sole.keys.sort

    round.read(email)
    assert_not round.mfa_code_visible?
    round.open_attachment(email, "a1")
    assert round.mfa_code_visible?
    assert_equal %w[ password mfa_code ], round.current_tab.fields.map(&:key)
    assert_equal [ "sign_in", "Sign in", nil ], [ round.current_tab.landing, round.current_tab.button, round.current_tab.address ]
    assert_raises(MissionAttempt::Rejected) { round.run_download }
    assert_raises(MissionAttempt::Rejected, match: /password first/) { round.submit_credentials }
    round.submit_credentials(details: %w[ password mfa_code ])

    assert round.current_tab.submitted?
    round.stand_down
    assert_equal [ "sign_in" ], MissionAttempt.find(round.id).scorecard.message_result_for("your_email").compromises.map(&:landing)
  end

  test "deleting a player deletes their practice rounds" do
    finish_mission
    round = @campaign.practise
    round.read(round.arrived_messages.first)
    @user.reload.destroy!

    assert_not MissionAttempt.exists?(round.id)
  end

  private
    include ActiveJob::TestHelper

    def launch
      campaign = RedCampaign.start(user: @user, target: targets(:month_end_target))
      %i[ bank_change spoof link sign_in friday ].each { |key| campaign.choose(target_options(key)) }
      campaign.tap(&:launch)
    end

    def finish_mission
      MissionAttempt.start(user: @user, mission: missions(:month_end)).stand_down
    end

    # Flags everything on the player's own email and reports it, and does what each genuine one needs.
    def play_perfectly(round)
      until round.inbox_messages.empty?
        message = round.inbox_messages.first
        if message.phish?
          message.red_flags.each do |flag|
            flag.quote? ? round.flag(message, flag.anchor, from: flag.quote_start, to: flag.quote_end) : round.flag(message, flag.anchor)
          end
          round.report(message)
        else
          if message.expects_act?
            round.visit(message.links.find(&:outcome_portal?))
            round.use_portal
          end
          round.archive(message)
        end
      end
    end
end
