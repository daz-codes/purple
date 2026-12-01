# Phase 2 (P2): "Check this". A mission has bookmarks (the real sites the player can go to themselves),
# and two new moves: calling the contact details in a message (call_back) and opening a bookmark
# (open_bookmark). Calling someone from the directory is still logged as verify_sender.
#
# safety_assured: a check-list swap, the same pattern as the earlier kind changes, and a column with a
# constant default on a small content table.
class AddChecks < ActiveRecord::Migration[8.2]
  KINDS = %w[ open_message expand_headers verify_sender click_link close_landing submit_credentials
              open_attachment run_download use_portal report_message archive_message flag_element
              send_reply use_hint stand_down save_note share_details ask_why submit_flag open_file ].freeze
  NEW_KINDS = %w[ call_back open_bookmark ].freeze

  def up
    safety_assured do
      add_column :missions, :bookmarks, :jsonb, null: false, default: []
      add_check_constraint :missions, "jsonb_typeof(bookmarks) = 'array'", name: "missions_bookmarks_array"
      replace_kinds(KINDS + NEW_KINDS)
    end
  end

  def down
    safety_assured do
      execute "DELETE FROM attempt_actions WHERE kind IN (#{quoted(NEW_KINDS)})"
      replace_kinds(KINDS)
      remove_check_constraint :missions, name: "missions_bookmarks_array"
      remove_column :missions, :bookmarks
    end
  end

  private
    def replace_kinds(kinds)
      remove_check_constraint :attempt_actions, name: "attempt_actions_kind"
      add_check_constraint :attempt_actions, "kind IN (#{quoted(kinds)})", name: "attempt_actions_kind"
    end

    def quoted(kinds) = kinds.map { |kind| connection.quote(kind) }.join(", ")
end
