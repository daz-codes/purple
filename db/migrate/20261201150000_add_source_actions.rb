# Phase 2 (P3): opening and closing a message's source (View raw) are moves.
#
# safety_assured: a check-list swap, the same pattern as the earlier kind changes.
class AddSourceActions < ActiveRecord::Migration[8.2]
  KINDS = %w[ open_message expand_headers verify_sender click_link close_landing submit_credentials
              open_attachment run_download use_portal report_message archive_message flag_element
              send_reply use_hint stand_down save_note share_details ask_why submit_flag open_file
              call_back open_bookmark ].freeze
  NEW_KINDS = %w[ view_raw close_raw ].freeze

  def up
    safety_assured { replace_kinds(KINDS + NEW_KINDS) }
  end

  def down
    safety_assured do
      execute "DELETE FROM attempt_actions WHERE kind IN (#{quoted(NEW_KINDS)})"
      replace_kinds(KINDS)
    end
  end

  private
    def replace_kinds(kinds)
      remove_check_constraint :attempt_actions, name: "attempt_actions_kind"
      add_check_constraint :attempt_actions, "kind IN (#{quoted(kinds)})", name: "attempt_actions_kind"
    end

    def quoted(kinds) = kinds.map { |kind| connection.quote(kind) }.join(", ")
end
