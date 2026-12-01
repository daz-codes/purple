# Phase 2 (P3): the Red to Blue loop. Workshop cards say which move beats them, and a lure what it
# delivers. A practice round is a mission attempt that belongs to a campaign, with its own copy of what's
# in its inbox. It can never be scored, and has its own "one open at a time" rule, so it never gets in
# the way of a real attempt.
#
# safety_assured: new, empty columns, and quick checks and index swaps on tables that are still small.
class AddPracticeRounds < ActiveRecord::Migration[8.2]
  OPEN_INDEX = "index_mission_attempts_one_open_per_mission"

  def up
    safety_assured do
      # Existing cards are blank until the content is imported again, and pages leave a blank one out.
      add_column :target_options, :beaten_by, :string, null: false, default: ""
      change_column_default :target_options, :beaten_by, from: "", to: nil
      add_column :target_options, :delivers, :jsonb, null: false, default: {}
      add_check_constraint :target_options, "category = 'lure' OR delivers = '{}'::jsonb", name: "target_options_only_lures_deliver"

      add_reference :mission_attempts, :red_campaign, foreign_key: true
      add_column :mission_attempts, :practice_content, :jsonb, null: false, default: {}
      add_check_constraint :mission_attempts, "red_campaign_id IS NULL OR NOT scored", name: "mission_attempts_practice_never_scored"
      add_check_constraint :mission_attempts, "(red_campaign_id IS NULL) = (practice_content = '{}'::jsonb)",
        name: "mission_attempts_practice_has_content"

      remove_index :mission_attempts, name: OPEN_INDEX
      add_index :mission_attempts, %i[ user_id mission_id ], unique: true, name: OPEN_INDEX,
        where: "status = 'open' AND red_campaign_id IS NULL"
      add_index :mission_attempts, :red_campaign_id, unique: true, name: "index_mission_attempts_one_open_practice_round",
        where: "status = 'open' AND red_campaign_id IS NOT NULL"
    end
  end

  # Practice rounds go: without their campaign they'd look like real attempts.
  def down
    safety_assured do
      execute "DELETE FROM attempt_actions WHERE mission_attempt_id IN (SELECT id FROM mission_attempts WHERE red_campaign_id IS NOT NULL)"
      execute "DELETE FROM mission_attempts WHERE red_campaign_id IS NOT NULL"

      remove_index :mission_attempts, name: "index_mission_attempts_one_open_practice_round"
      remove_index :mission_attempts, name: OPEN_INDEX
      add_index :mission_attempts, %i[ user_id mission_id ], unique: true, name: OPEN_INDEX, where: "status = 'open'"

      remove_check_constraint :mission_attempts, name: "mission_attempts_practice_has_content"
      remove_check_constraint :mission_attempts, name: "mission_attempts_practice_never_scored"
      remove_column :mission_attempts, :practice_content
      remove_reference :mission_attempts, :red_campaign, foreign_key: true

      remove_check_constraint :target_options, name: "target_options_only_lures_deliver"
      remove_column :target_options, :delivers
      remove_column :target_options, :beaten_by
    end
  end
end
