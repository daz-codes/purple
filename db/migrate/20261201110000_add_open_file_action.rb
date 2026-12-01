# Phase 2 (P2): every attachment now asks "Open this file?", genuine or not. Opening a genuine one is
# logged as open_file, which scores nothing (use_portal would count as doing what its message asks).
#
# safety_assured: a check-list swap, the same pattern as the earlier kind changes.
class AddOpenFileAction < ActiveRecord::Migration[8.2]
  KINDS = %w[ open_message expand_headers verify_sender click_link close_landing submit_credentials
              open_attachment run_download use_portal report_message archive_message flag_element
              send_reply use_hint stand_down save_note share_details ask_why submit_flag ].freeze

  def up
    replace_kinds(KINDS + %w[ open_file ])
  end

  def down
    safety_assured { execute "DELETE FROM attempt_actions WHERE kind = 'open_file'" }
    replace_kinds(KINDS)
  end

  private
    def replace_kinds(kinds)
      safety_assured do
        remove_check_constraint :attempt_actions, name: "attempt_actions_kind"
        add_check_constraint :attempt_actions, "kind IN (#{kinds.map { |kind| connection.quote(kind) }.join(", ")})",
          name: "attempt_actions_kind"
      end
    end
end
